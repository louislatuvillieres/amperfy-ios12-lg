import UIKit
import CoreData
import AmperfyKit

class PlaylistsVC: SingleFetchedResultsTableViewController<PlaylistMO> {

    private var fetchedResultsController: PlaylistFetchedResultsController!
    private var optionsButton: UIBarButtonItem!
    private var sortType: PlaylistSortType = .name
    
    override func viewDidLoad() {
        super.viewDidLoad()
        appDelegate.userStatistics.visited(.playlists)
        
        change(sortType: appDelegate.persistentStorage.settings.playlistsSortSetting)

        let searchTiles: [String]? = appDelegate.backendProxy.selectedApi == .subsonic ? ["All", "Cached"] : nil
        configureSearchController(placeholder: "Search in \"Playlists\"", scopeButtonTitles: searchTiles)
        tableView.register(AlbumGridRowCell.self, forCellReuseIdentifier: AlbumGridRowCell.reuseId)
        tableView.separatorStyle = .none
        
        optionsButton = UIBarButtonItem(image: UIImage.sort, style: .plain, target: self, action: #selector(optionsPressed))
        navigationItem.rightBarButtonItem = optionsButton
        self.refreshControl?.addTarget(self, action: #selector(Self.handleRefresh), for: UIControl.Event.valueChanged)
    }
    
    func change(sortType: PlaylistSortType) {
        self.sortType = sortType
        appDelegate.persistentStorage.settings.playlistsSortSetting = sortType
        singleFetchedResultsController?.clearResults()
        tableView.reloadData()
        fetchedResultsController = PlaylistFetchedResultsController(managedObjectContext: appDelegate.persistentStorage.context, sortType: sortType, isGroupedInAlphabeticSections: false)
        singleFetchedResultsController = fetchedResultsController
        tableView.reloadData()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if appDelegate.persistentStorage.settings.isOnlineMode {
            appDelegate.persistentStorage.persistentContainer.performBackgroundTask() { (context) in
                let syncLibrary = LibraryStorage(context: context)
                let syncer = self.appDelegate.backendApi.createLibrarySyncer()
                syncer.syncDownPlaylistsWithoutSongs(library: syncLibrary)
            }
        }
    }

    // Grid: one section, each table row shows two playlists
    private var playlistCount: Int {
        return fetchedResultsController?.fetchedObjects?.count ?? 0
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return (playlistCount + 1) / 2
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return nil
    }
    
    override func sectionIndexTitles(for tableView: UITableView) -> [String]? {
        return nil
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: AlbumGridRowCell.reuseId, for: indexPath) as! AlbumGridRowCell
        let leftIndex = indexPath.row * 2
        for (offset, tile) in cell.tiles.enumerated() {
            let index = leftIndex + offset
            let playlist: Playlist? = index < playlistCount ? fetchedResultsController.getWrappedEntity(at: IndexPath(row: index, section: 0)) : nil
            tile.display(container: playlist, subtitle: playlist?.info(for: appDelegate.backendProxy.selectedApi, type: .short))
        }
        cell.onSelect = { [weak self] playlist in
            self?.performSegue(withIdentifier: Segues.toPlaylistDetail.rawValue, sender: playlist as? Playlist)
        }
        cell.onMenu = { [weak self] playlist in self?.showEntityMenu(for: playlist) }
        return cell
    }
    
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return AlbumGrid.rowHeight(forWidth: tableView.bounds.width) + AlbumGrid.spacing
    }
    
    // A grid row holds two playlists: playlist actions live in the long press menu
    override func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        return nil
    }
    
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        return nil
    }
    
    // Fetched results index paths are per playlist, not per grid row: reload instead of animating row changes
    override func controllerWillChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
    }
    
    override func controller(_ controller: NSFetchedResultsController<NSFetchRequestResult>, didChange anObject: Any, at indexPath: IndexPath?, for type: NSFetchedResultsChangeType, newIndexPath: IndexPath?) {
    }
    
    override func controller(_ controller: NSFetchedResultsController<NSFetchRequestResult>, didChange sectionInfo: NSFetchedResultsSectionInfo, atSectionIndex sectionIndex: Int, for type: NSFetchedResultsChangeType) {
    }
    
    override func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        tableView.reloadData()
    }
    
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if segue.identifier == Segues.toPlaylistDetail.rawValue {
            let vc = segue.destination as! PlaylistDetailVC
            let playlist = sender as? Playlist
            vc.playlist = playlist
        }
    }
    
    @objc private func optionsPressed() {
        let alert = UIAlertController(title: "Playlists sorting", message: nil, preferredStyle: .actionSheet)
        if sortType != .name {
            alert.addAction(UIAlertAction(title: "Sort by name", style: .default, handler: { _ in
                self.change(sortType: .name)
                self.updateSearchResults(for: self.searchController)
            }))
        }
        if sortType != .lastPlayed {
            alert.addAction(UIAlertAction(title: "Sort by last time played", style: .default, handler: { _ in
                self.change(sortType: .lastPlayed)
                self.updateSearchResults(for: self.searchController)
            }))
        }
        if sortType != .lastChanged {
            alert.addAction(UIAlertAction(title: "Sort by last time changed", style: .default, handler: { _ in
                self.change(sortType: .lastChanged)
                self.updateSearchResults(for: self.searchController)
            }))
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.pruneNegativeWidthConstraintsToAvoidFalseConstraintWarnings()
        alert.setOptionsForIPadToDisplayPopupCentricIn(view: self.view)
        present(alert, animated: true, completion: nil)
    }
    
    @objc func handleRefresh(refreshControl: UIRefreshControl) {
        appDelegate.persistentStorage.persistentContainer.performBackgroundTask() { (context) in
            let backgroundLibrary = LibraryStorage(context: context)
            let syncer = self.appDelegate.backendApi.createLibrarySyncer()
            syncer.syncDownPlaylistsWithoutSongs(library: backgroundLibrary)
            DispatchQueue.main.async {
                self.refreshControl?.endRefreshing()
            }
        }
    }

    override func updateSearchResults(for searchController: UISearchController) {
        let searchText = searchController.searchBar.text ?? ""
        let playlistSearchCategory = PlaylistSearchCategory(rawValue: searchController.searchBar.selectedScopeButtonIndex) ?? PlaylistSearchCategory.defaultValue
        fetchedResultsController.search(searchText: searchText, playlistSearchCategory: playlistSearchCategory)
        tableView.reloadData()
    }
    
}
