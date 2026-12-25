import Foundation
import CoreData
import os.log

extension DownloadManager: URLSessionDelegate, URLSessionDownloadDelegate {
    
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let statusCode = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        let isEmpty = (location.fileSizeInByte ?? 0) == 0
        // Not from the server: the sign-in page of a Wi-Fi hotspot, or a proxy
        let isWebPage = downloadTask.response?.mimeType == "text/html"
        let error: DownloadError?
        switch statusCode {
        case 200..<300: error = isEmpty ? .emptyFile : isWebPage ? .webPage : nil
        default: error = .httpStatus(statusCode)
        }
        // The file is gone when this method returns, so wait for the context
        requestManager.context.performAndWait {
            var storedDownload: Download?
            if let download = unfinishedDownload(of: downloadTask) {
                if let error = error {
                    handleFailure(of: download, error: error)
                } else if finish(download: download, fileURL: location) {
                    storedDownload = download
                }
            }
            startNextDownloads()
            if let download = storedDownload { processStored(download: download) }
            requestManager.context.reset()
        }
    }
    
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        reportedProgress[task.taskIdentifier] = nil
        guard let error = error as NSError? else { return }
        // Canceled by the app: the queue is already up to date. iOS gives a reason when it canceled the transfer itself.
        if error.code == NSURLErrorCancelled, error.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] == nil { return }
        os_log("Download failed: %s", log: log, type: .error, error.localizedDescription)
        let resumeData = error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        perform {
            guard let download = self.unfinishedDownload(of: task), !self.isOutdated(task: task, of: download) else { return }
            if (error.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] as? Int) == NSURLErrorCancelledReasonUserForceQuitApplication {
                // Nothing went wrong: the user closed the app
                self.resumeData[download.managedObject.objectID] = resumeData
                download.reset()
                LibraryStorage(context: self.requestManager.context).saveContext()
            } else {
                self.retryLater(download: download, error: .transferInterrupted, resumeData: resumeData)
            }
            self.startNextDownloads()
        }
    }
    
    /// Nil when the download was canceled or removed in the meantime
    private func unfinishedDownload(of task: URLSessionTask) -> Download? {
        guard let download = requestManager.download(withIdentifier: task.taskDescription),
              !download.isCanceled, !download.isFinishedSuccessfully
        else { return nil }
        return download
    }
    
    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        updateActivity { $0.receivedBytes += bytesWritten }
        // Called for every chunk: only every 10 % reach the database. The end is handled by didFinishDownloadingTo.
        guard totalBytesWritten != totalBytesExpectedToWrite else { return }
        // A transcode has no announced size: use the estimate set on the task
        let expectedBytes = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : downloadTask.countOfBytesClientExpectsToReceive
        guard expectedBytes > 0 else { return }
        let progress = min(Float(totalBytesWritten) / Float(expectedBytes), 0.99)
        guard progress >= (reportedProgress[downloadTask.taskIdentifier] ?? 0.0) + 0.1 else { return }
        reportedProgress[downloadTask.taskIdentifier] = progress
        
        perform {
            guard let download = self.requestManager.download(withIdentifier: downloadTask.taskDescription), download.isDownloading else { return }
            download.progress = progress
            download.totalSize = ByteCountFormatter.string(fromByteCount: expectedBytes, countStyle: .file)
            LibraryStorage(context: self.requestManager.context).saveContext()
        }
    }
    
    /// Tells a slow server (long wait) from a slow network (low speed)
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let transfer = metrics.transactionMetrics.last, let requestDate = transfer.requestStartDate,
              let responseDate = transfer.responseStartDate, let endDate = transfer.responseEndDate
        else { return }
        let seconds = endDate.timeIntervalSince(responseDate)
        let megabytes = Double(task.countOfBytesReceived) / 1_000_000
        os_log("Transfer: waited %.1f s, %.1f MB in %.1f s (%.1f MB/s), %{public}s", log: log, type: .default,
               responseDate.timeIntervalSince(requestDate), megabytes, seconds, seconds > 0 ? megabytes / seconds : 0, transfer.networkProtocolName ?? "?")
    }
    
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        os_log("URLSession urlSessionDidFinishEvents", log: self.log, type: .info)
        // Hand over the next downloads first: iOS suspends the app once the handler is called
        let answer = downloadDelegate.connectToServer()
        perform {
            self.handle(answer)
            self.startNextDownloads()
            DispatchQueue.main.async {
                self.backgroundFetchCompletionHandler?()
                self.backgroundFetchCompletionHandler = nil
            }
        }
    }
    
}
