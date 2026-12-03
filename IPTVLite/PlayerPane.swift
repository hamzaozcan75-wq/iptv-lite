import UIKit
import AVKit
import AVFoundation

final class PlayerPane: UIView {
    let controller = AVPlayerViewController()

    private let player = AVPlayer()
    private let topBar = UIView()
    private let titleLabel = makeLabel("", size: 14, weight: .semibold)
    private let subtitleLabel = makeLabel("", size: 11, color: Theme.textSecondary)
    private let favoriteButton = UIButton(type: .system)
    private let tracksButton = UIButton(type: .system)
    private let emptyLabel = makeLabel("Bir kanal, film veya dizi seçin", size: 14, color: Theme.textFaint)
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let statusLabel = makeLabel("", size: 12, color: Theme.textSecondary)

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var currentItem: MediaItem?
    private var fallbackTried = false
    private var lastSave = Date.distantPast
    private var installed = false
    private weak var host: UIViewController?

    var onFavoriteChanged: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    deinit {
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
        }
        statusObservation?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    private func setup() {
        backgroundColor = UIColor.black
        clipsToBounds = true

        controller.view.backgroundColor = UIColor.black
        controller.player = player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        controller.allowsPictureInPicturePlayback = true
        if #available(iOS 14.2, *) {
            controller.canStartPictureInPictureAutomaticallyFromInline = true
        }
        controller.updatesNowPlayingInfoCenter = true
        controller.view.translatesAutoresizingMaskIntoConstraints = true
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        topBar.backgroundColor = UIColor(white: 0, alpha: 0.58)
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.spacing = 1
        textStack.translatesAutoresizingMaskIntoConstraints = false

        favoriteButton.setTitle("☆", for: .normal)
        favoriteButton.setTitleColor(Theme.textSecondary, for: .normal)
        favoriteButton.titleLabel?.font = Theme.font(22)
        favoriteButton.addTarget(self, action: #selector(toggleFavorite), for: .touchUpInside)
        favoriteButton.translatesAutoresizingMaskIntoConstraints = false

        tracksButton.setTitle("CC", for: .normal)
        tracksButton.setTitleColor(Theme.textSecondary, for: .normal)
        tracksButton.titleLabel?.font = Theme.font(12, weight: .bold)
        tracksButton.addTarget(self, action: #selector(showTracks), for: .touchUpInside)
        tracksButton.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 2
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        spinner.color = Theme.textSecondary
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(topBar)
        topBar.addSubview(textStack)
        topBar.addSubview(tracksButton)
        topBar.addSubview(favoriteButton)
        addSubview(emptyLabel)
        addSubview(spinner)
        addSubview(statusLabel)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: topAnchor),
            topBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 48),

            textStack.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: tracksButton.leadingAnchor, constant: -8),

            favoriteButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -10),
            favoriteButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            favoriteButton.widthAnchor.constraint(equalToConstant: 32),
            favoriteButton.heightAnchor.constraint(equalToConstant: 32),

            tracksButton.trailingAnchor.constraint(equalTo: favoriteButton.leadingAnchor, constant: -6),
            tracksButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            tracksButton.widthAnchor.constraint(equalToConstant: 32),
            tracksButton.heightAnchor.constraint(equalToConstant: 32),

            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),

            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),

            statusLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            statusLabel.topAnchor.constraint(equalTo: centerYAnchor, constant: 30),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16)
        ])

        player.automaticallyWaitsToMinimizeStalling = true
        player.volume = 1.0

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 2, preferredTimescale: 600),
            queue: .main) { [weak self] time in
                self?.tick(time)
        }

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appWillResignActive),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(pauseForExternalContent),
                                               name: .pausePlayback,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(itemFailed(_:)),
                                               name: .AVPlayerItemFailedToPlayToEndTime,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(itemStalled(_:)),
                                               name: .AVPlayerItemPlaybackStalled,
                                               object: nil)
    }

    func install(in parent: UIViewController) {
        guard !installed else { return }
        installed = true
        host = parent
        parent.addChild(controller)
        insertSubview(controller.view, at: 0)
        controller.view.frame = bounds
        controller.didMove(toParent: parent)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        controller.view.frame = bounds
    }

    // MARK: - Playback

    func play(item: MediaItem, resume: Double = 0) {
        if currentItem?.key != item.key {
            saveProgress(force: true)
        }
        guard !item.isSeriesIndex else { return }
        guard let url = item.playURL else {
            showError("Bu öğe için geçerli bir yayın adresi yok.")
            return
        }

        currentItem = item
        fallbackTried = false
        titleLabel.text = item.name
        subtitleLabel.text = "\(item.accountName) · \(item.kind.shortTitle)"
        emptyLabel.isHidden = true
        statusLabel.text = ""
        spinner.startAnimating()
        updateFavoriteButtons()
        start(url: url, item: item, resume: resume, isFallback: false)
    }

    private func start(url: URL, item: MediaItem, resume: Double, isFallback: Bool) {
        statusObservation?.invalidate()
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = item.kind == .live ? 2.0 : 4.0
        player.replaceCurrentItem(with: playerItem)
        activateAudioSession()

        statusObservation = playerItem.observe(\.status, options: [.new, .initial]) { [weak self] observed, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                switch observed.status {
                case .readyToPlay:
                    self.spinner.stopAnimating()
                    self.statusLabel.text = ""
                    if resume > 5, item.kind != .live {
                        let time = CMTime(seconds: resume, preferredTimescale: 600)
                        self.player.seek(to: time, toleranceBefore: CMTime.zero, toleranceAfter: CMTime.zero)
                    }
                    self.player.play()
                case .failed:
                    self.spinner.stopAnimating()
                    self.handleFailure(item: item, error: observed.error, isFallback: isFallback)
                default:
                    break
                }
            }
        }

        player.play()
    }

    private func handleFailure(item: MediaItem, error: Error?, isFallback: Bool) {
        if !isFallback, !fallbackTried,
           let fallback = item.fallbackURL, fallback != item.url,
           let url = URL(string: fallback) {
            fallbackTried = true
            statusLabel.text = "Alternatif adres deneniyor…"
            start(url: url, item: item, resume: 0, isFallback: true)
            return
        }
        let message = error?.localizedDescription ?? "Bilinmeyen hata"
        statusLabel.text = "Yayın açılamadı"
        showError("Yayın açılamadı.\n\(message)", item: item)
    }

    func stop() {
        saveProgress(force: true)
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentItem = nil
        titleLabel.text = ""
        subtitleLabel.text = ""
        emptyLabel.isHidden = false
        spinner.stopAnimating()
        statusLabel.text = ""
        updateFavoriteButtons()
    }

    /// Stops audio when another tab (for example YouTube) starts playing.
    @objc private func pauseForExternalContent() {
        guard currentItem != nil else { return }
        saveProgress(force: true)
        player.pause()
        statusLabel.text = "Oynatma duraklatıldı"
    }

    func saveProgress(force: Bool = false) {
        guard let item = currentItem, item.kind != .live, let playerItem = player.currentItem else { return }
        let seconds = CMTimeGetSeconds(player.currentTime())
        guard seconds.isFinite, seconds > 0 else { return }
        let duration = playerItem.duration.seconds
        if force || Date().timeIntervalSince(lastSave) > 10 {
            lastSave = Date()
            Store.shared.saveProgress(item: item,
                                      seconds: seconds,
                                      duration: duration.isFinite ? duration : 0)
        }
    }

    private func tick(_ time: CMTime) {
        guard let item = currentItem, item.kind != .live else { return }
        let seconds = CMTimeGetSeconds(time)
        guard seconds.isFinite, seconds > 0 else { return }
        if Date().timeIntervalSince(lastSave) > 10 {
            lastSave = Date()
            let duration = player.currentItem?.duration.seconds ?? 0
            Store.shared.saveProgress(item: item,
                                      seconds: seconds,
                                      duration: duration.isFinite ? duration : 0)
        }
    }

    @objc private func appWillResignActive() {
        saveProgress(force: true)
    }

    @objc private func itemFailed(_ note: Notification) {
        guard let failed = note.object as? AVPlayerItem, failed === player.currentItem,
              let item = currentItem else { return }
        handleFailure(item: item, error: note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error,
                      isFallback: fallbackTried)
    }

    @objc private func itemStalled(_ note: Notification) {
        guard let stalled = note.object as? AVPlayerItem, stalled === player.currentItem,
              let item = currentItem else { return }
        statusLabel.text = "Bağlantı yeniden kuruluyor…"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self = self, self.currentItem?.key == item.key else { return }
            self.player.play()
        }
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    // MARK: - Favorite and tracks

    private func updateFavoriteButtons() {
        let favorite = currentItem.map { Store.shared.isFavorite($0) } ?? false
        favoriteButton.setTitle(favorite ? "★" : "☆", for: .normal)
        favoriteButton.setTitleColor(favorite ? Theme.accent : Theme.textSecondary, for: .normal)
        favoriteButton.isHidden = currentItem == nil
        tracksButton.isHidden = currentItem == nil
    }

    @objc private func toggleFavorite() {
        guard let item = currentItem else { return }
        Store.shared.toggleFavorite(item)
        updateFavoriteButtons()
        onFavoriteChanged?()
    }

    @objc private func showTracks() {
        guard let host = host, let playerItem = player.currentItem else { return }
        guard let asset = playerItem.asset as? AVURLAsset else { return }
        let audio = asset.mediaSelectionGroup(forMediaCharacteristic: .audible)
        let subtitles = asset.mediaSelectionGroup(forMediaCharacteristic: .legible)

        if audio == nil && subtitles == nil {
            let alert = UIAlertController(title: "Ses / Altyazı",
                                          message: "Bu yayında seçilebilir ses veya altyazı parçası yok.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Tamam", style: .default))
            host.present(alert, animated: true)
            return
        }

        let picker = TrackPickerViewController(playerItem: playerItem,
                                               audioGroup: audio,
                                               subtitleGroup: subtitles)
        let navigation = UINavigationController(rootViewController: picker)
        navigation.navigationBar.barTintColor = Theme.panel
        navigation.navigationBar.tintColor = Theme.accent
        navigation.navigationBar.titleTextAttributes = [.foregroundColor: Theme.text]
        navigation.navigationBar.isTranslucent = false
        navigation.modalPresentationStyle = .popover
        if let popover = navigation.popoverPresentationController {
            popover.sourceView = tracksButton
            popover.sourceRect = tracksButton.bounds
            popover.permittedArrowDirections = .any
        }
        host.present(navigation, animated: true, completion: nil)
    }

    // MARK: - Errors

    private func showError(_ message: String, item: MediaItem? = nil) {
        guard let host = host, host.presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Oynatma hatası", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Tamam", style: .default))

        if let item = item,
           let url = item.playURL,
           let vlcScheme = URL(string: "vlc-x-callback://"),
           UIApplication.shared.canOpenURL(vlcScheme) {
            let encoded = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let vlcURL = URL(string: "vlc-x-callback://x-callback-url/stream?url=\(encoded)") {
                alert.addAction(UIAlertAction(title: "VLC'de aç", style: .default) { _ in
                    UIApplication.shared.open(vlcURL, options: [:], completionHandler: nil)
                })
            }
        }
        host.present(alert, animated: true, completion: nil)
    }
}
