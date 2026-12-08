import UIKit
import AVFoundation
import AVKit

/// Plays a YouTube video with a selectable dubbed audio track using AVPlayer.
///
/// iOS 12 WebKit has no Media Source Extensions, so YouTube's embedded player
/// cannot switch between dubbed languages there. This player receives the
/// separate video and audio-only streams from `YouTubeStreamService`, plays the
/// video muted and the selected language through a second AVPlayer, and keeps
/// the two clocks together. It is only used as a fallback; on iOS versions
/// where the web player exposes audio tracks, the normal YouTube view stays in
/// charge.
final class YouTubeNativePlayerViewController: UIViewController {
    private let info: YouTubeStreamInfo
    private var selectedTrack: YouTubeAudioTrack
    private let startTime: TimeInterval

    private let videoPlayer = AVPlayer()
    private let audioPlayer = AVPlayer()

    private let videoView = UIView()
    private var playerLayer: AVPlayerLayer!
    private var pipController: AVPictureInPictureController?

    private let topBar = UIView()
    private let bottomBar = UIView()
    private let closeButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let audioButton = UIButton(type: .system)
    private let pipButton = UIButton(type: .system)
    private let playButton = UIButton(type: .system)
    private let timeLabel = UILabel()
    private let durationLabel = UILabel()
    private let slider = UISlider()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let statusLabel = UILabel()

    private var isPlaying = false
    private var isSeeking = false
    private var isReady = false
    private var didStart = false
    private var isInBackground = false
    private var timeObserver: Any?
    private var videoStatusObservation: NSKeyValueObservation?
    private var audioStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private var pauseObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var duration: TimeInterval = 0

    init(info: YouTubeStreamInfo,
         track: YouTubeAudioTrack,
         startTime: TimeInterval) {
        self.info = info
        self.selectedTrack = track
        self.startTime = max(0, startTime)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = timeObserver {
            videoPlayer.removeTimeObserver(observer)
        }
        videoStatusObservation?.invalidate()
        audioStatusObservation?.invalidate()
        timeControlObservation?.invalidate()
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = backgroundObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = foregroundObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = pauseObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = routeChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        videoPlayer.pause()
        audioPlayer.pause()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        UIApplication.shared.isIdleTimerDisabled = true

        setupVideoLayer()
        setupTopBar()
        setupBottomBar()
        setupStatusViews()
        observeNotifications()
        activateAudioSession()
        loadStreams()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        activateAudioSession()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed || navigationController?.isBeingDismissed == true {
            pause()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer.frame = videoView.bounds
    }

    // MARK: - Setup

    private func setupVideoLayer() {
        videoView.translatesAutoresizingMaskIntoConstraints = false
        videoView.backgroundColor = .black
        view.addSubview(videoView)
        videoView.pinEdges(to: view)

        let layer = AVPlayerLayer(player: videoPlayer)
        layer.videoGravity = .resizeAspect
        videoView.layer.addSublayer(layer)
        playerLayer = layer

        videoPlayer.isMuted = true
        videoPlayer.actionAtItemEnd = .pause
        videoPlayer.automaticallyWaitsToMinimizeStalling = true
        audioPlayer.actionAtItemEnd = .pause
        audioPlayer.automaticallyWaitsToMinimizeStalling = true
        audioPlayer.volume = 1
    }

    private func setupTopBar() {
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        view.addSubview(topBar)

        closeButton.setTitle("Kapat", for: .normal)
        closeButton.setTitleColor(.white, for: .normal)
        closeButton.titleLabel?.font = Theme.font(15, weight: .semibold)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        titleLabel.text = info.title
        titleLabel.textColor = .white
        titleLabel.font = Theme.font(14, weight: .semibold)
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        audioButton.setTitle("Ses", for: .normal)
        audioButton.setTitleColor(.white, for: .normal)
        audioButton.titleLabel?.font = Theme.font(15, weight: .semibold)
        audioButton.addTarget(self, action: #selector(audioTapped), for: .touchUpInside)

        pipButton.setTitle("PiP", for: .normal)
        pipButton.setTitleColor(.white, for: .normal)
        pipButton.titleLabel?.font = Theme.font(15, weight: .semibold)
        pipButton.addTarget(self, action: #selector(pipTapped), for: .touchUpInside)
        pipButton.isHidden = !AVPictureInPictureController.isPictureInPictureSupported()

        [closeButton, titleLabel, audioButton, pipButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            topBar.addSubview($0)
        }

        pipController = AVPictureInPictureController(playerLayer: playerLayer)
        pipController?.delegate = self
        if #available(iOS 14.2, *) {
            pipController?.canStartPictureInPictureAutomaticallyFromInline = true
        }

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 46),

            closeButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 14),
            closeButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            pipButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -14),
            pipButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            audioButton.trailingAnchor.constraint(equalTo: pipButton.leadingAnchor, constant: -16),
            audioButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: audioButton.leadingAnchor, constant: -12),
            titleLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor)
        ])
    }

    private func setupBottomBar() {
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        view.addSubview(bottomBar)

        playButton.setTitle("▶︎", for: .normal)
        playButton.setTitleColor(.white, for: .normal)
        playButton.titleLabel?.font = Theme.font(22, weight: .semibold)
        playButton.addTarget(self, action: #selector(playTapped), for: .touchUpInside)

        timeLabel.text = formatTime(startTime)
        timeLabel.textColor = .white
        timeLabel.font = Theme.font(12, weight: .medium)

        durationLabel.text = "--:--"
        durationLabel.textColor = Theme.textSecondary
        durationLabel.font = Theme.font(12, weight: .medium)
        durationLabel.textAlignment = .right

        slider.minimumValue = 0
        slider.maximumValue = 1
        slider.value = 0
        slider.minimumTrackTintColor = Theme.accent
        slider.maximumTrackTintColor = UIColor(white: 1.0, alpha: 0.28)
        slider.thumbTintColor = .white
        slider.addTarget(self, action: #selector(sliderTouchDown), for: .touchDown)
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderTouchUp), for: .touchUpInside)
        slider.addTarget(self, action: #selector(sliderTouchUp), for: .touchUpOutside)
        slider.addTarget(self, action: #selector(sliderTouchUp), for: .touchCancel)

        [slider, playButton, timeLabel, durationLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            bottomBar.addSubview($0)
        }

        NSLayoutConstraint.activate([
            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            bottomBar.heightAnchor.constraint(equalToConstant: 92),

            slider.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 8),
            slider.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16),
            slider.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),

            playButton.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 12),
            playButton.topAnchor.constraint(equalTo: slider.bottomAnchor, constant: 4),
            playButton.widthAnchor.constraint(equalToConstant: 44),
            playButton.heightAnchor.constraint(equalToConstant: 34),

            timeLabel.leadingAnchor.constraint(equalTo: playButton.trailingAnchor, constant: 4),
            timeLabel.centerYAnchor.constraint(equalTo: playButton.centerYAnchor),

            durationLabel.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),
            durationLabel.centerYAnchor.constraint(equalTo: playButton.centerYAnchor)
        ])
    }

    private func setupStatusViews() {
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = .white
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.text = "Video yükleniyor…"
        statusLabel.textColor = .white
        statusLabel.font = Theme.font(14, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        view.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -20),

            statusLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 14),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32)
        ])
        spinner.startAnimating()
    }

    private func observeNotifications() {
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main) { [weak self] _ in
                guard let self = self else { return }
                self.isInBackground = true
                // Keep the chosen audio alive in the background. Without PiP
                // the muted video clock is stopped so it cannot get ahead of
                // the audio; it is re-aligned when the app returns.
                if self.pipController?.isPictureInPictureActive != true {
                    self.videoPlayer.pause()
                }
            }

        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main) { [weak self] _ in
                guard let self = self else { return }
                self.isInBackground = false
                guard self.isPlaying else { return }
                self.activateAudioSession()
                self.audioPlayer.play()
                if self.pipController?.isPictureInPictureActive != true {
                    let time = self.audioPlayer.currentTime()
                    self.videoPlayer.seek(to: time,
                                          toleranceBefore: .zero,
                                          toleranceAfter: .zero) { _ in
                        self.videoPlayer.play()
                    }
                }
            }

        pauseObserver = NotificationCenter.default.addObserver(
            forName: .pausePlayback,
            object: nil,
            queue: .main) { [weak self] note in
                guard let self = self else { return }
                if let sender = note.object as? YouTubeNativePlayerViewController,
                   sender === self { return }
                self.pause()
            }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main) { [weak self] note in
                guard let info = note.userInfo,
                      let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                switch type {
                case .began:
                    self?.pause()
                case .ended:
                    self?.activateAudioSession()
                @unknown default:
                    break
                }
            }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main) { [weak self] note in
                guard let info = note.userInfo,
                      let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                      reason == .oldDeviceUnavailable else { return }
                self?.pause()
            }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main) { [weak self] note in
                guard let self = self,
                      let item = note.object as? AVPlayerItem,
                      item === self.videoPlayer.currentItem else { return }
                self.pause()
                self.slider.value = Float(self.duration)
                self.timeLabel.text = self.formatTime(self.duration)
            }
    }

    // MARK: - Loading

    private func loadStreams() {
        duration = info.duration
        slider.maximumValue = Float(max(1, duration))
        durationLabel.text = formatTime(duration)

        let videoItem = AVPlayerItem(url: info.videoURL)
        videoItem.preferredForwardBufferDuration = 10
        videoPlayer.replaceCurrentItem(with: videoItem)

        let audioItem = AVPlayerItem(url: selectedTrack.url)
        audioPlayer.replaceCurrentItem(with: audioItem)
        updateAudioButton()

        videoStatusObservation = videoItem.observe(\.status, options: [.new, .initial]) {
            [weak self] item, _ in
            DispatchQueue.main.async {
                self?.handle(item: item, kind: "Video")
            }
        }

        audioStatusObservation = audioItem.observe(\.status, options: [.new, .initial]) {
            [weak self] item, _ in
            DispatchQueue.main.async {
                self?.handle(item: item, kind: "Ses")
            }
        }

        timeObserver = videoPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main) { [weak self] time in
                self?.tick(time)
            }

        // PiP and the lock screen control the video player directly. Mirror
        // those play/pause changes onto the separate audio player so the two
        // streams never continue out of step.
        timeControlObservation = videoPlayer.observe(\.timeControlStatus, options: [.new]) {
            [weak self] player, _ in
            DispatchQueue.main.async {
                guard let self = self, self.didStart else { return }
                switch player.timeControlStatus {
                case .playing:
                    if !self.isPlaying {
                        self.isPlaying = true
                        self.audioPlayer.play()
                        self.updatePlayButton()
                    }
                case .paused:
                    guard self.isPlaying else { return }
                    if self.isInBackground && self.pipController?.isPictureInPictureActive != true {
                        return
                    }
                    self.isPlaying = false
                    self.audioPlayer.pause()
                    self.updatePlayButton()
                default:
                    break
                }
            }
        }
    }

    private func handle(item: AVPlayerItem, kind: String) {
        switch item.status {
        case .readyToPlay:
            spinner.stopAnimating()
            statusLabel.isHidden = true
            beginPlayback()
        case .failed:
            spinner.stopAnimating()
            statusLabel.isHidden = false
            statusLabel.text = "\(kind) yüklenemedi. \(item.error?.localizedDescription ?? "")"
        default:
            break
        }
    }

    private func beginPlayback() {
        guard !didStart,
              videoPlayer.currentItem?.status == .readyToPlay,
              audioPlayer.currentItem?.status == .readyToPlay else { return }
        didStart = true
        isReady = true

        if duration <= 0 {
            let value = CMTimeGetSeconds(videoPlayer.currentItem?.duration ?? .zero)
            if value.isFinite && value > 0 {
                duration = value
                slider.maximumValue = Float(duration)
                durationLabel.text = formatTime(duration)
            }
        }

        let time = CMTime(seconds: startTime, preferredTimescale: 600)
        videoPlayer.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            guard let self = self else { return }
            self.audioPlayer.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                self.play()
            }
        }
    }

    // MARK: - Playback

    private func play() {
        isPlaying = true
        videoPlayer.play()
        audioPlayer.play()
        updatePlayButton()
        activateAudioSession()
        NotificationCenter.default.post(name: .pausePlayback, object: self)
    }

    private func pause() {
        isPlaying = false
        videoPlayer.pause()
        audioPlayer.pause()
        updatePlayButton()
    }

    @objc private func playTapped() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    @objc private func closeTapped() {
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
        dismiss(animated: true, completion: nil)
    }

    private func updatePlayButton() {
        playButton.setTitle(isPlaying ? "❚❚" : "▶︎", for: .normal)
    }

    private func tick(_ time: CMTime) {
        guard isReady else { return }
        let videoSeconds = CMTimeGetSeconds(time)
        let audioSeconds = CMTimeGetSeconds(audioPlayer.currentTime())

        guard isPlaying else {
            if !isSeeking, videoSeconds.isFinite, videoSeconds >= 0 {
                slider.value = Float(videoSeconds)
                timeLabel.text = formatTime(videoSeconds)
            }
            return
        }

        if audioPlayer.timeControlStatus != .playing,
           audioPlayer.currentItem?.status == .readyToPlay {
            audioPlayer.play()
        }

        // In the background without PiP only the audio player is running, so
        // the audio clock drives the position (and the video is re-aligned
        // when the app returns; see the foreground observer).
        if isInBackground && pipController?.isPictureInPictureActive != true {
            if !isSeeking, audioSeconds.isFinite, audioSeconds >= 0 {
                slider.value = Float(audioSeconds)
                timeLabel.text = formatTime(audioSeconds)
            }
            return
        }

        guard videoSeconds.isFinite, videoSeconds >= 0 else { return }
        if !isSeeking {
            slider.value = Float(videoSeconds)
            timeLabel.text = formatTime(videoSeconds)
        }

        guard audioSeconds.isFinite, audioSeconds >= 0 else { return }
        let drift = audioSeconds - videoSeconds
        if abs(drift) > 0.45 {
            // The selected language is the stream the viewer actually listens
            // to. When it ran ahead while the muted video was buffering, catch
            // the video up instead of cutting the audio; only pull the audio
            // back if it fell behind.
            if drift > 0 {
                let target = audioPlayer.currentTime()
                videoPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
            } else {
                audioPlayer.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
    }

    @objc private func sliderTouchDown() {
        isSeeking = true
    }

    @objc private func sliderChanged() {
        timeLabel.text = formatTime(Double(slider.value))
    }

    @objc private func sliderTouchUp() {
        isSeeking = false
        let target = CMTime(seconds: Double(slider.value), preferredTimescale: 600)
        videoPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        audioPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            guard let self = self, self.isPlaying else { return }
            self.audioPlayer.play()
        }
    }

    // MARK: - Audio tracks

    @objc private func audioTapped() {
        let sheet = UIAlertController(title: "Ses",
                                      message: "Bu video yerel oynatıcıda oynatılıyor.",
                                      preferredStyle: .actionSheet)
        for track in info.audioTracks {
            let selected = track.id == selectedTrack.id
            sheet.addAction(UIAlertAction(title: (selected ? "✓ " : "") + track.name,
                                          style: .default) { [weak self] _ in
                self?.switchTrack(track)
            })
        }
        sheet.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = audioButton
            popover.sourceRect = audioButton.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    private func switchTrack(_ track: YouTubeAudioTrack) {
        guard track.id != selectedTrack.id else { return }
        selectedTrack = track

        let wasPlaying = isPlaying
        let time = videoPlayer.currentTime()
        audioPlayer.pause()
        let item = AVPlayerItem(url: track.url)
        audioPlayer.replaceCurrentItem(with: item)
        audioPlayer.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            guard let self = self else { return }
            if wasPlaying || self.isPlaying {
                self.audioPlayer.play()
            }
        }
        audioStatusObservation?.invalidate()
        audioStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async {
                self?.statusLabel.isHidden = false
                self?.statusLabel.text = "Ses parçası yüklenemedi. " +
                    (item.error?.localizedDescription ?? "")
            }
        }
        updateAudioButton()
    }

    private func updateAudioButton() {
        let name = selectedTrack.name
        audioButton.setTitle(name.count > 0 ? "Ses: \(name)" : "Ses", for: .normal)
    }

    // MARK: - PiP

    @objc private func pipTapped() {
        guard let controller = pipController else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else if controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
        }
    }

    // MARK: - Audio session

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    // MARK: - Formatting

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}

extension YouTubeNativePlayerViewController: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        if isPlaying {
            audioPlayer.play()
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        if isPlaying {
            videoPlayer.play()
            audioPlayer.play()
        }
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        let alert = UIAlertController(title: "PiP",
                                      message: error.localizedDescription,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Tamam", style: .default))
        present(alert, animated: true, completion: nil)
    }
}
