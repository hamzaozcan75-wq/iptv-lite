import UIKit
import WebKit
import AVFoundation
import Darwin
import ObjectiveC

final class YouTubeViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private let homeURL = URL(string: "https://m.youtube.com/")!
    private let lastPageKey = "IPTVLite.youtube.lastPage"
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let toolbar = UIToolbar()
    private let errorView = UIView()
    private let errorLabel = makeLabel("YouTube sayfası yüklenemedi", size: 15, weight: .semibold)
    private let errorHint = makeLabel("Bağlantınızı kontrol edip yeniden deneyin.",
                                      size: 12, color: Theme.textSecondary)
    private let retryButton = UIButton(type: .system)

#if !MODERN
    // Safari's user agent makes YouTube serve H.264 streams that iOS 12 can
    // decode. Some videos otherwise arrive in codecs the old WebKit cannot play.
    private let safariUserAgent = "Mozilla/5.0 (iPad; CPU OS 12_5 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1.2 Mobile/15E148 Safari/604.1"
#endif

    private lazy var webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = true
        if #available(iOS 10.0, *) {
            configuration.mediaTypesRequiringUserActionForPlayback = []
        }
        configuration.preferences.javaScriptEnabled = true
        self.enableMediaSource(in: configuration.preferences)
        configuration.websiteDataStore = .default()
        configuration.userContentController.add(messageProxy, name: playbackMessageHandler)
        configuration.userContentController.addUserScript(
            WKUserScript(source: playbackBridgeScript,
                         injectionTime: .atDocumentStart,
                         forMainFrameOnly: false))

        // Older YouTube builds occasionally start the main player muted or in
        // a state where the audio track is not selected. Unmute the visible
        // player element so sound is always on, unless playback was paused on
        // purpose (IPTV started or the user pressed pause).
        let audioScript = """
        (function(){
          function forceAudio(){
            var media = document.querySelectorAll('video,audio');
            for (var i = 0; i < media.length; i++) {
              try {
                var m = media[i];
                if (!m.paused && m.offsetWidth > 200 && !window.__iptvUserPaused && !window.__iptvUserMuted) {
                  if (m.muted) { m.muted = false; }
                  if (m.volume < 0.05) { m.volume = 1; }
                }
              } catch (e) {}
            }
          }
          if (!window.__iptvAudioTimer) {
            window.__iptvAudioTimer = setInterval(forceAudio, 1500);
          }
        })();
        """
        configuration.userContentController.addUserScript(
            WKUserScript(source: audioScript,
                         injectionTime: .atDocumentEnd,
                         forMainFrameOnly: false))

        let web = WKWebView(frame: .zero, configuration: configuration)
#if !MODERN
        web.customUserAgent = safariUserAgent
#endif
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = Theme.background
        web.scrollView.backgroundColor = Theme.background
        web.translatesAutoresizingMaskIntoConstraints = false
        return web
    }()

    private var backButton: UIBarButtonItem!
    private var forwardButton: UIBarButtonItem!
    private var reloadButton: UIBarButtonItem!
    private var progressObservation: NSKeyValueObservation?
    private var backObservation: NSKeyValueObservation?
    private var forwardObservation: NSKeyValueObservation?
    private var hasLoaded = false
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?
    private var isAudioInterrupted = false
    private var audioItem: UIBarButtonItem!
    private lazy var messageProxy = WeakScriptMessageHandler(self)
    private var isFetchingNativeTracks = false

    private let playbackMessageHandler = "iptvPlayback"

    /// Bridges HTML5 playback events to native code. `play` pauses IPTV,
    /// `pause` remembers an intentional user pause. The resume helper keeps
    /// the video running after the app or the tab goes to the background.
    private let playbackBridgeScript = """
    (function(){
      if (window.__iptvPlaybackBridge) { return; }
      window.__iptvPlaybackBridge = true;
      window.__iptvUserPaused = false;
      window.__iptvUserMuted = false;
      function isMainMedia(el){
        try {
          if (!el || (el.tagName !== 'VIDEO' && el.tagName !== 'AUDIO')) { return false; }
          return el.offsetWidth > 200;
        } catch (e) { return false; }
      }
      document.addEventListener('play', function(e){
        if (!isMainMedia(e.target)) { return; }
        window.__iptvUserPaused = false;
        if (!window.__iptvUserMuted) {
          try {
            if (e.target.muted) { e.target.muted = false; }
            if (e.target.volume < 0.05) { e.target.volume = 1; }
          } catch (err) {}
        }
        try { window.webkit.messageHandlers.iptvPlayback.postMessage('play'); } catch (e) {}
      }, true);
      document.addEventListener('pause', function(e){
        if (!isMainMedia(e.target)) { return; }
        if (!document.hidden) { window.__iptvUserPaused = true; }
      }, true);
      document.addEventListener('volumechange', function(e){
        if (!isMainMedia(e.target)) { return; }
        window.__iptvUserMuted = !!e.target.muted;
      }, true);
      window.__iptvResumePlayback = function(){
        if (window.__iptvUserPaused) { return; }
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
        setTimeout(window.__iptvResumePlayback, 250);
      });
    })();
    """

    /// Finds the live YouTube player object. Desktop/tablet YouTube keeps the
    /// audio-track API on `#movie_player`; the mobile web client can wrap the
    /// same object inside `ytd-player`/`ytm-player`. Every candidate is probed
    /// so the picker keeps working across those layouts and iOS versions.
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

    /// Lists the audio tracks that the current YouTube player exposes together
    /// with the mute state, so the menu is never a dead end.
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

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "YouTube"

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
            guard let self = self else { return }
            DispatchQueue.main.async {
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

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // UITabBarController detaches the inactive tab's view. Keep the web
        // player running so YouTube audio survives a tab switch.
        guard presentedViewController == nil else { return }
        resumeBackgroundPlayback()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        activateAudioSession()
        resumeBackgroundPlayback()
        guard !hasLoaded else { return }
        hasLoaded = true

        // The Windows app remembers the last YouTube page. Keep the same
        // behaviour, but never restore a non-YouTube URL.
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

    deinit {
        progressObservation?.invalidate()
        backObservation?.invalidate()
        forwardObservation?.invalidate()
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = routeChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = activationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = backgroundObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if isViewLoaded {
            webView.configuration.userContentController
                .removeScriptMessageHandler(forName: playbackMessageHandler)
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.stopLoading()
        }
    }

    // MARK: - Audio session

    /// WKWebView media uses the app's audio session. Without the `.playback`
    /// category the iPad silent switch can mute YouTube completely.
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
                    // Phone calls, FaceTime, Siri or intercom must silence YouTube
                    // immediately and prevent background auto-resume during the call.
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
                // The app has background audio enabled, so YouTube must keep
                // playing without PiP as well. WebKit occasionally pauses the
                // element on backgrounding; resume it once.
                self.resumeBackgroundPlayback()
            }
    }

    // MARK: - Media source

    /// YouTube only exposes its dubbed audio tracks through adaptive streaming
    /// (Media Source Extensions). WebKit keeps MSE turned off for WKWebView on
    /// iOS by default, so the mobile page falls back to a single progressive
    /// stream and `getAvailableAudioTracks` stays empty. Enabling the private
    /// preference before the web view is created makes YouTube use the same
    /// adaptive streams it uses in Safari, which is what makes the track
    /// picker work on older iOS releases. Both the Objective-C selector and the
    /// C API are guarded because the symbol is absent on some iOS versions.
    private func enableMediaSource(in preferences: WKPreferences) {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 15 else { return }

        // Preferred: the C entry point that WebKit exports. It is the same
        // switch the private selector toggles, so it reaches the preference
        // before the web view has created its process pool.
        typealias CSetter = @convention(c) (UnsafeRawPointer, Bool) -> Void
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)
        if let symbol = dlsym(defaultHandle, "WKPreferencesSetMediaSourceEnabled") {
            let setter = unsafeBitCast(symbol, to: CSetter.self)
            setter(Unmanaged.passUnretained(preferences).toOpaque(), true)
            return
        }

        // Fallback: call the Objective-C setter directly. KVC cannot be used
        // here because the accessor starts with an underscore and a missing
        // key would raise an exception instead of failing quietly.
        let selector = NSSelectorFromString("_setMediaSourceEnabled:")
        guard let method = class_getInstanceMethod(WKPreferences.self, selector) else { return }
        typealias ObjCSetter = @convention(c) (UnsafeRawPointer, Selector, Bool) -> Void
        let implementation = unsafeBitCast(method_getImplementation(method), to: ObjCSetter.self)
        implementation(Unmanaged.passUnretained(preferences).toOpaque(), selector, true)
    }

    // MARK: - Layout

    private func setupToolbar() {
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.isTranslucent = false
        toolbar.barTintColor = Theme.panel
        toolbar.tintColor = Theme.text

        backButton = UIBarButtonItem(title: "‹", style: .plain, target: self, action: #selector(goBack))
        forwardButton = UIBarButtonItem(title: "›", style: .plain, target: self, action: #selector(goForward))
        reloadButton = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(reload))

        let homeButton = UIBarButtonItem(title: "Ana Sayfa", style: .plain, target: self, action: #selector(loadHome))
        let safariButton = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(share))
        let flexible = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let fixed = UIBarButtonItem(barButtonSystemItem: .fixedSpace, target: nil, action: nil)
        fixed.width = 12

        toolbar.items = [backButton, fixed, forwardButton, flexible, homeButton, flexible,
                         reloadButton, fixed, safariButton]
        view.addSubview(toolbar)
    }

    private func setupErrorView() {
        errorView.translatesAutoresizingMaskIntoConstraints = false
        errorView.backgroundColor = Theme.background
        errorView.isHidden = true
        view.addSubview(errorView)

        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorHint.textAlignment = .center
        errorHint.numberOfLines = 0

        retryButton.setTitle("Yeniden dene", for: .normal)
        retryButton.setTitleColor(Theme.background, for: .normal)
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
        guard let url = webView.url else {
            open(url: homeURL)
            return
        }
        open(url: url)
    }

    @objc private func share() {
        guard let url = webView.url else { return }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.barButtonItem = navigationItem.rightBarButtonItem
        }
        present(activity, animated: true, completion: nil)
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
        guard var items = toolbar.items, items.count >= 7 else { return }
        items[6] = reloadButton
        toolbar.items = items
    }

    // MARK: - WKNavigationDelegate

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

    /// Called when an IPTV stream starts: YouTube must go silent immediately
    /// and stay paused until the user starts a new video in this tab.
    func pausePlayback() {
        guard isViewLoaded, webView.url != nil else { return }
        let script = """
        window.__iptvUserPaused = true;
        document.querySelectorAll('video,audio').forEach(function(e){
          try { e.pause(); } catch (_) {}
        });
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
        if #available(iOS 15.0, *) {
            webView.pauseAllMediaPlayback(completionHandler: nil)
        }
    }

    /// Resumes playback that WebKit paused by itself (app sent to background
    /// or tab switched). A pause the user made in the YouTube UI is respected
    /// through the `__iptvUserPaused` flag set by the bridge script.
    private func resumeBackgroundPlayback() {
        guard isViewLoaded, webView.url != nil else { return }
        activateAudioSession()
        webView.evaluateJavaScript("window.__iptvResumePlayback && window.__iptvResumePlayback();",
                                   completionHandler: nil)
    }

    // MARK: - Audio tracks

    /// Opens the audio menu. Rows appear for every audio track YouTube reports
    /// (for example the auto-dubbed language list) and a mute toggle keeps the
    /// menu usable for videos that only have one track.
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
                let mse = payload["mse"] as? Bool ?? false
#if MODERN
                // Without Media Source Extensions the web player can only
                // report the one progressive audio stream, so the dubbed
                // languages have to come from the native resolver.
                if tracks.count <= 1 && !mse && self.currentVideoID() != nil {
                    self.fetchNativeAudioOptions(payload: payload)
                } else {
                    self.presentAudioOptions(payload)
                }
#else
                // On iOS 12, even when MSE shims report true, the web player
                // often exposes at most one progressive track; always resolve
                // dubbed audio tracks natively when <= 1 track is listed.
                _ = mse
                if tracks.count <= 1 && self.currentVideoID() != nil {
                    self.fetchNativeAudioOptions(payload: payload)
                } else {
                    self.presentAudioOptions(payload)
                }
#endif
            }
        }
    }

    /// iOS 12 has no Media Source Extensions, so YouTube's web player can only
    /// report a single progressive audio track. This fallback resolves the
    /// separate dubbed streams and lets the user pick one in the native player.
    private func fetchNativeAudioOptions(payload: [String: Any]) {
        guard !isFetchingNativeTracks else { return }
        guard let videoID = currentVideoID() else {
            presentAudioOptions(payload, extraMessage: "Bu sayfada oynatılan bir video bulunamadı.")
            return
        }

        isFetchingNativeTracks = true
        audioItem.isEnabled = false

        let loading = UIAlertController(title: "Ses",
                                        message: "YouTube ses parçaları alınıyor…",
                                        preferredStyle: .alert)
        present(loading, animated: true, completion: nil)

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
            message: "iOS 12'de YouTube'un kendi oynatıcısı çoklu sesi " +
                "desteklemiyor. Seçtiğiniz dil yerel oynatıcıda açılır.",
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
        present(sheet, animated: true, completion: nil)
    }

    private func openNativePlayer(info: YouTubeStreamInfo,
                                  track: YouTubeAudioTrack,
                                  startTime: TimeInterval) {
        pausePlayback()
        NotificationCenter.default.post(name: .pausePlayback, object: self)
        let player = YouTubeNativePlayerViewController(info: info,
                                                       track: track,
                                                       startTime: startTime)
        // Let the audio action sheet finish dismissing before the full-screen
        // native player is presented.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.presentedViewController == nil else { return }
            self.present(player, animated: true, completion: nil)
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
        present(sheet, animated: true, completion: nil)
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
            // Passing the current position keeps the video from restarting
            // while YouTube rebuilds its audio pipeline.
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
          window.__iptvUserMuted = \(muted ? "true" : "false");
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
            self.present(alert, animated: true, completion: nil)
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == playbackMessageHandler,
              let event = message.body as? String, event == "play" else { return }
        // A YouTube video started: stop any IPTV stream that is still open.
        NotificationCenter.default.post(name: .pausePlayback, object: nil)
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

/// WKUserContentController retains its message handlers. Forwarding through a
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
