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

/// "Recently Added" grid below the library list: two columns of rounded covers, Apple Music style
class RecentAlbumsGridView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    
    private static let margin: CGFloat = 20
    private static let spacing: CGFloat = 16
    private static let headerHeight: CGFloat = 56
    private static let labelsHeight: CGFloat = 44
    
    var albums = [Album]() {
        didSet {
            isHidden = albums.isEmpty
            collectionView.reloadData()
        }
    }
    var onSelect: ((Album) -> Void)?
    
    private let titleLabel = UILabel()
    private let collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.text = "Recently Added"
        titleLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .labelColor
        addSubview(titleLabel)
        
        let layout = collectionView.collectionViewLayout as! UICollectionViewFlowLayout
        layout.minimumInteritemSpacing = Self.spacing
        layout.minimumLineSpacing = Self.spacing
        layout.sectionInset = UIEdgeInsets(top: 0, left: Self.margin, bottom: Self.margin, right: Self.margin)
        collectionView.backgroundColor = .clear
        collectionView.isScrollEnabled = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(RecentAlbumCell.self, forCellWithReuseIdentifier: RecentAlbumCell.reuseId)
        addSubview(collectionView)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    private static func itemWidth(forWidth width: CGFloat) -> CGFloat {
        return floor((width - 2 * margin - spacing) / 2)
    }
    
    func height(forWidth width: CGFloat) -> CGFloat {
        guard !albums.isEmpty, width > 0 else { return 0 }
        let rows = CGFloat((albums.count + 1) / 2)
        let rowHeight = Self.itemWidth(forWidth: width) + Self.labelsHeight
        return Self.headerHeight + rows * rowHeight + (rows - 1) * Self.spacing + Self.margin
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel.frame = CGRect(x: Self.margin, y: 20, width: bounds.width - 2 * Self.margin, height: 28)
        collectionView.frame = CGRect(x: 0, y: Self.headerHeight, width: bounds.width, height: max(0, bounds.height - Self.headerHeight))
        collectionView.collectionViewLayout.invalidateLayout()
    }
    
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return albums.count
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: RecentAlbumCell.reuseId, for: indexPath) as! RecentAlbumCell
        cell.display(album: albums[indexPath.item])
        return cell
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = Self.itemWidth(forWidth: collectionView.bounds.width)
        return CGSize(width: width, height: width + Self.labelsHeight)
    }
    
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(albums[indexPath.item])
    }
}

class RecentAlbumCell: UICollectionViewCell {
    
    static let reuseId = "RecentAlbumCell"
    
    private let artworkImage = LibraryEntityImage(frame: .zero)
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        artworkImage.contentMode = .scaleAspectFill
        artworkImage.layer.cornerRadius = 8
        titleLabel.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .labelColor
        artistLabel.font = UIFont.systemFont(ofSize: 13)
        artistLabel.textColor = .secondaryLabelColor
        [artworkImage, titleLabel, artistLabel].forEach { contentView.addSubview($0) }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    func display(album: Album) {
        artworkImage.displayAndUpdate(entity: album)
        titleLabel.text = album.name
        artistLabel.text = album.subtitle
        accessibilityLabel = [album.name, album.subtitle].compactMap { $0 }.joined(separator: ", ")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        artworkImage.frame = CGRect(x: 0, y: 0, width: width, height: width)
        titleLabel.frame = CGRect(x: 0, y: width + 6, width: width, height: 19)
        artistLabel.frame = CGRect(x: 0, y: width + 25, width: width, height: 17)
    }
    
    override var isHighlighted: Bool {
        didSet { contentView.alpha = isHighlighted ? 0.6 : 1 }
    }
}
