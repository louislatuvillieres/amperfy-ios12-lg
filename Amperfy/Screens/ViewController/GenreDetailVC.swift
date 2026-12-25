import UIKit
import CoreData
import AmperfyKit

class GenreDetailVC: BasicTableViewController {

    var genre: Genre!
    private var artistsFetchedResultsController: GenreArtistsFetchedResultsController!
    private var albumsFetchedResultsController: GenreAlbumsFetchedResultsController!
    private var songsFetchedResultsController: GenreSongsFetchedResultsController!
    private var optionsButton: UIBarButtonItem!
    private let headerView = DetailHeaderView()
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        artistsFetchedResultsController = GenreArtistsFetchedResultsController(for: genre, managedObjectContext: appDelegate.persistentStorage.context, isGroupedInAlphabeticSections: false)
        artistsFetchedResultsController.delegate = self
        albumsFetchedResultsController = GenreAlbumsFetchedResultsController(for: genre, managedObjectContext: appDelegate.persistentStorage.context, isGroupedInAlphabeticSections: false)
        albumsFetchedResultsController.delegate = self
        songsFetchedResultsController = GenreSongsFetchedResultsController(for: genre, managedObjectContext: appDelegate.persistentStorage.context, isGroupedInAlphabeticSections: false)
        songsFetchedResultsController.delegate = self
        tableView.register(nibName: GenericTableCell.typeName)
        tableView.register(AlbumCarouselCell.self, forCellReuseIdentifier: AlbumCarouselCell.reuseId)
        tableView.register(nibName: SongTableCell.typeName)
        
        configureSearchController(placeholder: "Artists, Albums and Songs", scopeButtonTitles: ["All", "Cached"])
        // Apple Music style header: large artwork, bold name, Shuffle / Play / Download
        headerView.actionsView.prepare(containable: genre, rootView: self) { [weak self] in
            guard let self = self else { return nil }
            return PlayContext(containable: self.genre, playables: self.songsFetchedResultsController.getContextSongs(onlyCachedSongs: self.appDelegate.persistentStorage.settings.isOfflineMode) ?? [])
        }
        displayHeader()
        
        optionsButton = UIBarButtonItem(image: UIImage.ellipsis, style: .plain, target: self, action: #selector(optionsPressed))
        navigationItem.rightBarButtonItem = optionsButton
        
        containableAtIndexPathCallback = { [unowned self] (indexPath) in
            switch indexPath.section+1 {
            case LibraryElement.Artist.rawValue:
                return self.artistsFetchedResultsController.getWrappedEntity(at: IndexPath(row: indexPath.row, section: 0))
            case LibraryElement.Song.rawValue:
                return self.songsFetchedResultsController.getWrappedEntity(at: IndexPath(row: indexPath.row, section: 0))
            default:
                return nil
            }
        }
        swipeCallback = { [unowned self] (indexPath, completionHandler) in
            switch indexPath.section+1 {
            case LibraryElement.Artist.rawValue:
                let artist = self.artistsFetchedResultsController.getWrappedEntity(at: IndexPath(row: indexPath.row, section: 0))
                artist.fetchAsync(storage: self.appDelegate.persistentStorage, backendApi: self.appDelegate.backendApi, playableDownloadManager: self.appDelegate.playableDownloadManager) {
                    completionHandler(SwipeActionContext(containable: artist))
                }
            case LibraryElement.Song.rawValue:
                let songIndexPath = IndexPath(row: indexPath.row, section: 0)
                let song = self.songsFetchedResultsController.getWrappedEntity(at: songIndexPath)
                let playContext = self.convertIndexPathToPlayContext(songIndexPath: songIndexPath)
                completionHandler(SwipeActionContext(containable: song, playContext: playContext))
            default:
                completionHandler(nil)
            }
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        genre.fetchAsync(storage: self.appDelegate.persistentStorage, backendApi: self.appDelegate.backendApi, playableDownloadManager: self.appDelegate.playableDownloadManager) {
            self.displayHeader()
        }
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutHeader(force: false)
    }
    
    private func displayHeader() {
        let info = genre.info(for: appDelegate.backendProxy.selectedApi, type: .long)
        headerView.display(container: genre, subtitle: nil, info: info)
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
    
    private var albums: [Album] {
        return albumsFetchedResultsController.fetchedObjects?.map { Album(managedObject: $0) } ?? []
    }
    
    func convertIndexPathToPlayContext(songIndexPath: IndexPath) -> PlayContext? {
        guard let songs = self.songsFetchedResultsController.getContextSongs(onlyCachedSongs: self.appDelegate.persistentStorage.settings.isOfflineMode)
        else { return nil }
        let selectedSong = self.songsFetchedResultsController.getWrappedEntity(at: songIndexPath)
        guard let playContextIndex = songs.firstIndex(of: selectedSong) else { return nil }
        return PlayContext(containable: genre, index: playContextIndex, playables: songs)
    }
    
    func convertCellViewToPlayContext(cell: UITableViewCell) -> PlayContext? {
        guard let indexPath = tableView.indexPath(for: cell),
              indexPath.section+1 == LibraryElement.Song.rawValue
        else { return nil }
        return convertIndexPathToPlayContext(songIndexPath: IndexPath(row: indexPath.row, section: 0))
    }

    // MARK: - Table view data source

    override func numberOfSections(in tableView: UITableView) -> Int {
        return 3
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return nil
    }
    
    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard self.tableView(tableView, heightForHeaderInSection: section) > 0 else { return nil }
        switch section+1 {
        case LibraryElement.Artist.rawValue: return LargeSectionHeader(title: "Artists")
        case LibraryElement.Album.rawValue: return LargeSectionHeader(title: "Albums")
        default: return LargeSectionHeader(title: "Songs")
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section+1 {
        case LibraryElement.Artist.rawValue:
            return artistsFetchedResultsController.sections?[0].numberOfObjects ?? 0
        case LibraryElement.Album.rawValue:
            // All albums live in one horizontally scrolling row
            return albumsFetchedResultsController.sections?[0].numberOfObjects ?? 0 > 0 ? 1 : 0
        case LibraryElement.Song.rawValue:
            return songsFetchedResultsController.sections?[0].numberOfObjects ?? 0
        default:
            return 0
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch indexPath.section+1 {
        case LibraryElement.Artist.rawValue:
            let cell: GenericTableCell = dequeueCell(for: tableView, at: indexPath)
            let artist = artistsFetchedResultsController.getWrappedEntity(at: IndexPath(row: indexPath.row, section: 0))
            cell.display(container: artist, rootView: self)
            return cell
        case LibraryElement.Album.rawValue:
            let cell = tableView.dequeueReusableCell(withIdentifier: AlbumCarouselCell.reuseId, for: indexPath) as! AlbumCarouselCell
            cell.albums = albums
            cell.onSelect = { [weak self] album in self?.performSegue(withIdentifier: Segues.toAlbumDetail.rawValue, sender: album) }
            cell.onMenu = { [weak self] album in self?.showEntityMenu(for: album) }
            return cell
        case LibraryElement.Song.rawValue:
            let cell: SongTableCell = dequeueCell(for: tableView, at: indexPath)
            let song = songsFetchedResultsController.getWrappedEntity(at: IndexPath(row: indexPath.row, section: 0))
            cell.display(song: song, playContextCb: { [weak self] cell in self?.convertCellViewToPlayContext(cell: cell) }, rootView: self)
            return cell
        default:
            return UITableViewCell()
        }
    }
    
    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        switch section+1 {
        case LibraryElement.Artist.rawValue:
            return artistsFetchedResultsController.sections?[0].numberOfObjects ?? 0 > 0 ? LargeSectionHeader.height : 0
        case LibraryElement.Album.rawValue:
            return albumsFetchedResultsController.sections?[0].numberOfObjects ?? 0 > 0 ? LargeSectionHeader.height : 0
        case LibraryElement.Song.rawValue:
            return songsFetchedResultsController.sections?[0].numberOfObjects ?? 0 > 0 ? LargeSectionHeader.height : 0
        default:
            return 0.0
        }
    }
    
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        switch indexPath.section+1 {
        case LibraryElement.Artist.rawValue:
            return GenericTableCell.rowHeight
        case LibraryElement.Album.rawValue:
            return AlbumCarouselCell.rowHeight
        case LibraryElement.Song.rawValue:
            return SongTableCell.rowHeight
        default:
            return 0.0
        }
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        switch indexPath.section+1 {
        case LibraryElement.Artist.rawValue:
            let artist = artistsFetchedResultsController.getWrappedEntity(at: IndexPath(row: indexPath.row, section: 0))
            performSegue(withIdentifier: Segues.toArtistDetail.rawValue, sender: artist)
        case LibraryElement.Song.rawValue: break
        default: break
        }
    }

    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if segue.identifier == Segues.toArtistDetail.rawValue {
            let vc = segue.destination as! ArtistDetailVC
            let artist = sender as? Artist
            vc.artist = artist
        }
        if segue.identifier == Segues.toAlbumDetail.rawValue {
            let vc = segue.destination as! AlbumDetailVC
            let album = sender as? Album
            vc.album = album
        }
    }
    
    override func updateSearchResults(for searchController: UISearchController) {
        guard let searchText = searchController.searchBar.text else { return }
        if searchText.count > 0, searchController.searchBar.selectedScopeButtonIndex == 0 {
            artistsFetchedResultsController.search(searchText: searchText, onlyCached: false)
            albumsFetchedResultsController.search(searchText: searchText, onlyCached: false)
            songsFetchedResultsController.search(searchText: searchText, onlyCachedSongs: false)
        } else if searchController.searchBar.selectedScopeButtonIndex == 1 {
            artistsFetchedResultsController.search(searchText: searchText, onlyCached: true)
            albumsFetchedResultsController.search(searchText: searchText, onlyCached: true)
            songsFetchedResultsController.search(searchText: searchText, onlyCachedSongs: true)
        } else {
            artistsFetchedResultsController.showAllResults()
            albumsFetchedResultsController.showAllResults()
            songsFetchedResultsController.showAllResults()
        }
        tableView.reloadData()
    }
    
    override func controller(_ controller: NSFetchedResultsController<NSFetchRequestResult>, didChange anObject: Any, at indexPath: IndexPath?, for type: NSFetchedResultsChangeType, newIndexPath: IndexPath?) {
        var section: Int = 0
        switch controller {
        case artistsFetchedResultsController.fetchResultsController:
            section = LibraryElement.Artist.rawValue - 1
        case songsFetchedResultsController.fetchResultsController:
            section = LibraryElement.Song.rawValue - 1
        default:
            return
        }
        
        super.applyChangesOfMultiRowType(controller, didChange: anObject, determinedSection: section, at: indexPath, for: type, newIndexPath: newIndexPath)
    }
    
    override func controller(_ controller: NSFetchedResultsController<NSFetchRequestResult>, didChange sectionInfo: NSFetchedResultsSectionInfo, atSectionIndex sectionIndex: Int, for type: NSFetchedResultsChangeType) {
    }
    
    // Album changes refill the carousel row instead of animating single rows
    override func controllerWillChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        guard controller !== albumsFetchedResultsController.fetchResultsController else { return }
        super.controllerWillChangeContent(controller)
    }
    
    override func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        guard controller !== albumsFetchedResultsController.fetchResultsController else {
            // Wait until a running song update batch has ended before touching the table
            DispatchQueue.main.async { self.refreshAlbumCarousel() }
            return
        }
        super.controllerDidChangeContent(controller)
    }
    
    private func refreshAlbumCarousel() {
        let section = LibraryElement.Album.rawValue - 1
        // Same row count: refill the visible carousel; the row appears or disappears: full reload
        if tableView.numberOfRows(inSection: section) == self.tableView(tableView, numberOfRowsInSection: section) {
            (tableView.cellForRow(at: IndexPath(row: 0, section: section)) as? AlbumCarouselCell)?.albums = albums
        } else {
            tableView.reloadData()
        }
    }
    
    @objc private func optionsPressed() {
        guard let genre = self.genre else { return }
        showEntityMenu(for: genre)
    }
    
}
