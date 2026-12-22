import UIKit
import AmperfyKit

class PlaylistDetailVC: SingleFetchedResultsTableViewController<PlaylistItemMO> {

    private var fetchedResultsController: PlaylistItemsFetchedResultsController!
    var playlist: Playlist!
    
    private var editButton: UIBarButtonItem!
    private var doneButton: UIBarButtonItem!
    private var optionsButton: UIBarButtonItem!
    private let headerView = DetailHeaderView()
    
    override func viewDidLoad() {
        super.viewDidLoad()
        appDelegate.userStatistics.visited(.playlistDetail)
        fetchedResultsController = PlaylistItemsFetchedResultsController(forPlaylist: playlist, managedObjectContext: appDelegate.persistentStorage.context, isGroupedInAlphabeticSections: false)
        singleFetchedResultsController = fetchedResultsController
        
        tableView.register(nibName: SongTableCell.typeName)
        tableView.rowHeight = SongTableCell.rowHeight
        
        editButton = UIBarButtonItem(title: "Edit", style: .plain, target: self, action: #selector(startEditing))
        doneButton = UIBarButtonItem(title: "Done", style: .plain, target: self, action: #selector(endEditing))
        optionsButton = UIBarButtonItem(image: UIImage.ellipsis, style: .plain, target: self, action: #selector(optionsPressed))
        
        // Apple Music style header: large mosaic, bold name, Shuffle / Play / Download
        headerView.actionsView.prepare(containable: playlist, rootView: self) { [weak self] in
            guard let self = self else { return nil }
            return PlayContext(containable: self.playlist, playables: self.fetchedResultsController.getContextSongs(onlyCachedSongs: self.appDelegate.persistentStorage.settings.isOfflineMode) ?? [])
        }
        displayHeader()
        self.refreshControl?.addTarget(self, action: #selector(Self.handleRefresh), for: UIControl.Event.valueChanged)
        
        containableAtIndexPathCallback = { (indexPath) in
            return self.fetchedResultsController.getWrappedEntity(at: indexPath).playable
        }
        swipeCallback = { (indexPath, completionHandler) in
            let playlistItem = self.fetchedResultsController.getWrappedEntity(at: indexPath)
            if let song = playlistItem.playable {
                let playContext = self.convertIndexPathToPlayContext(songIndexPath: indexPath)
                completionHandler(SwipeActionContext(containable: song, playContext: playContext))
            }
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarButtons()
        playlist.fetchAsync(storage: self.appDelegate.persistentStorage, backendApi: self.appDelegate.backendApi, playableDownloadManager: self.appDelegate.playableDownloadManager) {
            self.displayHeader()
        }
    }
    
    func refreshBarButtons() {
        var edititingBarButton: UIBarButtonItem? = nil
        if !tableView.isEditing {
            if appDelegate.persistentStorage.settings.isOnlineMode {
                edititingBarButton = editButton
                if playlist?.isSmartPlaylist ?? false {
                    edititingBarButton?.isEnabled = false
                }
            }
        } else {
            edititingBarButton = doneButton
        }
        navigationItem.rightBarButtonItems = [optionsButton, edititingBarButton].compactMap{$0}
    }
    
    func convertIndexPathToPlayContext(songIndexPath: IndexPath) -> PlayContext? {
        guard let songs = fetchedResultsController.getContextSongs(onlyCachedSongs: appDelegate.persistentStorage.settings.isOfflineMode)
        else { return nil }
        return PlayContext(containable: playlist, index: songIndexPath.row, playables: songs)
    }
    
    func convertCellViewToPlayContext(cell: UITableViewCell) -> PlayContext? {
        guard let indexPath = tableView.indexPath(for: cell)
        else { return nil }
        return convertIndexPathToPlayContext(songIndexPath: IndexPath(row: indexPath.row, section: 0))
    }

    @objc private func startEditing() {
        tableView.isEditing = true
        headerView.isEditingName = true
        refreshBarButtons()
    }
    
    @objc private func endEditing() {
        tableView.isEditing = false
        headerView.nameTextField.resignFirstResponder()
        renamePlaylist(to: headerView.nameTextField.text)
        headerView.isEditingName = false
        displayHeader()
        refreshBarButtons()
    }
    
    private func renamePlaylist(to name: String?) {
        guard let name = name, !name.isEmpty, name != playlist.name else { return }
        playlist.name = name
        guard appDelegate.persistentStorage.settings.isOnlineMode else { return }
        appDelegate.persistentStorage.persistentContainer.performBackgroundTask() { (context) in
            let syncLibrary = LibraryStorage(context: context)
            let syncer = self.appDelegate.backendApi.createLibrarySyncer()
            let playlistAsync = self.playlist.getManagedObject(in: context, library: syncLibrary)
            syncer.syncUpload(playlistToUpdateName: playlistAsync, library: syncLibrary)
        }
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutHeader(force: false)
    }
    
    private func displayHeader() {
        let info = playlist.info(for: appDelegate.backendProxy.selectedApi, type: .long)
        headerView.display(container: playlist, subtitle: nil, info: info)
        layoutHeader(force: true)
    }
    
    /// A table header is laid out by frame: resize it when the width or the name length changes
    private func layoutHeader(force: Bool) {
        let width = tableView.bounds.width
        let size = CGSize(width: width, height: headerView.height(forWidth: width))
        guard force || headerView.frame.size != size else { return }
        headerView.frame = CGRect(origin: .zero, size: size)
        tableView.tableHeaderView = headerView
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell: SongTableCell = dequeueCell(for: tableView, at: indexPath)
        let playlistItem = fetchedResultsController.getWrappedEntity(at: indexPath)
        if let playable = playlistItem.playable, let song = playable.asSong {
            cell.display(song: song, playContextCb: convertCellViewToPlayContext, rootView: self)
        } else {
            // Entry without a local song: show an empty row rather than the reused cell's old song
            cell.song = nil
            cell.contentView.isHidden = true
        }
        return cell
    }
    
    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        if tableView.isEditing {
            return .delete
        }
        return .none
    }
    
    // Override to support editing the table view.
    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            playlist.remove(at: indexPath.row)
            self.displayHeader()
            if appDelegate.persistentStorage.settings.isOnlineMode {
                appDelegate.persistentStorage.persistentContainer.performBackgroundTask() { (context) in
                    let syncLibrary = LibraryStorage(context: context)
                    let syncer = self.appDelegate.backendApi.createLibrarySyncer()
                    let playlistAsync = self.playlist.getManagedObject(in: context, library: syncLibrary)
                    syncer.syncUpload(playlistToDeleteSong: playlistAsync, index: indexPath.row, library: syncLibrary)
                }
            }
        }
    }
    
    // Override to support rearranging the table view.
    override func tableView(_ tableView: UITableView, moveRowAt fromIndexPath: IndexPath, to: IndexPath) {
        noAnimationAtNextDataChange = true
        playlist.movePlaylistItem(fromIndex: fromIndexPath.row, to: to.row)
        if appDelegate.persistentStorage.settings.isOnlineMode {
            appDelegate.persistentStorage.persistentContainer.performBackgroundTask() { (context) in
                let syncLibrary = LibraryStorage(context: context)
                let syncer = self.appDelegate.backendApi.createLibrarySyncer()
                let playlistAsync = self.playlist.getManagedObject(in: context, library: syncLibrary)
                syncer.syncUpload(playlistToUpdateOrder: playlistAsync, library: syncLibrary)
            }
        }
    }
    
    // Override to support conditional rearranging of the table view.
    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        // Return false if you do not want the item to be re-orderable.
        return true
    }
    
    override func updateSearchResults(for searchController: UISearchController) {
        fetchedResultsController.search(onlyCachedSongs: appDelegate.persistentStorage.settings.isOfflineMode)
        tableView.reloadData()
    }
    
    @objc func handleRefresh(refreshControl: UIRefreshControl) {
        appDelegate.persistentStorage.persistentContainer.performBackgroundTask() { (context) in
            let syncLibrary = LibraryStorage(context: context)
            let syncer = self.appDelegate.backendApi.createLibrarySyncer()
            let playlistAsync = self.playlist.getManagedObject(in: context, library: syncLibrary)
            syncer.syncDown(playlist: playlistAsync, library: syncLibrary)
            DispatchQueue.main.async {
                self.displayHeader()
                self.refreshControl?.endRefreshing()
            }
        }
    }
    
    @objc private func optionsPressed() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        guard let playlist = self.playlist else { return }
        let detailVC = LibraryEntityDetailVC()
        detailVC.display(container: playlist, on: self)
        present(detailVC, animated: true)
    }

}
