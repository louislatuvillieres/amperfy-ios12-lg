import Foundation
import CoreData
import os.log

extension DownloadManager: URLSessionDelegate, URLSessionDownloadDelegate {
    
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let statusCode = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        let isEmpty = (location.fileSizeInByte ?? 0) == 0
        // Not from the server: the sign-in page of a Wi-Fi hotspot, or a proxy
        let isWebPage = downloadTask.response?.mimeType == "text/html"
        // The file is gone when this method returns, so wait for the context
        requestManager.context.performAndWait {
            if let download = unfinishedDownload(of: downloadTask) {
                switch statusCode {
                case 200..<300 where isEmpty:
                    fail(download: download, error: .emptyFile)
                case 200..<300 where isWebPage:
                    os_log("Received a web page instead of the file", log: log, type: .error)
                    retryLater(download: download)
                case 200..<300:
                    finish(download: download, fileURL: location)
                // 412 and 416: the file changed since the interrupted transfer, the next try starts over
                case 408, 412, 416, 429, 500...:
                    os_log("Download failed with HTTP status code: %d", log: log, type: .error, statusCode)
                    retryLater(download: download)
                default:
                    os_log("Download failed with HTTP status code: %d", log: log, type: .error, statusCode)
                    fail(download: download, error: .fetchFailed)
                }
            }
            startNextDownloads()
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
            self.retryLater(download: download, resumeData: resumeData)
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
    
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        os_log("URLSession urlSessionDidFinishEvents", log: self.log, type: .info)
        // Hand over the next downloads first: iOS suspends the app once the handler is called
        let isReached = downloadDelegate.connectToServer()
        perform {
            self.isServerReached = self.isServerReached || isReached
            self.startNextDownloads()
            DispatchQueue.main.async {
                self.backgroundFetchCompletionHandler?()
                self.backgroundFetchCompletionHandler = nil
            }
        }
    }
    
}
