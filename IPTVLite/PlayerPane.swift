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
#if MODERN
    private let fullscreenButton = UIButton(type: .system)
    private var fullscreenContainer: FullscreenPlayerViewController?
#endif
    private let emptyLabel = makeLabel("Bir kanal, film veya dizi seçin", size: 14, color: Theme.textFaint)
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let statusLabel = makeLabel("", size: 12, color: Theme.textSecondary)

    // Seek controls for movies and episodes. They stay visible so the user can
    // scrub forward/backward without waiting for the native player controls.
    private let seekBar = UIView()
    private let rewindButton = UIButton(type: .system)
    private let playPauseButton = UIButton(type: .system)
    private let forwardButton = UIButton(type: .system)
    private let slider = UISlider()
    private let elapsedLabel = makeLabel("0:00", size: 10, color: Theme.textSecondary)
    private let durationLabel = makeLabel("0:00", size: 10, color: Theme.textSecondary)

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var currentItem: MediaItem?
    private var currentURL: URL?
    private var currentResume: Double = 0
    private var fallbackTried = false
    private var failureHandled = false
    private var lastSave = Date.distantPast
    private var installed = false
    private var isSeeking = false
    private var videoCheckWorkItem: DispatchWorkItem?
    private var reconnectWorkItem: DispatchWorkItem?
    private var reconnectAttempt = 0
    private var lastLiveTime: Double = -1
    private var lastLiveTick = Date()
    private var vlcPresented = false
    private weak var host: UIViewController?

    #if MODERN
    private enum PlaybackRoute {
        case avPlayer
        case bundled
    }

    // Startup watchdog for VOD streams that never reach playback.
    private var vodStartWorkItem: DispatchWorkItem?
    #endif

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
        videoCheckWorkItem?.cancel()
        reconnectWorkItem?.cancel()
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

#if MODERN
        fullscreenButton.setTitle("Tam Ekran", for: .normal)
        fullscreenButton.setTitleColor(.white, for: .normal)
        fullscreenButton.titleLabel?.font = Theme.font(12, weight: .semibold)
        fullscreenButton.backgroundColor = UIColor(white: 1, alpha: 0.14)
        fullscreenButton.layer.cornerRadius = 6
        fullscreenButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        fullscreenButton.setContentHuggingPriority(.required, for: .horizontal)
        fullscreenButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        fullscreenButton.addTarget(self, action: #selector(fullscreenTapped), for: .touchUpInside)
        fullscreenButton.translatesAutoresizingMaskIntoConstraints = false
#endif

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
#if MODERN
        topBar.addSubview(fullscreenButton)
#endif
        addSubview(emptyLabel)
        addSubview(spinner)
        addSubview(statusLabel)
        setupSeekBar()

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: topAnchor),
            topBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 48),

            textStack.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: tracksButton.leadingAnchor, constant: -8),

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

#if MODERN
        NSLayoutConstraint.activate([
            fullscreenButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -10),
            fullscreenButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            fullscreenButton.heightAnchor.constraint(equalToConstant: 28),

            favoriteButton.trailingAnchor.constraint(equalTo: fullscreenButton.leadingAnchor, constant: -6),
            favoriteButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            favoriteButton.widthAnchor.constraint(equalToConstant: 32),
            favoriteButton.heightAnchor.constraint(equalToConstant: 32)
        ])
#else
        NSLayoutConstraint.activate([
            favoriteButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -10),
            favoriteButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            favoriteButton.widthAnchor.constraint(equalToConstant: 32),
            favoriteButton.heightAnchor.constraint(equalToConstant: 32)
        ])
#endif

        player.automaticallyWaitsToMinimizeStalling = true
        player.volume = 1.0

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600),
            queue: .main) { [weak self] time in
                self?.tick(time)
        }

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appWillResignActive),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(pauseForExternalContent(_:)),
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
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(itemEnded(_:)),
                                               name: .AVPlayerItemDidPlayToEndTime,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(audioSessionInterrupted(_:)),
                                               name: AVAudioSession.interruptionNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(audioRouteChanged(_:)),
                                               name: AVAudioSession.routeChangeNotification,
                                               object: nil)
    }

    private func setupSeekBar() {
        seekBar.backgroundColor = UIColor(white: 0, alpha: 0.68)
        seekBar.translatesAutoresizingMaskIntoConstraints = false
        seekBar.isHidden = true
        addSubview(seekBar)

        rewindButton.setTitle("−10", for: .normal)
        rewindButton.setTitleColor(.white, for: .normal)
        rewindButton.titleLabel?.font = Theme.font(12, weight: .bold)
        rewindButton.addTarget(self, action: #selector(rewindTapped), for: .touchUpInside)
        rewindButton.translatesAutoresizingMaskIntoConstraints = false

        playPauseButton.setTitle("▶", for: .normal)
        playPauseButton.setTitleColor(.white, for: .normal)
        playPauseButton.titleLabel?.font = Theme.font(13, weight: .bold)
        playPauseButton.addTarget(self, action: #selector(playPauseTapped), for: .touchUpInside)
        playPauseButton.translatesAutoresizingMaskIntoConstraints = false

        forwardButton.setTitle("+10", for: .normal)
        forwardButton.setTitleColor(.white, for: .normal)
        forwardButton.titleLabel?.font = Theme.font(12, weight: .bold)
        forwardButton.addTarget(self, action: #selector(forwardTapped), for: .touchUpInside)
        forwardButton.translatesAutoresizingMaskIntoConstraints = false

        slider.minimumValue = 0
        slider.maximumValue = 1
        slider.isContinuous = true
        slider.minimumTrackTintColor = Theme.accent
        slider.maximumTrackTintColor = UIColor(white: 0.7, alpha: 0.5)
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.addTarget(self, action: #selector(sliderTouchDown), for: .touchDown)
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderTouchUp), for: .touchUpInside)
        slider.addTarget(self, action: #selector(sliderTouchUp), for: .touchUpOutside)
        slider.addTarget(self, action: #selector(sliderTouchUp), for: .touchCancel)

        elapsedLabel.textAlignment = .right
        elapsedLabel.translatesAutoresizingMaskIntoConstraints = false
        durationLabel.textAlignment = .left
        durationLabel.translatesAutoresizingMaskIntoConstraints = false

        seekBar.addSubview(rewindButton)
        seekBar.addSubview(playPauseButton)
        seekBar.addSubview(forwardButton)
        seekBar.addSubview(slider)
        seekBar.addSubview(elapsedLabel)
        seekBar.addSubview(durationLabel)

        NSLayoutConstraint.activate([
            seekBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            seekBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            seekBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            seekBar.heightAnchor.constraint(equalToConstant: 38),

            rewindButton.leadingAnchor.constraint(equalTo: seekBar.leadingAnchor, constant: 6),
            rewindButton.centerYAnchor.constraint(equalTo: seekBar.centerYAnchor),
            rewindButton.widthAnchor.constraint(equalToConstant: 36),
            rewindButton.heightAnchor.constraint(equalToConstant: 32),

            playPauseButton.leadingAnchor.constraint(equalTo: rewindButton.trailingAnchor, constant: 2),
            playPauseButton.centerYAnchor.constraint(equalTo: seekBar.centerYAnchor),
            playPauseButton.widthAnchor.constraint(equalToConstant: 34),
            playPauseButton.heightAnchor.constraint(equalToConstant: 32),

            forwardButton.leadingAnchor.constraint(equalTo: playPauseButton.trailingAnchor, constant: 2),
            forwardButton.centerYAnchor.constraint(equalTo: seekBar.centerYAnchor),
            forwardButton.widthAnchor.constraint(equalToConstant: 36),
            forwardButton.heightAnchor.constraint(equalToConstant: 32),

            slider.leadingAnchor.constraint(equalTo: forwardButton.trailingAnchor, constant: 6),
            slider.centerYAnchor.constraint(equalTo: seekBar.centerYAnchor),

            elapsedLabel.leadingAnchor.constraint(equalTo: slider.trailingAnchor, constant: 6),
            elapsedLabel.centerYAnchor.constraint(equalTo: seekBar.centerYAnchor),
            elapsedLabel.widthAnchor.constraint(equalToConstant: 40),

            durationLabel.leadingAnchor.constraint(equalTo: elapsedLabel.trailingAnchor, constant: 2),
            durationLabel.trailingAnchor.constraint(equalTo: seekBar.trailingAnchor, constant: -8),
            durationLabel.centerYAnchor.constraint(equalTo: seekBar.centerYAnchor),
            durationLabel.widthAnchor.constraint(equalToConstant: 40)
        ])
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
#if MODERN
        if fullscreenContainer == nil {
            controller.view.frame = bounds
        }
#else
        controller.view.frame = bounds
#endif
    }

#if MODERN
    @objc private func fullscreenTapped() {
        presentFullscreen()
    }

    private func presentFullscreen() {
        guard let host = host,
              host.presentedViewController == nil,
              fullscreenContainer == nil,
              !vlcPresented else { return }

        let container = FullscreenPlayerViewController()
        container.modalPresentationStyle = .fullScreen
        container.view.backgroundColor = .black
        container.onDisappear = { [weak self] in
            self?.restoreInlinePlayer()
        }

        controller.willMove(toParent: nil)
        controller.view.removeFromSuperview()
        controller.removeFromParent()

        container.addChild(controller)
        controller.view.frame = container.view.bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.view.addSubview(controller.view)
        controller.didMove(toParent: container)

        let closeButton = UIButton(type: .system)
        closeButton.setTitle("✕ Kapat", for: .normal)
        closeButton.setTitleColor(.white, for: .normal)
        closeButton.titleLabel?.font = Theme.font(14, weight: .semibold)
        closeButton.backgroundColor = UIColor(white: 0, alpha: 0.65)
        closeButton.layer.cornerRadius = 15
        closeButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        closeButton.addTarget(self, action: #selector(closeFullscreen), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        container.view.addSubview(closeButton)
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: container.view.safeAreaLayoutGuide.topAnchor, constant: 10),
            closeButton.trailingAnchor.constraint(equalTo: container.view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            closeButton.heightAnchor.constraint(equalToConstant: 30)
        ])

        fullscreenContainer = container
        host.present(container, animated: true, completion: nil)
    }

    @objc private func closeFullscreen() {
        guard let container = fullscreenContainer else { return }
        container.dismiss(animated: true) { [weak self] in
            self?.restoreInlinePlayer()
        }
    }

    private func restoreInlinePlayer() {
        guard let host = host else {
            fullscreenContainer = nil
            return
        }
        if controller.parent !== host {
            controller.willMove(toParent: nil)
            controller.view.removeFromSuperview()
            controller.removeFromParent()

            host.addChild(controller)
            insertSubview(controller.view, at: 0)
            controller.view.frame = bounds
            controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            controller.didMove(toParent: host)
        }
        fullscreenContainer = nil
    }
#endif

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

        // At most one stream may be audible. Pause the other IPTV panes
        // (including the bundled VLC window) and stop YouTube before the new
        // item replaces the current one. `self` is excluded so this pane is
        // not paused by its own notification.
        NotificationCenter.default.post(name: .pausePlayback, object: self)
        NotificationCenter.default.post(name: .iptvPlaybackStarted, object: nil)

        statusObservation?.invalidate()
        videoCheckWorkItem?.cancel()
        videoCheckWorkItem = nil
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil

        #if MODERN
        vodStartWorkItem?.cancel()
        vodStartWorkItem = nil
        if let container = fullscreenContainer {
            container.dismiss(animated: false) { [weak self] in
                self?.restoreInlinePlayer()
            }
        }
        #endif

        currentItem = item
        currentURL = url
        currentResume = resume
        fallbackTried = false
        failureHandled = false
        reconnectAttempt = 0
        vlcPresented = false
        titleLabel.text = item.name
        subtitleLabel.text = "\(item.accountName) · \(item.kind.shortTitle)"
        emptyLabel.isHidden = true
        statusLabel.text = ""
        spinner.startAnimating()
        updateFavoriteButtons()
        updateSeekBarVisibility()

        #if MODERN
        if route(for: item) == .bundled {
            startBundled(item: item, url: url, resume: resume)
            return
        }
        #endif

        start(url: url, item: item, resume: resume, isFallback: false)
    }

    #if MODERN
    /// Current-iOS playback router. AVPlayer stays the first choice for the
    /// containers it supports (HLS, MP4, MOV). Known AVPlayer-incompatible
    /// containers go straight to the bundled libVLC engine instead of waiting
    /// for a failed AVPlayer attempt, which keeps startup fast and avoids
    /// audio-only playback on older devices.
    private func route(for item: MediaItem) -> PlaybackRoute {
        guard let url = item.playURL else { return .avPlayer }
        return route(forURL: url)
    }

    private func route(forURL url: URL) -> PlaybackRoute {
        switch url.pathExtension.lowercased() {
        case "mkv", "avi", "wmv", "flv", "webm", "ts", "m2ts", "mts",
             "mpg", "mpeg", "vob", "ogv", "rm", "rmvb", "divx", "asf", "f4v":
            return .bundled
        default:
            return .avPlayer
        }
    }

    private func startBundled(item: MediaItem, url: URL, resume: Double) {
        spinner.stopAnimating()
        statusLabel.text = "Dahili oynatıcıyla açılıyor…"
        // Keep exactly one engine alive: release the AVPlayer item before the
        // libVLC view controller starts its own media pipeline.
        player.pause()
        player.replaceCurrentItem(with: nil)
        if !presentVLC(item: item, resume: resume) {
            statusLabel.text = ""
            spinner.startAnimating()
            start(url: url, item: item, resume: resume, isFallback: false)
        }
    }

    private func resumePosition(for item: MediaItem) -> Double {
        guard item.kind != .live else { return 0 }
        let seconds = player.currentTime().seconds
        if seconds.isFinite, seconds > 1 { return seconds }
        return currentResume
    }
    #endif

    private func start(url: URL, item: MediaItem, resume: Double, isFallback: Bool) {
        statusObservation?.invalidate()
        videoCheckWorkItem?.cancel()
        videoCheckWorkItem = nil
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        failureHandled = false
        currentURL = url
        lastLiveTime = -1
        lastLiveTick = Date()

        // Precise duration parsing is only needed for VOD seeking/progress. On
        // live HLS it forces extra playlist parsing on the old iPad for no gain.
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetPreferPreciseDurationAndTimingKey: item.kind != .live
        ])
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = item.kind == .live ? 2.0 : 4.0
        player.replaceCurrentItem(with: playerItem)
        activateAudioSession()

        statusObservation = playerItem.observe(\.status, options: [.new, .initial]) { [weak self] observed, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                guard self.currentItem?.key == item.key, !self.vlcPresented else { return }
                switch observed.status {
                case .readyToPlay:
                    self.spinner.stopAnimating()
                    self.statusLabel.text = ""
                    self.reconnectAttempt = 0
                    if resume > 5, item.kind != .live {
                        let time = CMTime(seconds: resume, preferredTimescale: 600)
                        self.player.seek(to: time, toleranceBefore: CMTime.zero, toleranceAfter: CMTime.zero)
                    }
                    self.player.play()
                    self.scheduleVideoCheck(item: item, playerItem: playerItem)
                    #if MODERN
                    self.vodStartWorkItem?.cancel()
                    self.vodStartWorkItem = nil
                    #endif
                case .failed:
                    self.spinner.stopAnimating()
                    self.handleFailure(item: item, error: observed.error, usedFallback: isFallback)
                default:
                    break
                }
            }
        }

        player.play()

        #if MODERN
        scheduleVODStartCheck(item: item)
        #endif
    }

    /// AVPlayer keeps playing audio for streams whose video codec it cannot
    /// decode. Detect that case and switch to the VLC engine.
    private func scheduleVideoCheck(item: MediaItem, playerItem: AVPlayerItem, attempt: Int = 0) {
        videoCheckWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self,
                  self.currentItem?.key == item.key,
                  !self.vlcPresented,
                  self.player.currentItem === playerItem else { return }

            let size = playerItem.presentationSize
            if size.width > 1 && size.height > 1 {
                return
            }

            // Do not interrupt a modal player (for example the native
            // full-screen AVPlayer view). Check again after it is dismissed.
            if self.host?.presentedViewController != nil && attempt < 6 {
                self.scheduleVideoCheck(item: item, playerItem: playerItem, attempt: attempt + 1)
                return
            }

            // While the stream is still opening, wait for the first frames.
            if self.player.timeControlStatus != .playing && attempt < 4 {
                self.scheduleVideoCheck(item: item, playerItem: playerItem, attempt: attempt + 1)
                return
            }

            self.presentVLC(item: item, resume: self.currentResume)
        }
        videoCheckWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: work)
    }

    private func handleFailure(item: MediaItem, error: Error?, usedFallback: Bool) {
        guard currentItem?.key == item.key, !vlcPresented else { return }
        if failureHandled { return }
        failureHandled = true

        if !usedFallback, !fallbackTried,
           let fallback = item.fallbackURL, fallback != item.url,
           let url = URL(string: fallback) {
            fallbackTried = true

            #if MODERN
            // If the provider's backup address is a raw TS/MKV-style stream,
            // hand it directly to libVLC instead of trying AVPlayer again.
            if route(forURL: url) == .bundled {
                var fallbackItem = item
                fallbackItem.url = fallback
                fallbackItem.fallbackURL = nil
                if presentVLC(item: fallbackItem,
                              resume: resumePosition(for: item)) {
                    return
                }
            }
            #endif

            statusLabel.text = "Alternatif adres deneniyor…"
            spinner.startAnimating()
            start(url: url, item: item, resume: 0, isFallback: true)
            return
        }

        if item.kind == .live, reconnectAttempt < 2 {
            reconnectAttempt += 1
            scheduleAVReconnect(item: item)
            return
        }

        presentVLC(item: item, resume: currentResume)
    }

    private func scheduleAVReconnect(item: MediaItem) {
        reconnectWorkItem?.cancel()
        let delay = min(pow(2.0, Double(reconnectAttempt)), 8.0)
        statusLabel.text = "Bağlantı yeniden kuruluyor…"
        spinner.startAnimating()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.currentItem?.key == item.key, !self.vlcPresented else { return }
            guard let url = self.currentURL ?? item.playURL else { return }
            self.reconnectWorkItem = nil
            self.start(url: url,
                       item: item,
                       resume: self.currentResume,
                       isFallback: self.fallbackTried)
        }
        reconnectWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func stop() {
        saveProgress(force: true)
        statusObservation?.invalidate()
        videoCheckWorkItem?.cancel()
        videoCheckWorkItem = nil
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentItem = nil
        currentURL = nil
        currentResume = 0
        lastLiveTime = -1
        lastLiveTick = Date()
        #if MODERN
        vodStartWorkItem?.cancel()
        vodStartWorkItem = nil
        if let container = fullscreenContainer {
            container.dismiss(animated: false) { [weak self] in
                self?.restoreInlinePlayer()
            }
        }
        #endif
        titleLabel.text = ""
        subtitleLabel.text = ""
        emptyLabel.isHidden = false
        spinner.stopAnimating()
        statusLabel.text = ""
        seekBar.isHidden = true
        updateFavoriteButtons()
    }

    /// Stops audio when another tab or another pane starts playing. A pane
    /// never pauses itself when it posts the notification.
    @objc private func pauseForExternalContent(_ note: Notification) {
        if let sender = note.object as? PlayerPane, sender === self { return }
        guard currentItem != nil else { return }
        saveProgress(force: true)
        player.pause()
        updatePlayPauseButton()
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
        guard let item = currentItem else { return }
        if item.kind == .live {
            liveWatchdog(time: time, item: item)
            return
        }
        updateSeekLabels(time: time)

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

    #if MODERN
    /// Modern iOS: if a VOD stream has still not started after the grace
    /// period, hand it to the bundled engine instead of leaving the user on
    /// a silent black screen. Reaching `.readyToPlay` cancels this check.
    private func scheduleVODStartCheck(item: MediaItem) {
        vodStartWorkItem?.cancel()
        vodStartWorkItem = nil
        guard item.kind != .live else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self = self,
                  self.currentItem?.key == item.key,
                  !self.vlcPresented else { return }
            // Only a stream that never started is handed off. A user pause
            // (`.paused`) or normal playback (`.playing`) must be left alone.
            guard self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
            let seconds = self.player.currentTime().seconds
            guard !(seconds.isFinite && seconds > 1) else { return }
            self.presentVLC(item: item,
                            resume: self.resumePosition(for: item))
        }
        vodStartWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
    }
    #endif

    /// AVPlayer does not always post a stall notification when a live stream
    /// silently freezes. If the playback clock does not move for 12 seconds
    /// while AVPlayer is waiting, rebuild the item and reconnect.
    private func liveWatchdog(time: CMTime, item: MediaItem) {
        guard !vlcPresented else { return }
        let seconds = CMTimeGetSeconds(time)
        guard seconds.isFinite, seconds > 0 else { return }

        if seconds != lastLiveTime {
            lastLiveTime = seconds
            lastLiveTick = Date()
            return
        }

        guard Date().timeIntervalSince(lastLiveTick) > 12,
              player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
              reconnectWorkItem == nil else { return }

        reconnectAttempt += 1
        failureHandled = false
        scheduleAVReconnect(item: item)
    }

    private func updateSeekLabels(time: CMTime) {
        guard !isSeeking, let playerItem = player.currentItem else { return }
        let seconds = CMTimeGetSeconds(time)
        let duration = playerItem.duration.seconds
        guard seconds.isFinite, seconds >= 0, duration.isFinite, duration > 0 else {
            updatePlayPauseButton()
            return
        }
        slider.value = Float(min(max(seconds / duration, 0), 1))
        elapsedLabel.text = PlayerPane.format(seconds: seconds)
        durationLabel.text = PlayerPane.format(seconds: duration)
        updatePlayPauseButton()
    }

    private func updatePlayPauseButton() {
        let playing = player.rate > 0 && player.timeControlStatus != .paused
        playPauseButton.setTitle(playing ? "❚❚" : "▶", for: .normal)
    }

    private func updateSeekBarVisibility() {
        let visible = currentItem != nil && currentItem?.kind != .live
        seekBar.isHidden = !visible
        if !visible {
            isSeeking = false
            slider.value = 0
            elapsedLabel.text = "0:00"
            durationLabel.text = "0:00"
        }
    }

    @objc private func appWillResignActive() {
        saveProgress(force: true)
    }

    @objc private func itemFailed(_ note: Notification) {
        guard let failed = note.object as? AVPlayerItem, failed === player.currentItem,
              let item = currentItem else { return }
        handleFailure(item: item,
                      error: note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error,
                      usedFallback: fallbackTried)
    }

    @objc private func itemStalled(_ note: Notification) {
        guard let stalled = note.object as? AVPlayerItem, stalled === player.currentItem,
              let item = currentItem, !vlcPresented else { return }

        if item.kind == .live {
            guard reconnectWorkItem == nil else { return }
            reconnectAttempt += 1
            failureHandled = false
            scheduleAVReconnect(item: item)
        } else {
            statusLabel.text = "Bağlantı bekleniyor…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self = self, self.currentItem?.key == item.key, !self.vlcPresented else { return }
                if self.player.timeControlStatus != .playing {
                    self.player.play()
                }
            }
        }
    }

    @objc private func itemEnded(_ note: Notification) {
        guard let ended = note.object as? AVPlayerItem, ended === player.currentItem,
              let item = currentItem, item.kind == .live, !vlcPresented else { return }
        reconnectAttempt += 1
        failureHandled = false
        scheduleAVReconnect(item: item)
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    @objc private func audioSessionInterrupted(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            guard currentItem != nil, !vlcPresented else { return }
            saveProgress(force: true)
            player.pause()
            updatePlayPauseButton()
        case .ended:
            if currentItem != nil, !vlcPresented {
                activateAudioSession()
            }
        @unknown default:
            break
        }
    }

    @objc private func audioRouteChanged(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
              reason == .oldDeviceUnavailable,
              currentItem != nil, !vlcPresented else { return }
        saveProgress(force: true)
        player.pause()
        updatePlayPauseButton()
    }

    // MARK: - Seek actions

    @objc private func playPauseTapped() {
        guard currentItem != nil else { return }
        if player.rate > 0 {
            player.pause()
        } else {
            // Silences the other IPTV pane and YouTube, but not this pane.
            NotificationCenter.default.post(name: .pausePlayback, object: self)
            NotificationCenter.default.post(name: .iptvPlaybackStarted, object: nil)
            player.play()
        }
        updatePlayPauseButton()
    }

    @objc private func rewindTapped() {
        seek(by: -10)
    }

    @objc private func forwardTapped() {
        seek(by: 10)
    }

    private func seek(by delta: Double) {
        guard let item = currentItem, item.kind != .live else { return }
        let current = player.currentTime().seconds
        guard current.isFinite else { return }
        let duration = player.currentItem?.duration.seconds ?? 0
        var target = current + delta
        if duration.isFinite, duration > 0 {
            target = min(max(target, 0), max(duration - 1, 0))
        } else {
            target = max(target, 0)
        }
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: CMTime.zero,
                    toleranceAfter: CMTime.zero)
        updatePlayPauseButton()
    }

    @objc private func sliderTouchDown() {
        isSeeking = true
    }

    @objc private func sliderChanged() {
        guard let item = currentItem, item.kind != .live else { return }
        let duration = player.currentItem?.duration.seconds ?? 0
        if duration.isFinite, duration > 0 {
            elapsedLabel.text = PlayerPane.format(seconds: duration * Double(slider.value))
        }
    }

    @objc private func sliderTouchUp() {
        guard let item = currentItem, item.kind != .live else {
            isSeeking = false
            return
        }
        let duration = player.currentItem?.duration.seconds ?? 0
        if duration.isFinite, duration > 0 {
            let target = duration * Double(slider.value)
            player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                        toleranceBefore: CMTime.zero,
                        toleranceAfter: CMTime.zero)
        }
        isSeeking = false
    }

    private static func format(seconds: Double) -> String {
        let total = max(Int(seconds.rounded()), 0)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    // MARK: - Favorite and tracks

    private func updateFavoriteButtons() {
        let favorite = currentItem.map { Store.shared.isFavorite($0) } ?? false
        favoriteButton.setTitle(favorite ? "★" : "☆", for: .normal)
        favoriteButton.setTitleColor(favorite ? Theme.accent : Theme.textSecondary, for: .normal)
        favoriteButton.isHidden = currentItem == nil
        tracksButton.isHidden = currentItem == nil
#if MODERN
        fullscreenButton.isHidden = currentItem == nil
#endif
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
                                          message: "AVPlayer bu yayında seçilebilir ses veya altyazı parçası bulamadı. Uygulamadaki dahili oynatıcı daha fazla parçayı destekler.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Dahili oynatıcıyla aç", style: .default) { [weak self] _ in
                guard let self = self, let item = self.currentItem else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self.presentVLC(item: item, resume: self.currentResume)
                }
            })
            alert.addAction(UIAlertAction(title: "Tamam", style: .cancel, handler: nil))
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

    // MARK: - VLC fallback

    @discardableResult
    func presentVLC(item: MediaItem, resume: Double) -> Bool {
        guard !vlcPresented, let host = host, host.presentedViewController == nil else {
            return false
        }
        vlcPresented = true
        saveProgress(force: true)
        player.pause()
        statusObservation?.invalidate()
        spinner.stopAnimating()
        statusLabel.text = "Dahili oynatıcıyla oynatılıyor…"

        #if MODERN
        // Only one engine may hold a pipeline. Releasing the AVPlayer item
        // before libVLC starts keeps memory and audio output under control.
        videoCheckWorkItem?.cancel()
        videoCheckWorkItem = nil
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        player.replaceCurrentItem(with: nil)
        vodStartWorkItem?.cancel()
        vodStartWorkItem = nil
        #endif

        let controller = VLCPlayerViewController(item: item, startSeconds: resume)
        controller.modalPresentationStyle = .fullScreen
        controller.onClose = { [weak self] in
            guard let self = self else { return }
            self.vlcPresented = false
            if self.currentItem?.key == item.key {
                self.stop()
            }
        }
        host.present(controller, animated: true, completion: nil)
        return true
    }

    // MARK: - Errors

    private func showError(_ message: String, item: MediaItem? = nil) {
        guard let host = host, host.presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Oynatma hatası", message: message, preferredStyle: .alert)

        if let item = item {
            // The decoders ship inside the app, so the bundled libVLC engine is
            // enough. A separate VLC app install is no longer required.
            alert.addAction(UIAlertAction(title: "Dahili oynatıcıyla dene", style: .default) { [weak self] _ in
                guard let self = self else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self.presentVLC(item: item, resume: self.currentResume)
                }
            })
        }

        alert.addAction(UIAlertAction(title: "Tamam", style: .cancel, handler: nil))
        host.present(alert, animated: true, completion: nil)
    }
}

#if MODERN
private final class FullscreenPlayerViewController: UIViewController {
    var onDisappear: (() -> Void)?

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            onDisappear?()
        }
    }
}
#endif
