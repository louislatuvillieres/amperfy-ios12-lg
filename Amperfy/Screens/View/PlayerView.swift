import UIKit
import MediaPlayer
import MarqueeLabel
import AmperfyKit

class PlayerView: UIView {
  
    static private let frameHeightCompact: CGFloat = 190 + margin.top + margin.bottom
    static private let margin = UIEdgeInsets(top: 0, left: UIView.defaultMarginX, bottom: 20, right: UIView.defaultMarginX)
    static private let defaultAnimationDuration = TimeInterval(0.50)
    
    var lastDisplayedPlayable: AbstractPlayable?
    
    private var appDelegate: AppDelegate!
    private var player: PlayerFacade!
    private var rootView: PopupPlayerVC?
    private var displayStyle: PlayerDisplayStyle!
    
    @IBOutlet weak var artworkImage: LibraryEntityImage!
    @IBOutlet weak var artworkContainerView: UIView!
    
    @IBOutlet weak var titleCompactLabel: MarqueeLabel!
    @IBOutlet weak var titleCompactButton: UIButton!
    @IBOutlet weak var titleLargeLabel: MarqueeLabel!
    @IBOutlet weak var titleLargeButton: UIButton!
    
    @IBOutlet weak var artistNameCompactLabel: MarqueeLabel!
    @IBOutlet weak var artistNameCompactButton: UIButton!
    @IBOutlet weak var artistNameLargeLabel: MarqueeLabel!
    @IBOutlet weak var artistNameLargeButton: UIButton!
    
    @IBOutlet weak var playButton: UIButton!
    @IBOutlet weak var previousButton: UIButton!
    @IBOutlet weak var nextButton: UIButton!
    @IBOutlet weak var repeatButton: UIButton!
    @IBOutlet weak var shuffleButton: UIButton!
    
    @IBOutlet weak var timeSlider: UISlider!
    @IBOutlet weak var elapsedTimeLabel: UILabel!
    @IBOutlet weak var remainingTimeLabel: UILabel!
    
    @IBOutlet weak var playerModeButton: UIButton!
    @IBOutlet weak var displayPlaylistButton: UIButton!
    
    @IBOutlet weak var ratingPlaceholderView: UIView!

    // Animation constraints
    @IBOutlet weak var artistToTitleLargeDistanceConstraint: NSLayoutConstraint!
    @IBOutlet weak var bottomControlToProgressDistanceConstraint: NSLayoutConstraint!
    @IBOutlet weak var artworkWidthConstraint: NSLayoutConstraint!
    private var infoCompactToArtworkDistanceConstraint: NSLayoutConstraint?
    @IBOutlet weak var infoLargeToProgressDistanceConstraint: NSLayoutConstraint!
    private var artworkXPositionConstraint: NSLayoutConstraint?
    @IBOutlet weak var timeSliderToArtworkDistanceConstraint: NSLayoutConstraint!
    @IBOutlet weak var elapsedTimeToArtworkDistanceConstraint: NSLayoutConstraint!
    @IBOutlet weak var remainingTimeToArtworkDistanceConstraint: NSLayoutConstraint!
    @IBOutlet weak var ratingToBottomControlDistanceConstraint: NSLayoutConstraint!
    
    private var bottomSpaceHeight: CGFloat = 0.0
    
    static let sliderLabelToSliderDistance = 12.0

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        appDelegate = (UIApplication.shared.delegate as! AppDelegate)
        self.displayStyle = appDelegate.persistentStorage.settings.playerDisplayStyle
        self.layoutMargins = PlayerView.margin
        player = appDelegate.player
        player.addNotifier(notifier: self)
    }
    
    func prepare(toWorkOnRootView: PopupPlayerVC? ) {
        self.rootView = toWorkOnRootView
        ratingPlaceholderView.backgroundColor = .clear
        artworkImage.contentMode = .scaleAspectFill
        artworkContainerView.clipsToBounds = false
        artworkContainerView.layer.shadowColor = UIColor.black.cgColor
        artworkContainerView.layer.shadowOpacity = 0.3
        artworkContainerView.layer.shadowRadius = 16
        artworkContainerView.layer.shadowOffset = CGSize(width: 0, height: 8)
        titleLargeLabel.font = UIFont.systemFont(ofSize: 21, weight: .semibold)
        artistNameLargeLabel.font = UIFont.systemFont(ofSize: 21)
        artistNameLargeLabel.textColor = .defaultBlue
        timeSlider.minimumTrackTintColor = Self.trackFilledColor
        timeSlider.maximumTrackTintColor = Self.trackEmptyColor
        [elapsedTimeLabel, remainingTimeLabel].forEach {
            $0?.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            $0?.textColor = Self.trackFilledColor
        }
        [playButton, previousButton, nextButton].forEach {
            $0?.tintColor = .labelColor
        }
        setupVolumeSlider()
        fetchSongInfoAndUpdateViews()
        refreshPlayer()
    }
    
    private static let trackFilledColor = UIColor(white: 0.45, alpha: 1)
    private static let trackEmptyColor = UIColor(white: 0.82, alpha: 1)
    private static let largeIconSide: CGFloat = 36
    
    /// Apple Music style volume row in the empty space below the controls: speaker, slider, loud speaker
    private func setupVolumeSlider() {
        let volumeView = MPVolumeView(frame: .zero)
        volumeView.showsRouteButton = false
        volumeView.setVolumeThumbImage(Self.thumbImage(side: 14), for: .normal)
        volumeView.setMinimumVolumeSliderImage(Self.trackImage(color: Self.trackFilledColor), for: .normal)
        volumeView.setMaximumVolumeSliderImage(Self.trackImage(color: Self.trackEmptyColor), for: .normal)
        let quiet = UIImageView(image: Self.speakerImage(waves: 0))
        let loud = UIImageView(image: Self.speakerImage(waves: 2))
        [volumeView, quiet, loud].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            ratingPlaceholderView.addSubview($0)
        }
        quiet.tintColor = Self.trackFilledColor
        loud.tintColor = Self.trackFilledColor
        NSLayoutConstraint.activate([
            quiet.leadingAnchor.constraint(equalTo: ratingPlaceholderView.leadingAnchor, constant: UIView.defaultMarginX + 4),
            quiet.centerYAnchor.constraint(equalTo: ratingPlaceholderView.centerYAnchor),
            loud.trailingAnchor.constraint(equalTo: ratingPlaceholderView.trailingAnchor, constant: -UIView.defaultMarginX - 4),
            loud.centerYAnchor.constraint(equalTo: ratingPlaceholderView.centerYAnchor),
            volumeView.leadingAnchor.constraint(equalTo: quiet.trailingAnchor, constant: 12),
            volumeView.trailingAnchor.constraint(equalTo: loud.leadingAnchor, constant: -12),
            // MPVolumeView draws its slider at the top of its bounds
            volumeView.topAnchor.constraint(equalTo: ratingPlaceholderView.topAnchor, constant: 6),
            volumeView.heightAnchor.constraint(equalToConstant: 29),
        ])
    }
    
    private static func thumbImage(side: CGFloat) -> UIImage {
        let size = CGSize(width: side + 6, height: side + 6)
        return UIGraphicsImageRenderer(size: size).image { context in
            let rect = CGRect(x: 3, y: 2, width: side, height: side)
            context.cgContext.setShadow(offset: CGSize(width: 0, height: 1), blur: 2, color: UIColor(white: 0, alpha: 0.3).cgColor)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: rect).fill()
        }
    }
    
    private static func trackImage(color: UIColor) -> UIImage {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 5, height: 3)).image { _ in
            color.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 5, height: 3), cornerRadius: 1.5).fill()
        }
        return image.resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: 2, bottom: 0, right: 2))
    }
    
    /// Small speaker glyph drawn in code (no SF Symbols on iOS 12), with 0 to 2 sound waves
    private static func speakerImage(waves: Int) -> UIImage {
        let size = CGSize(width: 18, height: 14)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.black.setFill()
            UIColor.black.setStroke()
            let body = UIBezierPath()
            body.move(to: CGPoint(x: 0, y: 4.5))
            body.addLine(to: CGPoint(x: 3, y: 4.5))
            body.addLine(to: CGPoint(x: 7, y: 1))
            body.addLine(to: CGPoint(x: 7, y: 13))
            body.addLine(to: CGPoint(x: 3, y: 9.5))
            body.addLine(to: CGPoint(x: 0, y: 9.5))
            body.close()
            body.fill()
            for wave in 0..<waves {
                let radius = CGFloat(4 + wave * 4)
                let arc = UIBezierPath(arcCenter: CGPoint(x: 6, y: 7), radius: radius, startAngle: -.pi / 4, endAngle: .pi / 4, clockwise: true)
                arc.lineWidth = 1.5
                arc.lineCapStyle = .round
                arc.stroke()
            }
        }.withRenderingMode(.alwaysTemplate)
    }
    
    @IBAction func playButtonPushed(_ sender: Any) {
        player.togglePlayPause()
        refreshPlayButtonTitle()
    }
    
    @IBAction func previousButtonPushed(_ sender: Any) {
        switch player.playerMode {
        case .music:
            player.playPreviousOrReplay()
        case .podcast:
            player.skipBackward()
        }
    }
    
    @IBAction func nextButtonPushed(_ sender: Any) {
        switch player.playerMode {
        case .music:
            player.playNext()
        case .podcast:
            player.skipForward()
        }
    }
    
    @IBAction func repeatButtonPushed(_ sender: Any) {
        player.setRepeatMode(player.repeatMode.nextMode)
        refreshRepeatButton()
    }
    
    @IBAction func shuffleButtonPushed(_ sender: Any) {
        player.toggleShuffle()
        refreshShuffleButton()
        rootView?.scrollToNextPlayingRow()
    }
    
    @IBAction func timeSliderChanged(_ sender: Any) {
        if let timeSliderValue = timeSlider?.value {
            player.seek(toSecond: Double(timeSliderValue))
        }
    }
    
    @IBAction func timeSliderIsChanging(_ sender: Any) {
        if let timeSliderValue = timeSlider?.value {
            let elapsedClockTime = ClockTime(timeInSeconds: Int(timeSliderValue))
            elapsedTimeLabel.text = elapsedClockTime.asShortString()
            let remainingTime = ClockTime(timeInSeconds: Int(Double(timeSliderValue) - ceil(player.duration)))
            remainingTimeLabel.text = remainingTime.asShortString()
        }
    }
    
    @IBAction func airplayButtonPushed(_ sender: Any) {
        appDelegate.userStatistics.usedAction(.airplay)
        let rect = CGRect(x: -100, y: 0, width: 0, height: 0)
        let airplayVolume = MPVolumeView(frame: rect)
        airplayVolume.showsVolumeSlider = false
        self.addSubview(airplayVolume)
        for view: UIView in airplayVolume.subviews {
            if let button = view as? UIButton {
                button.sendActions(for: .touchUpInside)
                break
            }
        }
        airplayVolume.removeFromSuperview()
    }
    
    @IBAction func optionsPressed(_ sender: Any) {
        self.rootView?.optionsPressed()
    }
    
    @IBAction private func displayPlaylistPressed() {
        appDelegate.userStatistics.usedAction(.changePlayerDisplayStyle)
        displayStyle.switchToNextStyle()
        appDelegate.persistentStorage.settings.playerDisplayStyle = displayStyle
        refreshDisplayPlaylistButton()
        renderAnimation()
    }
    
    @IBAction func playerModeChangePressed(_ sender: Any) {
        switch player.playerMode {
        case .music:
            appDelegate.player.setPlayerMode(.podcast)
        case .podcast:
            appDelegate.player.setPlayerMode(.music)
        }
        refreshPlayerModeChangeButton()
    }
    
    @IBAction func titleCompactPressed(_ sender: Any) {
        displayAlbumDetail()
        displayPodcastDetail()
    }
    @IBAction func titleLargePressed(_ sender: Any) {
        displayAlbumDetail()
        displayPodcastDetail()
    }
    @IBAction func artistNameCompactPressed(_ sender: Any) {
        displayArtistDetail()
        displayPodcastDetail()
    }
    @IBAction func artistNameLargePressed(_ sender: Any) {
        displayArtistDetail()
        displayPodcastDetail()
    }
    
    private func displayArtistDetail() {
        if let song = lastDisplayedPlayable?.asSong, let artist = song.artist {
            let artistDetailVC = ArtistDetailVC.instantiateFromAppStoryboard()
            artistDetailVC.artist = artist
            rootView?.closePopupPlayerAndDisplayInLibraryTab(vc: artistDetailVC)
        }
    }
    
    private func displayAlbumDetail() {
        if let song = lastDisplayedPlayable?.asSong, let album = song.album {
            let albumDetailVC = AlbumDetailVC.instantiateFromAppStoryboard()
            albumDetailVC.album = album
            albumDetailVC.songToScrollTo = song
            rootView?.closePopupPlayerAndDisplayInLibraryTab(vc: albumDetailVC)
        }
    }
    
    private func displayPodcastDetail() {
        if let podcastEpisode = lastDisplayedPlayable?.asPodcastEpisode, let podcast = podcastEpisode.podcast {
            let podcastDetailVC = PodcastDetailVC.instantiateFromAppStoryboard()
            podcastDetailVC.podcast = podcast
            podcastDetailVC.episodeToScrollTo = podcastEpisode
            rootView?.closePopupPlayerAndDisplayInLibraryTab(vc: podcastDetailVC)
        }
    }
    
    func renderAnimation(animationDuration: TimeInterval = defaultAnimationDuration) {
        if displayStyle == .compact {
            rootView?.scrollToNextPlayingRow()
            renderAnimationSwitchToCompact(animationDuration: animationDuration)
        } else {
            renderAnimationSwitchToLarge(animationDuration: animationDuration)
        }
        refreshArtworkScale(animated: animationDuration > 0)
    }
    
    /// Apple Music style: the large cover shrinks a little while paused
    private func refreshArtworkScale(animated: Bool) {
        let isLarge = displayStyle == .large
        artworkImage.layer.cornerRadius = isLarge ? 12 : 6
        let isShrunk = isLarge && !player.isPlaying
        let transform = isShrunk ? CGAffineTransform(scaleX: 0.86, y: 0.86) : .identity
        guard artworkContainerView.transform != transform else { return }
        // The cover lifts off the page while playing and settles down when paused
        let shadowOpacity: Float = isShrunk ? 0.1 : 0.3
        if animated {
            let fade = CABasicAnimation(keyPath: "shadowOpacity")
            fade.fromValue = artworkContainerView.layer.shadowOpacity
            fade.toValue = shadowOpacity
            fade.duration = 0.4
            artworkContainerView.layer.add(fade, forKey: "shadowOpacity")
        }
        artworkContainerView.layer.shadowOpacity = shadowOpacity
        let apply = { self.artworkContainerView.transform = transform }
        if animated {
            UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: apply)
        } else {
            apply()
        }
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        // Shadow follows the cover; bounds ignore the pause transform
        artworkContainerView.layer.shadowPath = UIBezierPath(roundedRect: artworkContainerView.bounds, cornerRadius: displayStyle == .large ? 12 : 6).cgPath
    }
    
    private func renderAnimationSwitchToCompact(animationDuration: TimeInterval = defaultAnimationDuration) {
        guard let rootView = self.rootView else { return }
        artworkWidthConstraint.constant = 70
        infoLargeToProgressDistanceConstraint.constant = -30
        bottomControlToProgressDistanceConstraint.constant = 5
        timeSliderToArtworkDistanceConstraint.constant = 10
        elapsedTimeToArtworkDistanceConstraint.constant = timeSliderToArtworkDistanceConstraint.constant + Self.sliderLabelToSliderDistance
        remainingTimeToArtworkDistanceConstraint.constant = timeSliderToArtworkDistanceConstraint.constant + Self.sliderLabelToSliderDistance

        self.infoCompactToArtworkDistanceConstraint?.isActive = false
        self.infoCompactToArtworkDistanceConstraint = NSLayoutConstraint(item: self.titleCompactLabel!,
                           attribute: .leading,
                           relatedBy: .equal,
                           toItem: self.artworkContainerView,
                           attribute: .trailing,
                           multiplier: 1.0,
                           constant: UIView.defaultMarginX)
        self.infoCompactToArtworkDistanceConstraint?.isActive = true
        
        self.artworkXPositionConstraint?.isActive = false
        self.artworkXPositionConstraint = NSLayoutConstraint(item: artworkContainerView!,
                           attribute: .left,
                           relatedBy: .equal,
                           toItem: displayPlaylistButton,
                           attribute: .left,
                           multiplier: 1.0,
                           constant: 16)
        self.artworkXPositionConstraint?.isActive = true
    
        UIView.animate(withDuration: animationDuration/3, delay: animationDuration/2, options: .curveEaseIn, animations: ({
            self.titleCompactLabel.alpha = 1
            self.titleCompactButton.isHidden = false
            self.artistNameCompactLabel.alpha = 1
            self.artistNameCompactButton.isHidden = false
        }), completion: nil)
        UIView.animate(withDuration: animationDuration, delay: 0, options: .curveEaseOut, animations: ({
            self.ratingPlaceholderView.alpha = 0
            self.ratingPlaceholderView.isHidden = true
            self.titleLargeLabel.alpha = 0
            self.titleLargeButton.isHidden = true
            self.artistNameLargeLabel.alpha = 0
            self.artistNameLargeButton.isHidden = true
        }), completion: nil)
        
        rootView.renderAnimationForCompactPlayer(ofHight: PlayerView.frameHeightCompact, animationDuration: animationDuration)

        UIView.animate(withDuration: animationDuration) {
            self.layoutIfNeeded()
        }
    }
    
    static let minInfoLargeToProgressHeight = 10.0
    static let minBottomControlToProgressHeight = 20.0
    static let minRatingToBottomControlHeight = 20.0
    static let minLargeBottomMargin = 16.0
    
    private func renderAnimationSwitchToLarge(animationDuration: TimeInterval = defaultAnimationDuration) {
        guard let rootView = self.rootView else { return }
        infoLargeToProgressDistanceConstraint.constant = Self.minInfoLargeToProgressHeight
        bottomControlToProgressDistanceConstraint.constant = titleLargeLabel.frame.height + artistNameLargeLabel.frame.height + artistToTitleLargeDistanceConstraint.constant + infoLargeToProgressDistanceConstraint.constant + Self.minBottomControlToProgressHeight
        ratingToBottomControlDistanceConstraint.constant = Self.minRatingToBottomControlHeight
        timeSliderToArtworkDistanceConstraint.constant = 18
        elapsedTimeToArtworkDistanceConstraint.constant = timeSliderToArtworkDistanceConstraint.constant + Self.sliderLabelToSliderDistance
        remainingTimeToArtworkDistanceConstraint.constant = timeSliderToArtworkDistanceConstraint.constant + Self.sliderLabelToSliderDistance
        bottomSpaceHeight = Self.minLargeBottomMargin

        let availableRootWidth = rootView.frameSizeWithRotationAdjusment.width - PlayerView.margin.left -  PlayerView.margin.right
        let availableRootHeight = rootView.availableFrameHeightForLargePlayer

        var elementsBelowArtworkHeight = timeSliderToArtworkDistanceConstraint.constant
        elementsBelowArtworkHeight += timeSlider.frame.size.height
        elementsBelowArtworkHeight += infoLargeToProgressDistanceConstraint.constant
        elementsBelowArtworkHeight += titleLargeLabel.frame.size.height
        elementsBelowArtworkHeight += artistToTitleLargeDistanceConstraint.constant
        elementsBelowArtworkHeight += artistNameLargeLabel.frame.size.height
        elementsBelowArtworkHeight += playButton.frame.size.height
        elementsBelowArtworkHeight += ratingToBottomControlDistanceConstraint.constant
        elementsBelowArtworkHeight += ratingPlaceholderView.frame.size.height
        elementsBelowArtworkHeight += bottomSpaceHeight
        
        let planedArtworkHeight = availableRootWidth
        let fullLargeHeight = artworkContainerView.frame.origin.y + planedArtworkHeight + elementsBelowArtworkHeight + bottomSpaceHeight + PlayerView.margin.bottom

        // Set artwork size depending on device height
        if availableRootHeight < fullLargeHeight {
            artworkWidthConstraint.constant = availableRootHeight - (fullLargeHeight-planedArtworkHeight)
        } else {
            artworkWidthConstraint.constant = planedArtworkHeight
            let availableBottomLeftOverSpace = availableRootHeight - fullLargeHeight
            infoLargeToProgressDistanceConstraint.constant += availableBottomLeftOverSpace / 4
            bottomControlToProgressDistanceConstraint.constant += availableBottomLeftOverSpace / 2
            ratingToBottomControlDistanceConstraint.constant += availableBottomLeftOverSpace / 4
            bottomSpaceHeight += availableBottomLeftOverSpace / 4
        }
        
        self.infoCompactToArtworkDistanceConstraint?.isActive = false
        self.infoCompactToArtworkDistanceConstraint = NSLayoutConstraint(item: titleCompactLabel!,
                           attribute: .leading,
                           relatedBy: .lessThanOrEqual,
                           toItem: artworkContainerView,
                           attribute: .trailing,
                           multiplier: 1.0,
                           constant: 0)
        self.infoCompactToArtworkDistanceConstraint?.isActive = true
        
        self.artworkXPositionConstraint?.isActive = false
        self.artworkXPositionConstraint = NSLayoutConstraint(item: artworkContainerView!,
                           attribute: .centerX,
                           relatedBy: .equal,
                           toItem: rootView.view,
                           attribute: .centerX,
                           multiplier: 1.0,
                           constant: 0)
        self.artworkXPositionConstraint?.isActive = true

        self.titleCompactLabel.alpha = 0
        self.titleCompactButton.isHidden = true
        self.artistNameCompactLabel.alpha = 0
        self.artistNameCompactButton.isHidden = true
        
        UIView.animate(withDuration: animationDuration, delay: 0, options: .curveEaseIn, animations: ({
            self.ratingPlaceholderView.alpha = 1
            self.ratingPlaceholderView.isHidden = false
            self.titleLargeLabel.alpha = 1
            self.titleLargeButton.isHidden = false
            self.artistNameLargeLabel.alpha = 1
            self.artistNameLargeButton.isHidden = false
        }), completion: nil)
        
        rootView.renderAnimationForLargePlayer(animationDuration: animationDuration)

        UIView.animate(withDuration: animationDuration) {
            self.layoutIfNeeded()
        }
    }
    
    func viewWillAppear(_ animated: Bool) {
        refreshPlayer()
        renderAnimation(animationDuration: TimeInterval(0.0))
        
        titleCompactLabel.applyAmperfyStyle()
        titleLargeLabel.applyAmperfyStyle()
        artistNameCompactLabel.applyAmperfyStyle()
        artistNameLargeLabel.applyAmperfyStyle()

        timeSlider.setUnicolorThumbImage(thumbSize: 8.0, color: Self.trackFilledColor, for: UIControl.State.normal)
        timeSlider.setUnicolorThumbImage(thumbSize: 28.0, color: Self.trackFilledColor, for: UIControl.State.highlighted)
    }
    
    // handle dark/light mode change
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        timeSlider.setUnicolorThumbImage(thumbSize: 8.0, color: Self.trackFilledColor, for: UIControl.State.normal)
        timeSlider.setUnicolorThumbImage(thumbSize: 28.0, color: Self.trackFilledColor, for: UIControl.State.highlighted)
    }
    
    func refreshPlayButtonTitle() {
        let buttonImg = player.isPlaying ? UIImage.pause : UIImage.play
        playButton.setTitle(nil, for: .normal)
        playButton.setImage(player.isPlaying ? Self.largePause : Self.largePlay, for: .normal)
        refreshArtworkScale(animated: true)
        let playItem = UIBarButtonItem(image: buttonImg, style: .plain, target: self, action: #selector(PlayerView.playButtonPushed))
        let nextImage = player.playerMode == .podcast ? Self.popupSkipForward30 : Self.popupForward
        let nextItem = UIBarButtonItem(image: nextImage, style: .plain, target: self, action: #selector(PlayerView.nextButtonPushed))
        rootView?.popupItem.trailingBarButtonItems = [ playItem, nextItem ]
    }
    
    // The forward assets are far larger than play/pause (121 pt wide): bar items show images at their own size
    private static let popupForward = fitted(UIImage.forward, in: 24)
    private static let popupSkipForward30 = fitted(UIImage.skipForward30, in: 24)
    // Full player: solid glyphs, play/pause a bit taller than previous/next like Apple Music
    private static let largePlay = fitted(UIImage.play, in: largeIconSide)
    private static let largePause = fitted(UIImage.pause, in: largeIconSide)
    private static let largeForward = fitted(UIImage.forward, in: largeIconSide + 6)
    private static let largeBackward = fitted(UIImage.backward, in: largeIconSide + 6)
    private static let largeSkipForward30 = fitted(UIImage.skipForward30, in: largeIconSide - 4)
    private static let largeSkipBackward15 = fitted(UIImage.skipBackward15, in: largeIconSide - 4)
    
    private static func fitted(_ image: UIImage, in side: CGFloat) -> UIImage {
        let scale = min(side / image.size.width, side / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.withRenderingMode(.alwaysTemplate)
    }
    
    func fetchSongInfoAndUpdateViews() {
        guard self.appDelegate.persistentStorage.settings.isOnlineMode else { return }
        guard let song = player.currentlyPlaying?.asSong else { return }
        appDelegate.persistentStorage.persistentContainer.performBackgroundTask() { (context) in
            let syncLibrary = LibraryStorage(context: context)
            let syncer = self.appDelegate.backendProxy.createLibrarySyncer()
            let songAsync = Song(managedObject: context.object(with: song.managedObject.objectID) as! SongMO)
            syncer.sync(song: songAsync, library: syncLibrary)
            syncLibrary.saveContext()
            DispatchQueue.main.async {
                self.refreshCurrentlyPlayingInfo()
            }
        }
    }
    
    func refreshCurrentlyPlayingInfo() {
        refreshArtwork()
        if let playableInfo = player.currentlyPlaying {
            titleCompactLabel.text = playableInfo.title
            titleLargeLabel.text = playableInfo.title
            artistNameCompactLabel.text = playableInfo.creatorName
            // Apple Music shows "Artist — Album" under the title
            let albumName = playableInfo.asSong?.album?.name ?? ""
            artistNameLargeLabel.text = albumName.isEmpty ? playableInfo.creatorName : "\(playableInfo.creatorName) — \(albumName)"
            rootView?.popupItem.title = playableInfo.title
            rootView?.popupItem.subtitle = playableInfo.creatorName
            lastDisplayedPlayable = playableInfo
        } else {
            switch player.playerMode {
            case .music:
                titleCompactLabel.text = "No music playing"
                titleLargeLabel.text = "No music playing"
                rootView?.popupItem.title = "No music playing"
            case .podcast:
                titleCompactLabel.text = "No podcast playing"
                titleLargeLabel.text = "No podcast playing"
                rootView?.popupItem.title = "No podcast playing"
            }
            artistNameCompactLabel.text = ""
            artistNameLargeLabel.text = ""
            rootView?.popupItem.subtitle = ""
            lastDisplayedPlayable = nil
        }
        switch player.playerMode {
        case .music:
            repeatButton.isHidden = false
            shuffleButton.isHidden = false
        case .podcast:
            repeatButton.isHidden = true
            shuffleButton.isHidden = true
        }
    }
    
    func refreshArtwork() {
        if let playableInfo = player.currentlyPlaying {
            artworkImage.display(entity: playableInfo)
            rootView?.changeBackground(forPlayable: playableInfo)
            rootView?.popupItem.image = playableInfo.image(setting: appDelegate.persistentStorage.settings.artworkDisplayPreference)
        } else {
            switch player.playerMode {
            case .music:
                artworkImage.display(image: UIImage.songArtwork)
                rootView?.popupItem.image = UIImage.songArtwork
            case .podcast:
                artworkImage.display(image: UIImage.podcastArtwork)
                rootView?.popupItem.image = UIImage.podcastArtwork
            }
        }
    }

    func refreshTimeInfo() {
        if player.currentlyPlaying != nil {
            timeSlider.minimumValue = 0.0
            timeSlider.maximumValue = Float(player.duration)
            if !timeSlider.isTracking {
                let elapsedClockTime = ClockTime(timeInSeconds: Int(player.elapsedTime))
                elapsedTimeLabel.text = elapsedClockTime.asShortString()
                let remainingTime = ClockTime(timeInSeconds: Int(player.elapsedTime - ceil(player.duration)))
                remainingTimeLabel.text = remainingTime.asShortString()
                timeSlider.value = Float(player.elapsedTime)
            }
            rootView?.popupItem.progress = Float(player.elapsedTime / player.duration)
        } else {
            elapsedTimeLabel.text = "--:--"
            remainingTimeLabel.text = "--:--"
            timeSlider.minimumValue = 0.0
            timeSlider.maximumValue = 1.0
            timeSlider.value = 0.0
            rootView?.popupItem.progress = 0.0
        }
    }
    
    func refreshPlayer() {
        refreshCurrentlyPlayingInfo()
        refreshPlayButtonTitle()
        refreshTimeInfo()
        refreshPrevNextButtons()
        refreshRepeatButton()
        refreshShuffleButton()
        refreshDisplayPlaylistButton()
        refreshPlayerModeChangeButton()
    }
    
    func refreshPrevNextButtons() {
        previousButton.imageView?.contentMode = .center
        nextButton.imageView?.contentMode = .center
        switch player.playerMode {
        case .music:
            previousButton.setImage(Self.largeBackward, for: .normal)
            nextButton.setImage(Self.largeForward, for: .normal)
        case .podcast:
            previousButton.setImage(Self.largeSkipBackward15, for: .normal)
            nextButton.setImage(Self.largeSkipForward30, for: .normal)
        }
    }
    
    func refreshRepeatButton() {
        UIView.performWithoutAnimation {
            switch player.repeatMode {
            case .off:
                repeatButton.setTitle(FontAwesomeIcon.Redo.asString, for: UIControl.State.normal)
                repeatButton.isSelected = false
            case .all:
                repeatButton.setTitle(FontAwesomeIcon.Redo.asString + " all", for: UIControl.State.selected)
                repeatButton.isSelected = true
            case .single:
                repeatButton.setTitle(FontAwesomeIcon.Redo.asString + " 1", for: UIControl.State.selected)
                repeatButton.isSelected = true
            }
            repeatButton.layoutIfNeeded()
        }
    }
    
    func refreshShuffleButton() {
        shuffleButton.imageView?.contentMode = .scaleAspectFit
        if player.isShuffle {
            shuffleButton.setImage(UIImage.shuffle.withRenderingMode(.alwaysTemplate), for: .normal)
            shuffleButton.tintColor = .defaultBlue
        } else {
            shuffleButton.setImage(UIImage.shuffleOff.withRenderingMode(.alwaysTemplate), for: .normal)
            shuffleButton.tintColor = .labelColor
        }
    }
    
    func refreshDisplayPlaylistButton() {
        displayPlaylistButton.imageView?.contentMode = .scaleAspectFit
        if displayStyle == .compact {
            displayPlaylistButton.setImage(UIImage.playerStyleCompact, for: .normal)
        } else {
            displayPlaylistButton.setImage(UIImage.playerStyleLarge, for: .normal)
        }
    }
    
    func refreshPlayerModeChangeButton() {
        playerModeButton.imageView?.contentMode = .scaleAspectFit
        switch player.playerMode {
        case .music:
            playerModeButton.setImage(UIImage.musicalNotes, for: .normal)
        case .podcast:
            playerModeButton.setImage(UIImage.podcast, for: .normal)
        }
    }
    
}

extension PlayerView: MusicPlayable {

    func didStartPlaying() {
        fetchSongInfoAndUpdateViews()
        refreshPlayer()
    }
    
    func didPause() {
        refreshPlayer()
    }
    
    func didStopPlaying() {
        refreshPlayer()
        refreshCurrentlyPlayingInfo()
    }

    func didElapsedTimeChange() {
        refreshTimeInfo()
    }
    
    func didPlaylistChange() {
        refreshPlayer()
    }
    
    func didArtworkChange() {
        refreshArtwork()
    }
    
    func didShuffleChange() {
        refreshShuffleButton()
    }
    
    func didRepeatChange() {
        refreshRepeatButton()
    }

}
