import Foundation
import UIKit
import AmperfyKit

class DownloadsVC: SingleFetchedResultsTableViewController<DownloadMO> {
    
    private var fetchedResultsController: DownloadsFetchedResultsController!
    private var actionButton: UIBarButtonItem!
    private var downloadManager: DownloadManageable!
    private let statusLabel = UILabel()
    private var statusTimer: Timer?
    /// The last seconds of the received bytes, for the speed
    private var speedSamples = [(date: Date, bytes: Int64)]()
    private static let speedPeriod: TimeInterval = 5
    
    override func viewDidLoad() {
        super.viewDidLoad()
        downloadManager = appDelegate.playableDownloadManager
        
        fetchedResultsController = DownloadsFetchedResultsController(managedObjectContext: appDelegate.persistentStorage.context, isGroupedInAlphabeticSections: false)
        singleFetchedResultsController = fetchedResultsController
        
        tableView.register(nibName: PlayableTableCell.typeName)
        tableView.rowHeight = PlayableTableCell.rowHeight
        
        actionButton = UIBarButtonItem(image: UIImage.ellipsis, style: .plain, target: self, action: #selector(performActionButtonOperation))
        navigationItem.rightBarButtonItem = actionButton
        
        statusLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2
        statusLabel.frame.size.height = 48
    }
    
    @objc private func performActionButtonOperation() {
        let alert = UIAlertController(title: "Downloads", message: nil, preferredStyle: .actionSheet)
        let activeDownloadIndex = fetchedResultsController.fetchedObjects?.compactMap{ Download(managedObject: $0) }.enumerated().first(where: {$1.isDownloading})
        if let activeDownloadIndex = activeDownloadIndex {
            alert.addAction(UIAlertAction(title: "Scroll to active downloads", style: .default, handler: { _ in
                self.tableView.scrollToRow(at: IndexPath(row: activeDownloadIndex.offset, section: 0), at: .top, animated: true)
            }))
        }
        alert.addAction(UIAlertAction(title: "Clear finished downloads", style: .default, handler: { _ in
            self.downloadManager.clearFinishedDownloads()
        }))
        alert.addAction(UIAlertAction(title: "Retry failed downloads", style: .default, handler: { _ in
            self.downloadManager.resetFailedDownloads()
        }))
        alert.addAction(UIAlertAction(title: "Cancel all downloads", style: .default, handler: { _ in
            self.downloadManager.cancelDownloads()
        }))
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.pruneNegativeWidthConstraintsToAvoidFalseConstraintWarnings()
        alert.setOptionsForIPadToDisplayPopupCentricIn(view: self.view)
        present(alert, animated: true, completion: nil)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        fetchedResultsController.fetch()
        refreshStatus()
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshStatus() }
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        statusTimer?.invalidate()
        statusTimer = nil
        speedSamples.removeAll()
    }
    
    private func refreshStatus() {
        let downloads = fetchedResultsController.fetchedObjects ?? []
        let failedCount = downloads.filter { $0.errorDate != nil }.count
        let doneCount = downloads.filter { $0.finishDate != nil && $0.errorDate == nil }.count
        var parts = ["\(doneCount) of \(downloads.count)"]
        if failedCount > 0 { parts.append("\(failedCount) failed") }
        if doneCount + failedCount < downloads.count { parts.append(activityText()) }
        statusLabel.text = parts.joined(separator: " · ")
        // Without rows the "Nothing here yet" message is shown instead
        let header = downloads.isEmpty ? nil : statusLabel
        if tableView.tableHeaderView !== header {
            tableView.tableHeaderView = header
            tableView.reloadData()
        }
    }
    
    private func secondsText(until date: Date) -> String {
        return "\(max(1, Int(ceil(date.timeIntervalSinceNow)))) s"
    }
    
    private func activityText() -> String {
        let activity = downloadManager.activity
        let now = Date()
        speedSamples.append((now, activity.receivedBytes))
        speedSamples.removeAll { now.timeIntervalSince($0.date) > Self.speedPeriod }
        guard appDelegate.persistentStorage.settings.isOnlineMode else { return "Offline mode" }
        switch activity.state {
        case .running:
            guard let first = speedSamples.first, now > first.date else { return "Downloading" }
            let bytesPerSecond = Double(activity.receivedBytes - first.bytes) / now.timeIntervalSince(first.date)
            return ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
        case .noConnection:
            return "Waiting for a connection"
        case .serverUnreachable(let retryDate):
            return "Server not reachable, next try in \(secondsText(until: retryDate))"
        case .retryingFailed(let retryDate):
            return "Trying again in \(secondsText(until: retryDate))"
        case .loginRefused:
            return "Paused: login refused by the server"
        case .storageFull:
            return "Paused: not enough storage"
        }
    }
    
    func convertCellViewToPlayContext(cell: UITableViewCell) -> PlayContext? {
        guard let indexPath = tableView.indexPath(for: cell) else { return nil }
        let downdload = fetchedResultsController.getWrappedEntity(at: indexPath)
        guard let playable = downdload.element as? AbstractPlayable else { return nil }
        return PlayContext(containable: playable)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell: PlayableTableCell = dequeueCell(for: tableView, at: indexPath)
        let download = fetchedResultsController.getWrappedEntity(at: indexPath)
        if let playable = download.element as? AbstractPlayable {
            cell.display(playable: playable, playContextCb: { [weak self] cell in self?.convertCellViewToPlayContext(cell: cell) }, rootView: self, download: download)
        }
        return cell
    }
    
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let playable = fetchedResultsController.getWrappedEntity(at: indexPath).element as? AbstractPlayable,
              !playable.isCached, DetailActionsView.isQueued(playable)
        else { return UISwipeActionsConfiguration(actions: []) }
        let cancel = UIContextualAction(style: .normal, title: "Cancel") { [weak self] (_, _, completionHandler) in
            self?.downloadManager.cancelDownloads(for: [playable])
            completionHandler(true)
        }
        cancel.backgroundColor = .systemRed
        return UISwipeActionsConfiguration(actions: [cancel])
    }
    
}
