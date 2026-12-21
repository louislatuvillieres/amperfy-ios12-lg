import Foundation
import UIKit
import AmperfyKit

class LibraryVC: UITableViewController {
    
    @IBOutlet weak var genreTableViewCell: UITableViewCell!
    @IBOutlet weak var directoriesTableViewCell: UITableViewCell!
    @IBOutlet weak var genreImageButton: UIButton!
    
    var appDelegate: AppDelegate!
    private let recentAlbumsView = RecentAlbumsGridView()
    
    override func viewDidLoad() {
        super.viewDidLoad()
        appDelegate = (UIApplication.shared.delegate as! AppDelegate)
        genreImageButton.imageView?.contentMode = .scaleAspectFit
        recentAlbumsView.onSelect = { [weak self] album in
            let albumDetailVC = AlbumDetailVC.instantiateFromAppStoryboard()
            albumDetailVC.album = album
            self?.navigationController?.pushViewController(albumDetailVC, animated: true)
        }
        tableView.tableFooterView = recentAlbumsView
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        appDelegate.userStatistics.visited(.library)
        tableView.reloadData()
        recentAlbumsView.albums = appDelegate.library.getRecentAlbums()
        layoutRecentAlbums()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutRecentAlbums()
    }
    
    /// A table footer is laid out by frame: resize it when the width or the album count changes
    private func layoutRecentAlbums() {
        let height = recentAlbumsView.height(forWidth: tableView.bounds.width)
        guard recentAlbumsView.frame.size != CGSize(width: tableView.bounds.width, height: height) else { return }
        recentAlbumsView.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: height)
        tableView.tableFooterView = recentAlbumsView
    }
    
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        let cell = super.tableView(tableView, cellForRowAt: indexPath)
        if cell == genreTableViewCell, appDelegate.persistentStorage.librarySyncVersion < .v7 {
            return 0
        } else {
            return super.tableView(tableView, heightForRowAt: indexPath)
        }
    }
    
}
