import UIKit
import AmperfyKit

/// Apple Music style album grid metrics: two columns of square rounded covers
enum AlbumGrid {
    static let margin: CGFloat = 20
    static let spacing: CGFloat = 16
    static let labelsHeight: CGFloat = 44
    
    static func itemWidth(forWidth width: CGFloat) -> CGFloat {
        return max(0, floor((width - 2 * margin - spacing) / 2))
    }
    
    static func rowHeight(forWidth width: CGFloat) -> CGFloat {
        return itemWidth(forWidth: width) + labelsHeight
    }
}

/// One album: rounded cover, bold title, gray artist
class AlbumTileView: UIControl {
    
    private let artworkImage = LibraryEntityImage(frame: .zero)
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private(set) var album: Album?
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        artworkImage.contentMode = .scaleAspectFill
        artworkImage.layer.cornerRadius = 8
        titleLabel.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .labelColor
        artistLabel.font = UIFont.systemFont(ofSize: 13)
        artistLabel.textColor = .secondaryLabelColor
        [artworkImage, titleLabel, artistLabel].forEach {
            $0.isUserInteractionEnabled = false
            addSubview($0)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    func display(album: Album?) {
        self.album = album
        isHidden = album == nil
        guard let album = album else { return }
        artworkImage.displayAndUpdate(entity: album)
        titleLabel.text = album.name
        artistLabel.text = album.subtitle
        accessibilityLabel = [album.name, album.subtitle].compactMap { $0 }.joined(separator: ", ")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        artworkImage.frame = CGRect(x: 0, y: 0, width: width, height: width)
        titleLabel.frame = CGRect(x: 0, y: width + 6, width: width, height: 19)
        artistLabel.frame = CGRect(x: 0, y: width + 25, width: width, height: 17)
    }
    
    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }
}

/// "Recently Added" grid below the library list
class RecentAlbumsGridView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    
    private static let headerHeight: CGFloat = 56
    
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
        layout.minimumInteritemSpacing = AlbumGrid.spacing
        layout.minimumLineSpacing = AlbumGrid.spacing
        layout.sectionInset = UIEdgeInsets(top: 0, left: AlbumGrid.margin, bottom: AlbumGrid.margin, right: AlbumGrid.margin)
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
    
    func height(forWidth width: CGFloat) -> CGFloat {
        guard !albums.isEmpty, width > 0 else { return 0 }
        let rows = CGFloat((albums.count + 1) / 2)
        return Self.headerHeight + rows * AlbumGrid.rowHeight(forWidth: width) + (rows - 1) * AlbumGrid.spacing + AlbumGrid.margin
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel.frame = CGRect(x: AlbumGrid.margin, y: 20, width: bounds.width - 2 * AlbumGrid.margin, height: 28)
        collectionView.frame = CGRect(x: 0, y: Self.headerHeight, width: bounds.width, height: max(0, bounds.height - Self.headerHeight))
        collectionView.collectionViewLayout.invalidateLayout()
    }
    
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return albums.count
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: RecentAlbumCell.reuseId, for: indexPath) as! RecentAlbumCell
        cell.tile.display(album: albums[indexPath.item])
        return cell
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        return CGSize(width: AlbumGrid.itemWidth(forWidth: collectionView.bounds.width), height: AlbumGrid.rowHeight(forWidth: collectionView.bounds.width))
    }
    
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(albums[indexPath.item])
    }
}

class RecentAlbumCell: UICollectionViewCell {
    
    static let reuseId = "RecentAlbumCell"
    let tile = AlbumTileView(frame: .zero)
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        // The collection view handles the tap; the tile only displays
        tile.isUserInteractionEnabled = false
        contentView.addSubview(tile)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        tile.frame = contentView.bounds
    }
    
    override var isHighlighted: Bool {
        didSet { tile.isHighlighted = isHighlighted }
    }
    
    override var accessibilityLabel: String? {
        get { return tile.accessibilityLabel }
        set { }
    }
}

/// A table row showing two albums side by side, so the Albums list keeps its fetched results, search and index
class AlbumGridRowCell: UITableViewCell {
    
    static let reuseId = "AlbumGridRowCell"
    private let tiles = [AlbumTileView(frame: .zero), AlbumTileView(frame: .zero)]
    var onSelect: ((Album) -> Void)?
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        tiles.forEach {
            $0.addTarget(self, action: #selector(tilePressed(_:)), for: .touchUpInside)
            contentView.addSubview($0)
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    func display(left: Album, right: Album?) {
        tiles[0].display(album: left)
        tiles[1].display(album: right)
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        let width = AlbumGrid.itemWidth(forWidth: contentView.bounds.width)
        let height = width + AlbumGrid.labelsHeight
        tiles[0].frame = CGRect(x: AlbumGrid.margin, y: 0, width: width, height: height)
        tiles[1].frame = CGRect(x: AlbumGrid.margin + width + AlbumGrid.spacing, y: 0, width: width, height: height)
    }
    
    @objc private func tilePressed(_ tile: AlbumTileView) {
        guard let album = tile.album else { return }
        onSelect?(album)
    }
}

/// Album detail header: large centered cover, bold title, blue artist, gray genre and year, Play and Shuffle buttons
class AlbumDetailHeaderView: UIView {
    
    private static let artworkSize: CGFloat = 240
    private static let buttonHeight: CGFloat = 48
    
    var onPlay: ((_ isShuffled: Bool) -> Void)?
    var onArtist: (() -> Void)?
    
    private let artworkShadow = UIView()
    private let artworkImage = LibraryEntityImage(frame: .zero)
    private let titleLabel = UILabel()
    private let artistButton = UIButton(type: .system)
    private let infoLabel = UILabel()
    private let playButton = UIButton(type: .system)
    private let shuffleButton = UIButton(type: .system)
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        artworkShadow.layer.shadowColor = UIColor.black.cgColor
        artworkShadow.layer.shadowOpacity = 0.2
        artworkShadow.layer.shadowRadius = 12
        artworkShadow.layer.shadowOffset = CGSize(width: 0, height: 6)
        artworkImage.contentMode = .scaleAspectFill
        artworkImage.layer.cornerRadius = 12
        artworkShadow.addSubview(artworkImage)
        
        titleLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .labelColor
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        artistButton.titleLabel?.font = UIFont.systemFont(ofSize: 20)
        artistButton.titleLabel?.lineBreakMode = .byTruncatingTail
        artistButton.tintColor = .defaultBlue
        artistButton.addTarget(self, action: #selector(artistPressed), for: .touchUpInside)
        infoLabel.font = UIFont.systemFont(ofSize: 13)
        infoLabel.textColor = .secondaryLabelColor
        infoLabel.textAlignment = .center
        
        configure(button: playButton, title: "Play", image: UIImage.play)
        configure(button: shuffleButton, title: "Shuffle", image: UIImage.shuffle)
        playButton.addTarget(self, action: #selector(playPressed), for: .touchUpInside)
        shuffleButton.addTarget(self, action: #selector(shufflePressed), for: .touchUpInside)
        
        [artworkShadow, titleLabel, artistButton, infoLabel, playButton, shuffleButton].forEach { addSubview($0) }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    private func configure(button: UIButton, title: String, image: UIImage) {
        button.setTitle(title, for: .normal)
        button.setImage(image.withRenderingMode(.alwaysTemplate), for: .normal)
        button.imageView?.contentMode = .scaleAspectFit
        button.imageEdgeInsets = UIEdgeInsets(top: 14, left: -6, bottom: 14, right: 6)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        button.tintColor = .defaultBlue
        button.backgroundColor = UIColor(white: 0.94, alpha: 1)
        button.layer.cornerRadius = 8
    }
    
    func display(album: Album) {
        artworkImage.displayAndUpdate(entity: album)
        titleLabel.text = album.name
        artistButton.setTitle(album.subtitle, for: .normal)
        artistButton.isHidden = album.subtitle == nil
        var info = [String]()
        if let genre = album.genre { info.append(genre.name) }
        if album.year > 0 { info.append("\(album.year)") }
        infoLabel.text = info.joined(separator: " · ")
        setNeedsLayout()
    }
    
    private func titleHeight(forWidth width: CGFloat) -> CGFloat {
        return ceil(titleLabel.sizeThatFits(CGSize(width: width - 2 * AlbumGrid.margin, height: .greatestFiniteMagnitude)).height)
    }
    
    func height(forWidth width: CGFloat) -> CGFloat {
        return 16 + Self.artworkSize + 20 + titleHeight(forWidth: width) + 2 + 26 + 18 + 20 + Self.buttonHeight + 16
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let contentWidth = width - 2 * AlbumGrid.margin
        var y: CGFloat = 16
        artworkShadow.frame = CGRect(x: (width - Self.artworkSize) / 2, y: y, width: Self.artworkSize, height: Self.artworkSize)
        artworkImage.frame = artworkShadow.bounds
        artworkShadow.layer.shadowPath = UIBezierPath(roundedRect: artworkShadow.bounds, cornerRadius: 12).cgPath
        y += Self.artworkSize + 20
        let titleHeight = self.titleHeight(forWidth: width)
        titleLabel.frame = CGRect(x: AlbumGrid.margin, y: y, width: contentWidth, height: titleHeight)
        y += titleHeight + 2
        artistButton.frame = CGRect(x: AlbumGrid.margin, y: y, width: contentWidth, height: 26)
        y += 26
        infoLabel.frame = CGRect(x: AlbumGrid.margin, y: y, width: contentWidth, height: 18)
        y += 18 + 20
        let buttonWidth = (contentWidth - AlbumGrid.spacing) / 2
        playButton.frame = CGRect(x: AlbumGrid.margin, y: y, width: buttonWidth, height: Self.buttonHeight)
        shuffleButton.frame = CGRect(x: AlbumGrid.margin + buttonWidth + AlbumGrid.spacing, y: y, width: buttonWidth, height: Self.buttonHeight)
    }
    
    @objc private func artistPressed() {
        onArtist?()
    }
    
    @objc private func playPressed() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onPlay?(false)
    }
    
    @objc private func shufflePressed() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onPlay?(true)
    }
}
