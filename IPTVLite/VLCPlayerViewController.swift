import UIKit
import AVFoundation
import MobileVLCKit

/// Full-screen player backed by libVLC. It is used for streams whose video
/// codec is not supported by AVPlayer (MKV, AVI, some HEVC/MPEG-TS streams)
/// and for audio/subtitle track selection, seeking and automatic reconnects.
final class VLCPlayerViewController: UIViewController, VLCMediaPlayerDelegate, UIGestureRecognizerDelegate {
    private let item: MediaItem
    private let player = VLCMediaPlayer()

    private let videoView = UIView()
    private let controlsView = UIView()
    private let topBar = UIView()
    private let bottomBar = UIView()
    private let closeButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let tracksButton = UIButton(type: .system)
    private let playButton = UIButton(type: .system)
    private let rewindButton = UIButton(type: .system)
    private let forwardButton = UIButton(type: .system)
    private let slider = UISlider()
    private let elapsedLabel = UILabel()
    private let durationLabel = UILabel()
    private let liveLabel = UILabel()
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)

    private var hideControlsWorkItem: DispatchWorkItem?
    private var reconnectWorkItem: DispatchWorkItem?
    private var reconnectAttempt = 0
    private var usingFallback = false
    private var pendingResume: Double
    private var didApplyResume = false
    private var isScrubbing = false
    private var hasStarted = false
    private var isClosing = false
    private var lastProgressSave = Date.distantPast
    private var pauseObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var controlsVisible = true

    var onClose: (() -> Void)?

    private var isLive: Bool { item.kind == .live }

    init(item: MediaItem, startSeconds: Double = 0) {
        self.item = item
        self.pendingResume = startSeconds
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        hideControlsWorkItem?.cancel()
        reconnectWorkItem?.cancel()
        if let observer = pauseObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = routeChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        player.stop()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black
        setupVideo()
        setupPlayer()
        setupControls()
        setupConstraints()
        activateAudioSession()

        pauseObserver = NotificationCenter.default.addObserver(
            forName: .pausePlayback, object: nil, queue: .main) { [weak self] _ in
                self?.player.pause()
                self?.showControls()
            }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main) { [weak self] note in
                guard let self = self,
                      let info = note.userInfo,
                      let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                switch type {
                case .began:
                    if self.player.isPlaying {
                        self.player.pause()
                        self.playButton.setTitle("▶", for: .normal)
                        self.showControls()
                    }
                case .ended:
                    self.activateAudioSession()
                @unknown default:
                    break
                }
            }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main) { [weak self] note in
                guard let self = self,
                      let info = note.userInfo,
                      let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                      reason == .oldDeviceUnavailable,
                      self.player.isPlaying else { return }
                self.player.pause()
                self.playButton.setTitle("▶", for: .normal)
                self.showControls()
            }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStarted else { return }
        hasStarted = true
        // The drawable must be inside the window before playback starts.
        player.drawable = videoView
        startPlayback()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveProgress(force: true)
    }

    // MARK: - Setup

    private func setupPlayer() {
        player.delegate = self
    }

    private func setupVideo() {
        videoView.backgroundColor = UIColor.black
        videoView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(videoView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(toggleControls))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        videoView.isUserInteractionEnabled = true
        videoView.addGestureRecognizer(tap)
    }

    private func setupControls() {
        controlsView.translatesAutoresizingMaskIntoConstraints = false
        controlsView.backgroundColor = UIColor.clear
        view.addSubview(controlsView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(toggleControls))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        controlsView.addGestureRecognizer(tap)

        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.backgroundColor = UIColor(white: 0, alpha: 0.55)

        closeButton.setTitle("Kapat", for: .normal)
        closeButton.setTitleColor(.white, for: .normal)
        closeButton.titleLabel?.font = Theme.font(14, weight: .semibold)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.text = item.name
        titleLabel.textColor = .white
        titleLabel.font = Theme.font(14, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        tracksButton.setTitle("Ses / Altyazı", for: .normal)
        tracksButton.setTitleColor(.white, for: .normal)
        tracksButton.titleLabel?.font = Theme.font(12, weight: .semibold)
        tracksButton.addTarget(self, action: #selector(showTracks), for: .touchUpInside)
        tracksButton.translatesAutoresizingMaskIntoConstraints = false

        topBar.addSubview(closeButton)
        topBar.addSubview(titleLabel)
        topBar.addSubview(tracksButton)
        controlsView.addSubview(topBar)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.text = "Yükleniyor…"
        statusLabel.textColor = .white
        statusLabel.font = Theme.font(13, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        controlsView.addSubview(spinner)
        controlsView.addSubview(statusLabel)

        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.backgroundColor = UIColor(white: 0, alpha: 0.62)

        rewindButton.setTitle("−10", for: .normal)
        rewindButton.setTitleColor(.white, for: .normal)
        rewindButton.titleLabel?.font = Theme.font(13, weight: .bold)
        rewindButton.addTarget(self, action: #selector(rewindTapped), for: .touchUpInside)
        rewindButton.translatesAutoresizingMaskIntoConstraints = false

        playButton.setTitle("❚❚", for: .normal)
        playButton.setTitleColor(.white, for: .normal)
        playButton.titleLabel?.font = Theme.font(13, weight: .bold)
        playButton.addTarget(self, action: #selector(playTapped), for: .touchUpInside)
        playButton.translatesAutoresizingMaskIntoConstraints = false

        forwardButton.setTitle("+10", for: .normal)
        forwardButton.setTitleColor(.white, for: .normal)
        forwardButton.titleLabel?.font = Theme.font(13, weight: .bold)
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

        elapsedLabel.text = "0:00"
        elapsedLabel.textColor = .white
        elapsedLabel.font = Theme.font(10)
        elapsedLabel.textAlignment = .right
        elapsedLabel.translatesAutoresizingMaskIntoConstraints = false

        durationLabel.text = "0:00"
        durationLabel.textColor = .white
        durationLabel.font = Theme.font(10)
        durationLabel.textAlignment = .left
        durationLabel.translatesAutoresizingMaskIntoConstraints = false

        liveLabel.text = "CANLI"
        liveLabel.textColor = Theme.accent
        liveLabel.font = Theme.font(11, weight: .bold)
        liveLabel.textAlignment = .center
        liveLabel.translatesAutoresizingMaskIntoConstraints = false

        bottomBar.addSubview(rewindButton)
        bottomBar.addSubview(playButton)
        bottomBar.addSubview(forwardButton)
        bottomBar.addSubview(slider)
        bottomBar.addSubview(elapsedLabel)
        bottomBar.addSubview(durationLabel)
        bottomBar.addSubview(liveLabel)
        controlsView.addSubview(bottomBar)

        let show = !isLive
        slider.isHidden = !show
        elapsedLabel.isHidden = !show
        durationLabel.isHidden = !show
        rewindButton.isHidden = !show
        forwardButton.isHidden = !show
        liveLabel.isHidden = show
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            videoView.topAnchor.constraint(equalTo: view.topAnchor),
            videoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            videoView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            controlsView.topAnchor.constraint(equalTo: view.topAnchor),
            controlsView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controlsView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controlsView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: controlsView.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: controlsView.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 52),

            closeButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 16),
            closeButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            closeButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 54),
            closeButton.heightAnchor.constraint(equalToConstant: 40),

            tracksButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -16),
            tracksButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            tracksButton.heightAnchor.constraint(equalToConstant: 40),

            titleLabel.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: closeButton.trailingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: tracksButton.leadingAnchor, constant: -10),

            spinner.centerXAnchor.constraint(equalTo: controlsView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: controlsView.centerYAnchor),

            statusLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 12),
            statusLabel.centerXAnchor.constraint(equalTo: controlsView.centerXAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: controlsView.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: controlsView.trailingAnchor, constant: -24),

            bottomBar.leadingAnchor.constraint(equalTo: controlsView.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: controlsView.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            bottomBar.heightAnchor.constraint(equalToConstant: 92),

            slider.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 8),
            slider.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16),
            slider.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),

            elapsedLabel.topAnchor.constraint(equalTo: slider.bottomAnchor, constant: 2),
            elapsedLabel.leadingAnchor.constraint(equalTo: slider.leadingAnchor),
            elapsedLabel.widthAnchor.constraint(equalToConstant: 52),

            durationLabel.topAnchor.constraint(equalTo: slider.bottomAnchor, constant: 2),
            durationLabel.trailingAnchor.constraint(equalTo: slider.trailingAnchor),
            durationLabel.widthAnchor.constraint(equalToConstant: 52),

            playButton.centerXAnchor.constraint(equalTo: bottomBar.centerXAnchor),
            playButton.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor, constant: -6),
            playButton.widthAnchor.constraint(equalToConstant: 54),
            playButton.heightAnchor.constraint(equalToConstant: 34),

            rewindButton.trailingAnchor.constraint(equalTo: playButton.leadingAnchor, constant: -18),
            rewindButton.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
            rewindButton.widthAnchor.constraint(equalToConstant: 54),
            rewindButton.heightAnchor.constraint(equalToConstant: 34),

            forwardButton.leadingAnchor.constraint(equalTo: playButton.trailingAnchor, constant: 18),
            forwardButton.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),
            forwardButton.widthAnchor.constraint(equalToConstant: 54),
            forwardButton.heightAnchor.constraint(equalToConstant: 34),

            liveLabel.centerXAnchor.constraint(equalTo: bottomBar.centerXAnchor),
            liveLabel.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 12)
        ])
    }

    // MARK: - Playback

    private func currentURL() -> URL? {
        if usingFallback, let raw = item.fallbackURL, let url = URL(string: raw) {
            return url
        }
        return item.playURL
    }

    private func startPlayback() {
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil

        guard let url = currentURL() else {
            showFatal("Bu öğe için geçerli bir yayın adresi yok.")
            return
        }

        statusLabel.text = "Yükleniyor…"
        statusLabel.isHidden = false
        spinner.startAnimating()

        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(isLive ? 1500 : 3000)")
        media.addOption(":live-caching=1500")
        media.addOption(":clock-jitter=0")
        media.addOption(":clock-synchro=0")
        player.media = media
        player.play()
        activateAudioSession()
    }

    private func scheduleReconnect() {
        guard !isClosing, reconnectWorkItem == nil else { return }
        if !isLive && reconnectAttempt >= 3 {
            showFatal("Yayın açılamadı. Bağlantınızı kontrol edin.")
            return
        }
        reconnectAttempt += 1
        let delay = min(pow(2.0, Double(reconnectAttempt)), 12.0)
        statusLabel.text = "Bağlantı kesildi. \(Int(delay)) sn sonra yeniden denenecek…"
        statusLabel.isHidden = false
        spinner.startAnimating()

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isClosing else { return }
            self.reconnectWorkItem = nil
            if !self.isLive {
                let currentMs = Int(self.player.time.intValue)
                if currentMs > 0 {
                    self.pendingResume = Double(currentMs) / 1000.0
                }
                self.didApplyResume = false
            }
            self.startPlayback()
        }
        reconnectWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// libVLC sometimes reports `.stopped` instead of `.error` when a live
    /// connection drops. Wait a moment so a normal restart is not mistaken for
    /// a dead stream, then reconnect if playback really stopped.
    private func scheduleStoppedReconnectCheck() {
        guard reconnectWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.reconnectWorkItem = nil
            guard !self.isClosing, self.isLive, self.player.state == .stopped else { return }
            self.scheduleReconnect()
        }
        reconnectWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    private func applyPendingResumeIfNeeded() {
        guard !didApplyResume, !isLive else { return }
        guard pendingResume > 5 else {
            didApplyResume = true
            return
        }
        let durationMs = Int(player.media?.length.intValue ?? 0)
        guard durationMs > 0 else {
            // The duration is not parsed yet. updateTime() retries later.
            return
        }
        let ms = min(Int(pendingResume * 1000), max(durationMs - 1000, 0))
        if ms > 0 {
            player.time = VLCTime(number: NSNumber(value: ms))
        }
        didApplyResume = true
    }

    private func updateState() {
        switch player.state {
        case .playing:
            reconnectAttempt = 0
            spinner.stopAnimating()
            statusLabel.text = ""
            statusLabel.isHidden = true
            playButton.setTitle("❚❚", for: .normal)
            applyPendingResumeIfNeeded()
            scheduleHideControls()
        case .paused:
            spinner.stopAnimating()
            statusLabel.isHidden = true
            playButton.setTitle("▶", for: .normal)
            showControls()
        case .opening, .buffering:
            spinner.startAnimating()
            statusLabel.text = "Yükleniyor…"
            statusLabel.isHidden = false
            showControls()
        case .ended:
            spinner.stopAnimating()
            if isLive {
                scheduleReconnect()
            } else {
                statusLabel.text = "Oynatma tamamlandı"
                statusLabel.isHidden = false
                playButton.setTitle("▶", for: .normal)
                showControls()
            }
        case .error:
            spinner.stopAnimating()
            if !usingFallback, let fallback = item.fallbackURL, fallback != item.url,
               URL(string: fallback) != nil {
                usingFallback = true
                if !isLive {
                    let currentMs = Int(player.time.intValue)
                    if currentMs > 0 {
                        pendingResume = Double(currentMs) / 1000.0
                    }
                    didApplyResume = false
                }
                statusLabel.text = "Alternatif adres deneniyor…"
                startPlayback()
            } else if isLive {
                scheduleReconnect()
            } else {
                showFatal("Yayın açılamadı. Bağlantınızı kontrol edin.")
            }
        case .stopped:
            if !isClosing {
                spinner.stopAnimating()
                playButton.setTitle("▶", for: .normal)
                if isLive && hasStarted {
                    scheduleStoppedReconnectCheck()
                }
            }
        default:
            break
        }
    }

    private func updateTime() {
        guard !isLive else { return }
        applyPendingResumeIfNeeded()
        guard !isScrubbing else { return }
        let durationMs = Int(player.media?.length.intValue ?? 0)
        let currentMs = Int(player.time.intValue)
        if durationMs > 0 {
            let fraction = min(max(Float(currentMs) / Float(durationMs), 0), 1)
            slider.value = fraction
            durationLabel.text = VLCPlayerViewController.format(milliseconds: durationMs)
        }
        elapsedLabel.text = VLCPlayerViewController.format(milliseconds: max(currentMs, 0))

        if Date().timeIntervalSince(lastProgressSave) > 10, currentMs > 0, durationMs > 0 {
            lastProgressSave = Date()
            Store.shared.saveProgress(item: item,
                                      seconds: Double(currentMs) / 1000.0,
                                      duration: Double(durationMs) / 1000.0)
        }
    }

    private func saveProgress(force: Bool = false) {
        guard !isLive else { return }
        let currentMs = Int(player.time.intValue)
        let durationMs = Int(player.media?.length.intValue ?? 0)
        guard currentMs > 0 else { return }
        if force || Date().timeIntervalSince(lastProgressSave) > 5 {
            lastProgressSave = Date()
            Store.shared.saveProgress(item: item,
                                      seconds: Double(currentMs) / 1000.0,
                                      duration: Double(durationMs) / 1000.0)
        }
    }

    // MARK: - VLCMediaPlayerDelegate

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.updateState() }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.updateTime() }
    }

    // MARK: - Controls

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldReceive touch: UITouch) -> Bool {
        var view: UIView? = touch.view
        while let current = view {
            if current is UIControl { return false }
            view = current.superview
        }
        return true
    }

    @objc private func toggleControls() {
        if controlsVisible {
            hideControls()
        } else {
            showControls()
        }
    }

    private func showControls() {
        controlsVisible = true
        hideControlsWorkItem?.cancel()
        UIView.animate(withDuration: 0.2) {
            self.controlsView.alpha = 1
        }
        if player.isPlaying {
            scheduleHideControls()
        }
    }

    private func hideControls() {
        controlsVisible = false
        hideControlsWorkItem?.cancel()
        UIView.animate(withDuration: 0.25) {
            self.controlsView.alpha = 0
        }
    }

    private func scheduleHideControls() {
        hideControlsWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.player.isPlaying, !self.isScrubbing else { return }
            self.hideControls()
        }
        hideControlsWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: work)
    }

    @objc private func playTapped() {
        if player.isPlaying {
            player.pause()
            playButton.setTitle("▶", for: .normal)
            showControls()
        } else {
            if player.state == .ended {
                NotificationCenter.default.post(name: .iptvPlaybackStarted, object: nil)
                startPlayback()
            } else {
                NotificationCenter.default.post(name: .iptvPlaybackStarted, object: nil)
                player.play()
            }
            playButton.setTitle("❚❚", for: .normal)
        }
    }

    @objc private func rewindTapped() {
        player.jumpBackward(10)
        showControls()
    }

    @objc private func forwardTapped() {
        player.jumpForward(10)
        showControls()
    }

    @objc private func sliderTouchDown() {
        isScrubbing = true
        hideControlsWorkItem?.cancel()
        showControls()
    }

    @objc private func sliderChanged() {
        let durationMs = Int(player.media?.length.intValue ?? 0)
        if durationMs > 0 {
            elapsedLabel.text = VLCPlayerViewController.format(
                milliseconds: Int(Double(durationMs) * Double(slider.value)))
        }
    }

    @objc private func sliderTouchUp() {
        let durationMs = Int(player.media?.length.intValue ?? 0)
        if durationMs > 0 {
            let ms = Int(Double(durationMs) * Double(slider.value))
            player.time = VLCTime(number: NSNumber(value: ms))
        } else {
            player.position = slider.value
        }
        isScrubbing = false
        scheduleHideControls()
    }

    @objc private func showTracks() {
        let audioNames = player.audioTrackNames
        let audioIndexes = player.audioTrackIndexes
        let subtitleNames = player.videoSubTitlesNames
        let subtitleIndexes = player.videoSubTitlesIndexes

        let alert = UIAlertController(title: "Ses ve Altyazı",
                                      message: nil,
                                      preferredStyle: .actionSheet)
        alert.popoverPresentationController?.sourceView = tracksButton
        alert.popoverPresentationController?.sourceRect = tracksButton.bounds

        if audioIndexes.isEmpty && subtitleIndexes.isEmpty {
            alert.message = "Bu yayında seçilebilir ses veya altyazı parçası yok."
        }

        for (position, value) in audioIndexes.enumerated() {
            guard position < audioNames.count else { continue }
            let index = (value as? NSNumber)?.int32Value ?? 0
            let name = "\(audioNames[position])"
            let title = index == player.currentAudioTrackIndex ? "✓ \(name)" : name
            alert.addAction(UIAlertAction(title: "Ses: \(title)", style: .default) { [weak self] _ in
                self?.player.currentAudioTrackIndex = index
                self?.showControls()
            })
        }

        if !subtitleIndexes.isEmpty {
            let offTitle = player.currentVideoSubTitleIndex == -1 ? "✓ Kapalı" : "Kapalı"
            alert.addAction(UIAlertAction(title: "Altyazı: \(offTitle)", style: .default) { [weak self] _ in
                self?.player.currentVideoSubTitleIndex = -1
                self?.showControls()
            })
            for (position, value) in subtitleIndexes.enumerated() {
                guard position < subtitleNames.count else { continue }
                let index = (value as? NSNumber)?.int32Value ?? 0
                let name = "\(subtitleNames[position])"
                let title = index == player.currentVideoSubTitleIndex ? "✓ \(name)" : name
                alert.addAction(UIAlertAction(title: "Altyazı: \(title)", style: .default) { [weak self] _ in
                    self?.player.currentVideoSubTitleIndex = index
                    self?.showControls()
                })
            }
        }

        alert.addAction(UIAlertAction(title: "Kapat", style: .cancel, handler: nil))
        present(alert, animated: true, completion: nil)
    }

    @objc private func closeTapped() {
        guard !isClosing else { return }
        isClosing = true
        saveProgress(force: true)
        player.stop()
        let callback = onClose
        onClose = nil
        dismiss(animated: true) {
            callback?()
        }
    }

    private func showFatal(_ message: String) {
        spinner.stopAnimating()
        statusLabel.text = message
        statusLabel.isHidden = false
        showControls()
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    private static func format(milliseconds: Int) -> String {
        let total = max(milliseconds, 0) / 1000
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
