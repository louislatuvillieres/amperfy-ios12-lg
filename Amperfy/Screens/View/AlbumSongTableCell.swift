import UIKit
import AmperfyKit

class AlbumSongTableCell: SongTableCell {
    
    static let albumSongRowHeight: CGFloat = 50
    /// Separators start under the title, after the track number (16 margin + 21 number + 16 spacing)
    static let separatorLeftInset: CGFloat = 53
    
    @IBOutlet weak var trackNumberLabel: UILabel!
    @IBOutlet weak var cacheIndicatorImage: UIImageView!
    @IBOutlet weak var artistLabelLeadConstraint: NSLayoutConstraint!
    @IBOutlet weak var titleCenterYConstraint: NSLayoutConstraint!
    
    /// Shown at the right edge when the artist line (and the cache icon in it) is hidden
    private lazy var cacheAccessory: UIImageView = {
        let imageView = UIImageView(image: cacheIndicatorImage.image?.withRenderingMode(.alwaysTemplate))
        imageView.frame = CGRect(x: 0, y: 0, width: 14, height: 14)
        imageView.contentMode = .scaleAspectFit
        imageView.tintColor = .secondaryLabelColor
        return imageView
    }()
    
    override func awakeFromNib() {
        super.awakeFromNib()
        trackNumberLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .regular)
    }
    
    override func refresh() {
        guard let song = song else { return }
        playIndicator.willDisplayIndicatorCB = { [weak self] () in
            guard let self = self else { return }
            self.trackNumberLabel.text = ""
        }
        playIndicator.willHideIndicatorCB = { [weak self] () in
            guard let self = self else { return }
            self.configureTrackNumberLabel()
        }
        playIndicator.display(playable: song, rootView: self.trackNumberLabel)
        titleLabel.attributedText = NSMutableAttributedString(string: song.title, attributes: [NSAttributedString.Key.font: UIFont.systemFont(ofSize: 16)])
        artistLabel.text = song.creatorName
        
        // Apple Music only names the artist when it differs from the album's (compilations, features)
        let showsArtist = song.artist != nil && song.artist?.name != song.album?.artist?.name
        artistLabel.isHidden = !showsArtist
        titleCenterYConstraint.constant = showsArtist ? -10 : 0
        cacheIndicatorImage.isHidden = !(showsArtist && song.isCached)
        artistLabelLeadConstraint.constant = showsArtist && song.isCached ? 20 : 0
        accessoryView = !showsArtist && song.isCached ? cacheAccessory : nil
    }
    
    private func configureTrackNumberLabel() {
        guard let song = song else { return }
        trackNumberLabel.text = song.track > 0 ? "\(song.track)" : ""
    }
    
}
