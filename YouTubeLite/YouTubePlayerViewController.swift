import UIKit
import WebKit
import AVFoundation
import Darwin
import ObjectiveC

/// Standalone, iPad-first YouTube player.
///
/// The normal path is YouTube's own mobile web player inside `WKWebView`.
/// When the web player can only expose one progressive audio stream (iOS 12,
/// or a YouTube build that hides the dubbed tracks), the native two-stream
/// fallback in `YouTubeNativePlayerViewController` is used so the user can
/// still pick a dubbed language. No VLC or other heavy player is linked.
final class YouTubePlayerViewController: UIViewController, WKScriptMessageHandler {

    private let homeURL = URL(string: "https://m.youtube.com/")!
    private let lastPageKey = "YouTubeLite.lastPage"

    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let toolbar = UIToolbar()
    private let errorView = UIView()
    private let errorLabel = makeLabel("YouTube sayfası yüklenemedi", size: 15, weight: .semibold)
    private let errorHint = makeLabel("Bağlantınızı kontrol edip yeniden deneyin.",
                                      size: 12, color: Theme.textSecondary)
    private let retryButton = UIButton(type: .system)

    /// iOS 12 WebKit reports a desktop UA by default; YouTube then serves
    /// codecs the old decoder cannot play. The Safari UA makes YouTube pick
    /// the H.264 progressive streams that the iPad Air can decode.
    private let safariUserAgent = "Mozilla/5.0 (iPad; CPU OS 12_5 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1.2 Mobile/15E148 Safari/604.1"

    private lazy var webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = true
        if #available(iOS 10.0, *) {
            configuration.mediaTypesRequiringUserActionForPlayback = []
        }
        configuration.preferences.javaScriptEnabled = true
        if #available(iOS 14.0, *) {
            configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        }
        self.enableMediaSource(in: configuration.preferences)
        configuration.websiteDataStore = .default()
        configuration.userContentController.add(messageProxy, name: playbackMessageHandler)
        configuration.userContentController.addUserScript(
            WKUserScript(source: playbackBridgeScript,
                         injectionTime: .atDocumentStart,
                         forMainFrameOnly: false))
        configuration.userContentController.addUserScript(
            WKUserScript(source: audioKeepAliveScript,
                         injectionTime: .atDocumentEnd,
                         forMainFrameOnly: false))
        configuration.userContentController.addUserScript(
            WKUserScript(source: networkResilienceScript,
                         injectionTime: .atDocumentEnd,
                         forMainFrameOnly: false))
        configuration.userContentController.addUserScript(
            WKUserScript(source: networkResilienceScript,
                         injectionTime: .atDocumentEnd,
                         forMainFrameOnly: false))

        let web = WKWebView(frame: .zero, configuration: configuration)
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 13 {
            web.customUserAgent = safariUserAgent
        }
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.translatesAutoresizingMaskIntoConstraints = false
        return web
    }()

    private var backButton: UIBarButtonItem!
    private var forwardButton: UIBarButtonItem!
    private var reloadButton: UIBarButtonItem!
    private var audioItem: UIBarButtonItem!

    private var progressObservation: NSKeyValueObservation?
    private var backObservation: NSKeyValueObservation?
    private var forwardObservation: NSKeyValueObservation?

    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?
    private var memoryWarningObserver: NSObjectProtocol?

    private var hasLoaded = false
    private var isAudioInterrupted = false
    private var isFetchingNativeTracks = false
    private var isBuffering = false
    private var networkMonitorTimer: Timer?
    private var lastPlayTime: TimeInterval = 0
    private var stuckCounter = 0

    private lazy var messageProxy = WeakScriptMessageHandler(self)
    private let playbackMessageHandler = "ytLitePlayback"

    // MARK: - JavaScript bridge

    /// Keeps the native side aware of the web player state and gives it a way
    /// to pause/resume the active media without touching the YouTube UI.
    private let playbackBridgeScript = """
    (function(){
      if (window.__ytLitePlaybackBridge) { return; }
      window.__ytLitePlaybackBridge = true;
      window.__ytLiteUserPaused = false;
      window.__ytLiteUserMuted = false;

      function isMainMedia(el){
        try {
          if (!el || (el.tagName !== 'VIDEO' && el.tagName !== 'AUDIO')) { return false; }
          return el.offsetWidth > 200;
        } catch (e) { return false; }
      }

      document.addEventListener('play', function(e){
        if (!isMainMedia(e.target)) { return; }
        window.__ytLiteUserPaused = false;
        if (!window.__ytLiteUserMuted) {
          try {
            if (e.target.muted) { e.target.muted = false; }
            if (e.target.volume < 0.05) { e.target.volume = 1; }
          } catch (err) {}
        }
        try { window.webkit.messageHandlers.ytLitePlayback.postMessage('play'); } catch (e) {}
      }, true);

      document.addEventListener('pause', function(e){
        if (!isMainMedia(e.target)) { return; }
        if (!document.hidden) { window.__ytLiteUserPaused = true; }
      }, true);

      document.addEventListener('volumechange', function(e){
        if (!isMainMedia(e.target)) { return; }
        window.__ytLiteUserMuted = !!e.target.muted;
      }, true);

      window.__ytLitePauseAll = function(){
        window.__ytLiteUserPaused = true;
        var list = document.querySelectorAll('video,audio');
        for (var i = 0; i < list.length; i++) {
          try { list[i].pause(); } catch (e) {}
        }
      };

      window.__ytLiteResumePlayback = function(){
        if (window.__ytLiteUserPaused) { return; }
        var best = null;
        var list = document.querySelectorAll('video');
        for (var i = 0; i < list.length; i++) {
          var v = list[i];
          if (!best || v.offsetWidth > best.offsetWidth) { best = v; }
        }
        if (!best || !best.paused) { return; }
        var result = best.play();
        if (result && result.catch) { result.catch(function(){}); }
      };

      document.addEventListener('visibilitychange', function(){
        if (!document.hidden) { return; }
        setTimeout(window.__ytLiteResumePlayback, 250);
      });
    })();
    """

    private let audioKeepAliveScript = """
    (function(){
      function forceAudio(){
        var media = document.querySelectorAll('video,audio');
        for (var i = 0; i < media.length; i++) {
          try {
            var m = media[i];
            if (!m.paused && m.offsetWidth > 200 &&
                !window.__ytLiteUserPaused && !window.__ytLiteUserMuted) {
              if (m.muted) { m.muted = false; }
              if (m.volume < 0.05) { m.volume = 1; }
            }
          } catch (e) {}
        }
      }
      forceAudio();
      if (!window.__ytLiteAudioTimer) {
        window.__ytLiteAudioTimer = setInterval(forceAudio, 1500);
      }
    })();
    """

    private let networkResilienceScript = """
    (function(){
      if (window.__ytLiteNetworkMonitor) { return; }
      window.__ytLiteNetworkMonitor = true;
      window.__ytLiteStallCount = 0;
      window.__ytLiteLastTime = 0;

      setInterval(function(){
        try {
          var v = document.querySelector('video');
          if (!v || v.paused || document.hidden) { return; }

          var currentTime = v.currentTime;
          var networkState = v.networkState;
          var readyState = v.readyState;

          if (networkState === 2 && readyState < 3) {
            window.__ytLiteStallCount++;
          } else if (currentTime === window.__ytLiteLastTime && !v.paused && readyState < 3) {
            window.__ytLiteStallCount++;
          } else {
            window.__ytLiteStallCount = Math.max(0, window.__ytLiteStallCount - 1);
          }

          window.__ytLiteLastTime = currentTime;

          if (window.__ytLiteStallCount > 10) {
            try {
              var time = v.currentTime;
              v.currentTime = time > 2 ? time - 1 : time;
              window.__ytLiteStallCount = 0;
            } catch (e) {}
          }
        } catch (e) {}
      }, 800);
    })();
    """
    
    /// Network resilience: detect stalls and auto-recover
    private let networkResilienceScript = """
    (function(){
      if (window.__ytLiteNetworkMonitor) { return; }
      window.__ytLiteNetworkMonitor = true;
      window.__ytLiteStallCount = 0;
      window.__ytLiteLastTime = 0;
      
      setInterval(function(){
        try {
          var v = document.querySelector('video');
          if (!v || v.paused || document.hidden) { return; }
          
          var currentTime = v.currentTime;
          var networkState = v.networkState;
          var readyState = v.readyState;
          
          // networkState: 0=NETWORK_EMPTY, 1=NETWORK_IDLE, 2=NETWORK_LOADING, 3=NETWORK_NO_SOURCE
          // readyState: 0=HAVE_NOTHING, 1=HAVE_METADATA, 2=HAVE_CURRENT_DATA, 3=HAVE_FUTURE_DATA, 4=HAVE_ENOUGH_DATA
          
          if (networkState === 2 && readyState < 3) {
            // Loading but not enough data - buffering
            window.__ytLiteStallCount++;
          } else if (currentTime === window.__ytLiteLastTime && !v.paused && readyState < 3) {
            // Time not progressing and not enough data - stalled
            window.__ytLiteStallCount++;
          } else {
            window.__ytLiteStallCount = Math.max(0, window.__ytLiteStallCount - 1);
          }
          
          window.__ytLiteLastTime = currentTime;
          
          // Auto-recover from stalls
          if (window.__ytLiteStallCount > 8) {
            try {
              var time = v.currentTime;
              v.currentTime = time > 2 ? time - 1 : time;
              window.__ytLiteStallCount = 0;
            } catch (e) {}
          }
        } catch (e) {}
      }, 1000);
    })();
    """

    private let playerLookupScript = """
      function findPlayer(){
        var direct = [document.getElementById('movie_player'),
                      document.querySelector('.html5-video-player')];
        for (var i = 0; i < direct.length; i++) {
          var c = direct[i];
          if (c && typeof c.getAvailableAudioTracks === 'function') { return c; }
        }
        var hosts = [document.querySelector('ytd-player'),
                     document.querySelector('ytm-player')];
        for (var j = 0; j < hosts.length; j++) {
          var h = hosts[j];
          if (!h) { continue; }
          var p = null;
          try {
            p = (typeof h.getPlayer === 'function') ? h.getPlayer() : (h.player_ || null);
          } catch (e) {}
          if (p && typeof p.getAvailableAudioTracks === 'function') { return p; }
        }
        return null;
      }
      function audioTrackName(t){
        var name = '';
        try { name = t.displayName || t.name || ''; } catch (e) {}
        if (!name) {
          try {
            var info = t.getLanguageInfo();
            if (info && info.name) { name = info.name; }
          } catch (e) {}
        }
        if (!name) { try { name = t.languageCode || t.language || ''; } catch (e) {} }
        return name;
      }
    """

    private lazy var audioTracksScript = """
    (function(){
      \(playerLookupScript)
      try {
        var p = findPlayer();
        var v = document.querySelector('video');
        var muted = v ? !!v.muted : false;
        var playing = v ? !v.paused : false;
        var mse = false, mseVideo = false, mseAudio = false;
        try {
          mse = (typeof MediaSource !== 'undefined');
          if (mse && MediaSource.isTypeSupported) {
            mseAudio = MediaSource.isTypeSupported('audio/mp4; codecs="mp4a.40.2"');
            mseVideo = MediaSource.isTypeSupported('video/mp4; codecs="avc1.42E01E"');
          }
        } catch (e) {}
        if (p) {
          var tracks = p.getAvailableAudioTracks() || [];
          if (tracks.length) {
            var current = null;
            try { current = p.getAudioTrack(); } catch (e) {}
            var out = [];
            for (var i = 0; i < tracks.length; i++) {
              var selected = false;
              try {
                selected = !!(current && (current === tracks[i] ||
                           (current.id != null && current.id === tracks[i].id)));
              } catch (e) {}
              out.push({index: i, name: audioTrackName(tracks[i]) || ('Ses ' + (i + 1)),
                        selected: selected});
            }
            return JSON.stringify({mode: 'player', tracks: out, muted: muted, playing: playing,
                                   mse: mse, mseVideo: mseVideo, mseAudio: mseAudio});
          }
        }
        if (v && v.audioTracks && v.audioTracks.length) {
          var native = [];
          for (var j = 0; j < v.audioTracks.length; j++) {
            var t = v.audioTracks[j];
            native.push({index: j, name: t.label || t.language || ('Ses ' + (j + 1)),
                         selected: !!t.enabled});
          }
          return JSON.stringify({mode: 'native', tracks: native, muted: muted, playing: playing,
                                 mse: mse, mseVideo: mseVideo, mseAudio: mseAudio});
        }
        return JSON.stringify({mode: 'none', tracks: [], muted: muted, playing: playing,
                               mse: mse, mseVideo: mseVideo, mseAudio: mseAudio});
      } catch (e) {
        return JSON.stringify({mode: 'error', tracks: [], reason: String(e), mse: false,
                               mseVideo: false, mseAudio: false});
      }
    })();
    """

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        title = "YouTube Lite"
        navigationItem.largeTitleDisplayMode = .never

        let safariItem = UIBarButtonItem(title: "Safari",
                                         style: .plain,
                                         target: self,
                                         action: #selector(openInSafari))
        audioItem = UIBarButtonItem(title: "Ses",
                                    style: .plain,
                                    target: self,
                                    action: #selector(audioTracksTapped))
        navigationItem.rightBarButtonItems = [safariItem, audioItem]

        progressView.progressTintColor = Theme.accent
        progressView.trackTintColor = Theme.panel
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.isHidden = true

        view.addSubview(webView)
        view.addSubview(progressView)
        setupToolbar()
        setupErrorView()

        NSLayoutConstraint.activate([
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2),

            webView.topAnchor.constraint(equalTo: progressView.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: toolbar.topAnchor),

            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 44)
        ])

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let progress = Float(web.estimatedProgress)
                self.progressView.setProgress(progress, animated: true)
                self.progressView.isHidden = progress >= 1.0 || progress <= 0.01
            }
        }
        backObservation = webView.observe(\.canGoBack, options: [.new]) { [weak self] web, _ in
            DispatchQueue.main.async { self?.backButton.isEnabled = web.canGoBack }
        }
        forwardObservation = webView.observe(\.canGoForward, options: [.new]) { [weak self] web, _ in
            DispatchQueue.main.async { self?.forwardButton.isEnabled = web.canGoForward }
        }

        updateNavigationButtons()
        observeAudioSession()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        activateAudioSession()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        activateAudioSession()
        resumeBackgroundPlayback()

        guard !hasLoaded else { return }
        hasLoaded = true

        // Never restore a URL outside YouTube, even if the defaults were
        // changed by another version of the app.
        if let saved = UserDefaults.standard.string(forKey: lastPageKey),
           let url = URL(string: saved),
           let host = url.host?.lowercased(),
           host == "youtube.com" || host.hasSuffix(".youtube.com") {
            errorView.isHidden = true
            webView.load(URLRequest(url: url))
        } else {
            loadHome()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Presenting the native player is not a real background transition.
        guard presentedViewController == nil else { return }
        resumeBackgroundPlayback()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    deinit {
        progressObservation?.invalidate()
        backObservation?.invalidate()
        forwardObservation?.invalidate()

        [interruptionObserver, routeChangeObserver, activationObserver, backgroundObserver]
            .compactMap { $0 }
            .forEach { NotificationCenter.default.removeObserver($0) }

        if isViewLoaded {
            webView.configuration.userContentController
                .removeScriptMessageHandler(forName: playbackMessageHandler)
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.stopLoading()
        }
    }

    // MARK: - Audio session

    /// WKWebView media uses the app's audio session. `.playback` keeps sound
    /// on with the iPad silent switch and allows background audio.
    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    private func observeAudioSession() {
        guard interruptionObserver == nil else { return }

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
                    // Phone calls, FaceTime, Siri and intercom must silence
                    // YouTube immediately and keep it paused during the call.
                    self.isAudioInterrupted = true
                    self.pausePlayback()
                case .ended:
                    self.isAudioInterrupted = false
                    self.activateAudioSession()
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
                self?.pausePlayback()
            }

        activationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main) { [weak self] _ in
                self?.activateAudioSession()
            }

        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main) { [weak self] _ in
                guard let self = self, !self.isAudioInterrupted else { return }
                self.resumeBackgroundPlayback()
            }
    }

    // MARK: - Media Source Extensions

    /// YouTube only exposes dubbed audio tracks through adaptive streaming.
    /// WebKit keeps MSE off for WKWebView on older iOS releases, so enabling
    /// the private preference before the web view is created makes the web
    /// player use the same adaptive streams as Safari. This is only needed
    /// before iOS 15. Remove `YOUTUBELITE_ENABLE_MSE` from the target's
    /// compilation conditions for an App Store build.
    private func enableMediaSource(in preferences: WKPreferences) {
#if YOUTUBELITE_ENABLE_MSE
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 15 else { return }

        typealias CSetter = @convention(c) (UnsafeRawPointer, Bool) -> Void
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)
        if let symbol = dlsym(defaultHandle, "WKPreferencesSetMediaSourceEnabled") {
            let setter = unsafeBitCast(symbol, to: CSetter.self)
            setter(Unmanaged.passUnretained(preferences).toOpaque(), true)
            return
        }

        // KVC would raise on the underscore-prefixed accessor, so call the
        // Objective-C setter directly when the C symbol is unavailable.
        let selector = NSSelectorFromString("_setMediaSourceEnabled:")
        guard let method = class_getInstanceMethod(WKPreferences.self, selector) else { return }
        typealias ObjCSetter = @convention(c) (UnsafeRawPointer, Selector, Bool) -> Void
        let implementation = unsafeBitCast(method_getImplementation(method), to: ObjCSetter.self)
        implementation(Unmanaged.passUnretained(preferences).toOpaque(), selector, true)
#else
        _ = preferences
#endif
    }

    // MARK: - Layout

    private func setupToolbar() {
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.isTranslucent = false
        toolbar.barTintColor = Theme.panel
        toolbar.tintColor = Theme.text

        backButton = UIBarButtonItem(title: "‹", style: .plain, target: self, action: #selector(goBack))
        backButton.accessibilityLabel = "Geri"
        forwardButton = UIBarButtonItem(title: "›", style: .plain, target: self, action: #selector(goForward))
        forwardButton.accessibilityLabel = "İleri"
        reloadButton = UIBarButtonItem(barButtonSystemItem: .refresh,
                                       target: self,
                                       action: #selector(reload))
        reloadButton.accessibilityLabel = "Yenile"

        let homeButton = UIBarButtonItem(title: "Ana Sayfa",
                                         style: .plain,
                                         target: self,
                                         action: #selector(loadHome))
        let shareButton = UIBarButtonItem(barButtonSystemItem: .action,
                                          target: self,
                                          action: #selector(share))
        shareButton.accessibilityLabel = "Paylaş"

        let flexible = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let fixed = UIBarButtonItem(barButtonSystemItem: .fixedSpace, target: nil, action: nil)
        fixed.width = 12

        toolbar.items = [backButton, fixed, forwardButton, flexible, homeButton, flexible,
                         reloadButton, fixed, shareButton]
        view.addSubview(toolbar)
    }

    private func setupErrorView() {
        errorView.translatesAutoresizingMaskIntoConstraints = false
        errorView.backgroundColor = .black
        errorView.isHidden = true
        view.addSubview(errorView)

        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorHint.textAlignment = .center
        errorHint.numberOfLines = 0

        retryButton.setTitle("Yeniden dene", for: .normal)
        retryButton.setTitleColor(.black, for: .normal)
        retryButton.titleLabel?.font = Theme.font(15, weight: .semibold)
        retryButton.backgroundColor = Theme.accent
        retryButton.layer.cornerRadius = 10
        retryButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 18, bottom: 10, right: 18)
        retryButton.addTarget(self, action: #selector(loadHome), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [errorLabel, errorHint, retryButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        errorView.addSubview(stack)

        NSLayoutConstraint.activate([
            errorView.topAnchor.constraint(equalTo: progressView.bottomAnchor),
            errorView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorView.bottomAnchor.constraint(equalTo: toolbar.topAnchor),

            stack.centerXAnchor.constraint(equalTo: errorView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: errorView.centerYAnchor, constant: -20),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: errorView.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: errorView.trailingAnchor, constant: -24)
        ])
    }

    // MARK: - Actions

    @objc private func loadHome() {
        errorView.isHidden = true
        webView.load(URLRequest(url: homeURL))
    }

    @objc private func goBack() {
        guard webView.canGoBack else { return }
        webView.goBack()
    }

    @objc private func goForward() {
        guard webView.canGoForward else { return }
        webView.goForward()
    }

    @objc private func reload() {
        errorView.isHidden = true
        if webView.isLoading {
            webView.stopLoading()
        } else if webView.url == nil {
            loadHome()
        } else {
            webView.reload()
        }
    }

    @objc private func openInSafari() {
        open(url: webView.url ?? homeURL)
    }

    @objc private func share() {
        guard let url = webView.url else { return }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.barButtonItem = navigationItem.rightBarButtonItem
        }
        present(activity, animated: true)
    }

    private func open(url: URL) {
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    private func updateNavigationButtons() {
        backButton.isEnabled = webView.canGoBack
        forwardButton.isEnabled = webView.canGoForward
        reloadButton = UIBarButtonItem(barButtonSystemItem: webView.isLoading ? .stop : .refresh,
                                       target: self,
                                       action: #selector(reload))
        reloadButton.accessibilityLabel = webView.isLoading ? "Durdur" : "Yenile"
        guard var items = toolbar.items, items.count >= 7 else { return }
        items[6] = reloadButton
        toolbar.items = items
    }

    // MARK: - Playback control

    /// Called when the app loses audio focus (call, intercom) or when the
    /// native fallback is about to open.
    func pausePlayback() {
        guard isViewLoaded, webView.url != nil else { return }
        webView.evaluateJavaScript(
            "window.__ytLitePauseAll && window.__ytLitePauseAll();",
            completionHandler: nil)
        if #available(iOS 15.0, *) {
            webView.pauseAllMediaPlayback(completionHandler: nil)
        }
    }

    /// Resumes only playback that WebKit paused by itself. An intentional
    /// user pause is preserved through the bridge flag.
    private func resumeBackgroundPlayback() {
        guard isViewLoaded, webView.url != nil, !isAudioInterrupted else { return }
        activateAudioSession()
        webView.evaluateJavaScript(
            "window.__ytLiteResumePlayback && window.__ytLiteResumePlayback();",
            completionHandler: nil)
    }

    // MARK: - Audio tracks

    @objc private func audioTracksTapped() {
        guard isViewLoaded, webView.url != nil else {
            showAudioMessage("Önce bir YouTube videosu açın.")
            return
        }
        webView.evaluateJavaScript(audioTracksScript) { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard let raw = result as? String,
                      let data = raw.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data),
                      let payload = object as? [String: Any] else {
                    self.showAudioMessage("Ses parçaları okunamadı.")
                    return
                }
                let tracks = payload["tracks"] as? [[String: Any]] ?? []
                if tracks.count <= 1, let videoID = self.currentVideoID() {
                    self.fetchNativeAudioOptions(payload: payload, videoID: videoID)
                } else {
                    self.presentAudioOptions(payload)
                }
            }
        }
    }

    private func fetchNativeAudioOptions(payload: [String: Any], videoID: String) {
        guard !isFetchingNativeTracks else { return }
        isFetchingNativeTracks = true
        audioItem.isEnabled = false

        let loading = UIAlertController(title: "Ses",
                                        message: "YouTube ses parçaları alınıyor…",
                                        preferredStyle: .alert)
        present(loading, animated: true)

        currentPlaybackTime { [weak self] time in
            guard let self = self else { return }
            YouTubeStreamService.shared.load(videoID: videoID) { result in
                DispatchQueue.main.async {
                    self.isFetchingNativeTracks = false
                    self.audioItem.isEnabled = true
                    let finish = {
                        switch result {
                        case .success(let info):
                            self.presentNativeAudioOptions(info: info,
                                                           startTime: time,
                                                           payload: payload)
                        case .failure(let error):
                            let text = (error as? LocalizedError)?.errorDescription
                                ?? error.localizedDescription
                            self.presentAudioOptions(payload, extraMessage: text)
                        }
                    }
                    if loading.presentingViewController != nil {
                        loading.dismiss(animated: true, completion: finish)
                    } else {
                        finish()
                    }
                }
            }
        }
    }

    private func presentNativeAudioOptions(info: YouTubeStreamInfo,
                                           startTime: TimeInterval,
                                           payload: [String: Any]) {
        guard info.audioTracks.count > 1 else {
            presentAudioOptions(payload, extraMessage: "Bu videoda tek ses parçası var.")
            return
        }

        let sheet = UIAlertController(
            title: "Ses",
            message: "Bu videoda birden fazla ses parçası var. Seçtiğiniz dil yerel oynatıcıda açılır.",
            preferredStyle: .actionSheet)
        for track in info.audioTracks {
            let title = (track.isDefault ? "✓ " : "") + track.name
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.openNativePlayer(info: info, track: track, startTime: startTime)
            })
        }
        sheet.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.barButtonItem = audioItem
        }
        present(sheet, animated: true)
    }

    private func openNativePlayer(info: YouTubeStreamInfo,
                                  track: YouTubeAudioTrack,
                                  startTime: TimeInterval) {
        pausePlayback()
        let player = YouTubeNativePlayerViewController(info: info,
                                                       track: track,
                                                       startTime: startTime)
        // Let the action sheet finish dismissing before presenting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.presentedViewController == nil else { return }
            self.present(player, animated: true)
        }
    }

    private func currentVideoID() -> String? {
        guard let url = webView.url else { return nil }
        if let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "v" })?.value,
           value.count >= 6 {
            return value
        }
        let host = url.host?.lowercased() ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        if host == "youtu.be" || host.hasSuffix(".youtu.be") {
            return parts.first
        }
        if let index = parts.firstIndex(where: {
            $0 == "shorts" || $0 == "embed" || $0 == "live" || $0 == "v"
        }), parts.indices.contains(index + 1) {
            return parts[index + 1]
        }
        return nil
    }

    private func currentPlaybackTime(completion: @escaping (TimeInterval) -> Void) {
        let script = """
        (function(){
          var v = document.querySelector('video');
          if (!v) { return 0; }
          var t = v.currentTime;
          return (isFinite(t) && t > 0) ? t : 0;
        })();
        """
        webView.evaluateJavaScript(script) { result, _ in
            let value = (result as? NSNumber)?.doubleValue ?? 0
            completion(max(0, value))
        }
    }

    private func presentAudioOptions(_ payload: [String: Any], extraMessage: String? = nil) {
        let mode = payload["mode"] as? String ?? "none"
        let muted = payload["muted"] as? Bool ?? false
        let tracks = payload["tracks"] as? [[String: Any]] ?? []
        let mse = payload["mse"] as? Bool ?? false
        let mseAudio = payload["mseAudio"] as? Bool ?? false
        let mseVideo = payload["mseVideo"] as? Bool ?? false

        let message: String?
        if !tracks.isEmpty {
            message = nil
        } else if let extraMessage = extraMessage {
            message = extraMessage
        } else if !mse {
            message = "Bu cihazda YouTube çoklu ses motoru (MSE) kapalı. " +
                "YouTube tek ses akışı kullanıyor."
        } else if !mseAudio || !mseVideo {
            message = "Bu cihaz MSE açık olsa da YouTube'un ses/video " +
                "akışlarını çözemiyor."
        } else {
            message = "Bu videoda tek ses parçası var."
        }

        let sheet = UIAlertController(title: "Ses",
                                      message: message,
                                      preferredStyle: .actionSheet)
        for track in tracks {
            guard let index = track["index"] as? Int else { continue }
            let name = track["name"] as? String ?? "Ses \(index + 1)"
            let selected = track["selected"] as? Bool ?? false
            sheet.addAction(UIAlertAction(title: (selected ? "✓ " : "") + name,
                                          style: .default) { [weak self] _ in
                self?.selectAudioTrack(mode: mode, index: index, name: name)
            })
        }
        sheet.addAction(UIAlertAction(title: muted ? "Sesi aç" : "Sesi kapat",
                                      style: .default) { [weak self] _ in
            self?.setMuted(!muted)
        })
        sheet.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
        if let popover = sheet.popoverPresentationController {
            popover.barButtonItem = audioItem
        }
        present(sheet, animated: true)
    }

    private func selectAudioTrack(mode: String, index: Int, name: String) {
        let script = """
        (function(){
          \(playerLookupScript)
          try {
            if ('\(mode)' === 'native') {
              var v = document.querySelector('video');
              if (!v || !v.audioTracks || \(index) >= v.audioTracks.length) { return 'no'; }
              for (var j = 0; j < v.audioTracks.length; j++) {
                v.audioTracks[j].enabled = (j === \(index));
              }
              return 'ok';
            }
            var p = findPlayer();
            if (!p || typeof p.setAudioTrack !== 'function') { return 'no'; }
            var tracks = p.getAvailableAudioTracks() || [];
            if (\(index) < 0 || \(index) >= tracks.length) { return 'no'; }
            var v = document.querySelector('video');
            var time = 0;
            try {
              time = (typeof p.getCurrentTime === 'function')
                ? p.getCurrentTime() : (v ? v.currentTime : 0);
            } catch (err) {
              time = v ? v.currentTime : 0;
            }
            if (!isFinite(time) || time < 0) { time = 0; }
            p.setAudioTrack(tracks[\(index)], time);
            return 'ok';
          } catch (e) { return 'no'; }
        })();
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let value = result as? String, value == "ok" {
                    self.showAudioMessage("Ses parçası seçildi: \(name)")
                } else {
                    self.showAudioMessage("Ses parçası değiştirilemedi.")
                }
            }
        }
    }

    private func setMuted(_ muted: Bool) {
        let script = """
        (function(){
          var v = document.querySelector('video');
          if (!v) { return 'no'; }
          window.__ytLiteUserMuted = \(muted ? "true" : "false");
          v.muted = \(muted ? "true" : "false");
          if (\(muted ? "false" : "true")) { v.volume = 1; }
          return 'ok';
        })();
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let value = result as? String, value == "ok" {
                    self.showAudioMessage(muted ? "Ses kapatıldı." : "Ses açıldı.")
                } else {
                    self.showAudioMessage("Ses durumu değiştirilemedi.")
                }
            }
        }
    }

    private func showAudioMessage(_ message: String) {
        // Wait until the action sheet has finished dismissing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.presentedViewController == nil else { return }
            let alert = UIAlertController(title: "Ses", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Tamam", style: .default))
            self.present(alert, animated: true)
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == playbackMessageHandler,
              let event = message.body as? String, event == "play" else { return }
        activateAudioSession()
    }

    private func handle(_ error: Error) {
        let code = (error as NSError).code
        if code == NSURLErrorCancelled {
            return
        }
        progressView.isHidden = true
        errorLabel.text = "YouTube sayfası yüklenemedi"
        errorHint.text = error.localizedDescription
        errorView.isHidden = false
        updateNavigationButtons()
    }
}

// MARK: - WKNavigationDelegate

extension YouTubePlayerViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorView.isHidden = true
        progressView.isHidden = false
        progressView.setProgress(0, animated: false)
        updateNavigationButtons()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        progressView.isHidden = true
        updateNavigationButtons()
        if let url = webView.url, let host = url.host?.lowercased(),
           host == "youtube.com" || host.hasSuffix(".youtube.com") {
            UserDefaults.standard.set(url.absoluteString, forKey: lastPageKey)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        handle(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "http" || scheme == "https" {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
            return
        }

        decisionHandler(.cancel)
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }
}

// MARK: - WKUIDelegate

extension YouTubePlayerViewController: WKUIDelegate {
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil,
           let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

/// WKUserContentController retains message handlers. Forwarding through a
/// weak wrapper avoids a retain cycle between the controller and the web view.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: WKScriptMessageHandler?

    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
