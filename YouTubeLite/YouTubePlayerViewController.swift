import UIKit
import WebKit
import AVFoundation

final class YouTubePlayerViewController: UIViewController {
    
    // MARK: - Properties
    
    private let homeURL = URL(string: "https://m.youtube.com/")!
    private var webView: WKWebView!
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let toolbar = UIView()
    private var backButton: UIButton!
    private var forwardButton: UIButton!
    private var homeButton: UIButton!
    private var audioButton: UIButton!
    private var shareButton: UIButton!
    
    private var progressObservation: NSKeyValueObservation?
    private var backObservation: NSKeyValueObservation?
    private var forwardObservation: NSKeyValueObservation?
    private var hasLoaded = false
    
    private lazy var messageProxy = WeakScriptMessageHandler(self)
    
    // MARK: - Playback Bridge Script
    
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
    
    // MARK: - Audio Tracks Script
    
    private let audioTracksScript = """
    (function(){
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
      
      try {
        var p = findPlayer();
        var v = document.querySelector('video');
        var muted = v ? !!v.muted : false;
        var playing = v ? !v.paused : false;
        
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
            out.push({index: i, name: audioTrackName(tracks[i]) || ('Audio ' + (i + 1)),
                      selected: selected});
          }
          return JSON.stringify({mode: 'player', tracks: out, muted: muted, playing: playing});
        }
        
        return JSON.stringify({mode: 'none', tracks: [], muted: muted, playing: playing});
      } catch (e) {
        return JSON.stringify({mode: 'error', tracks: [], reason: String(e)});
      }
    })();
    """
    
    // MARK: - Lifecycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        view.backgroundColor = .black
        title = "YouTube Lite"
        
        setupWebView()
        setupProgressView()
        setupToolbar()
        setupNavigationBar()
        
        observeNotifications()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        
        guard !hasLoaded else { return }
        hasLoaded = true
        loadHome()
    }
    
    deinit {
        progressObservation?.invalidate()
        backObservation?.invalidate()
        forwardObservation?.invalidate()
        
        if webView != nil {
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "ytLitePlayback")
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.stopLoading()
        }
    }
    
    // MARK: - Setup
    
    private func setupWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = true
        
        if #available(iOS 10.0, *) {
            configuration.mediaTypesRequiringUserActionForPlayback = []
        }
        
        configuration.preferences.javaScriptEnabled = true
        configuration.websiteDataStore = .default()
        configuration.userContentController.add(messageProxy, name: "ytLitePlayback")
        configuration.userContentController.addUserScript(
            WKUserScript(source: playbackBridgeScript,
                        injectionTime: .atDocumentStart,
                        forMainFrameOnly: false))
        
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.translatesAutoresizingMaskIntoConstraints = false
        
        view.addSubview(webView)
    }
    
    private func setupProgressView() {
        progressView.progressTintColor = UIColor(red: 1.0, green: 0.0, blue: 0.0, alpha: 1.0)
        progressView.trackTintColor = UIColor(white: 0.2, alpha: 1.0)
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.isHidden = true
        
        view.addSubview(progressView)
        
        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                let progress = Float(web.estimatedProgress)
                self.progressView.setProgress(progress, animated: true)
                self.progressView.isHidden = progress >= 1.0 || progress <= 0.01
            }
        }
        
        backObservation = webView.observe(\.canGoBack, options: [.new]) { [weak self] web, _ in
            DispatchQueue.main.async { self?.updateButtons() }
        }
        
        forwardObservation = webView.observe(\.canGoForward, options: [.new]) { [weak self] web, _ in
            DispatchQueue.main.async { self?.updateButtons() }
        }
    }
    
    private func setupToolbar() {
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.backgroundColor = UIColor(white: 0.1, alpha: 1.0)
        view.addSubview(toolbar)
        
        backButton = createButton(title: "←", action: #selector(goBack))
        forwardButton = createButton(title: "→", action: #selector(goForward))
        homeButton = createButton(title: "Home", action: #selector(loadHome))
        audioButton = createButton(title: "Audio", action: #selector(showAudioMenu))
        shareButton = createButton(title: "Share", action: #selector(share))
        
        [backButton, forwardButton, homeButton, audioButton, shareButton].forEach {
            toolbar.addSubview($0)
        }
        
        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 50),
            
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2),
            
            webView.topAnchor.constraint(equalTo: progressView.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: toolbar.topAnchor),
            
            backButton.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 8),
            backButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 44),
            
            forwardButton.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 4),
            forwardButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            forwardButton.widthAnchor.constraint(equalToConstant: 44),
            
            homeButton.centerXAnchor.constraint(equalTo: toolbar.centerXAnchor),
            homeButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            
            shareButton.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            shareButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            
            audioButton.trailingAnchor.constraint(equalTo: shareButton.leadingAnchor, constant: -8),
            audioButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor)
        ])
        
        updateButtons()
    }
    
    private func setupNavigationBar() {
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .refresh,
            target: self,
            action: #selector(reload))
    }
    
    private func createButton(title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.setTitleColor(UIColor(white: 0.5, alpha: 1.0), for: .disabled)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }
    
    private func observeNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil)
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil)
    }
    
    // MARK: - Actions
    
    @objc private func loadHome() {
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
        if webView.isLoading {
            webView.stopLoading()
        } else if webView.url == nil {
            loadHome()
        } else {
            webView.reload()
        }
    }
    
    @objc private func share() {
        guard let url = webView.url else { return }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = shareButton
            popover.sourceRect = shareButton.bounds
        }
        present(activity, animated: true)
    }
    
    @objc private func showAudioMenu() {
        guard webView.url != nil else {
            showAlert(title: "Audio", message: "Please open a YouTube video first.")
            return
        }
        
        webView.evaluateJavaScript(audioTracksScript) { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard let raw = result as? String,
                      let data = raw.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data),
                      let payload = object as? [String: Any] else {
                    self.showAlert(title: "Audio", message: "Could not read audio tracks.")
                    return
                }
                self.presentAudioOptions(payload)
            }
        }
    }
    
    @objc private func appDidBecomeActive() {
        resumePlayback()
    }
    
    @objc private func appDidEnterBackground() {
        // Keep audio playing
        resumePlayback()
    }
    
    private func resumePlayback() {
        guard webView.url != nil else { return }
        webView.evaluateJavaScript("window.__ytLiteResumePlayback && window.__ytLiteResumePlayback();", completionHandler: nil)
    }
    
    private func updateButtons() {
        backButton.isEnabled = webView.canGoBack
        forwardButton.isEnabled = webView.canGoForward
    }
    
    // MARK: - Audio Tracks
    
    private func presentAudioOptions(_ payload: [String: Any]) {
        let mode = payload["mode"] as? String ?? "none"
        let muted = payload["muted"] as? Bool ?? false
        let tracks = payload["tracks"] as? [[String: Any]] ?? []
        
        let message: String? = tracks.isEmpty ? "This video has only one audio track." : nil
        
        let alert = UIAlertController(title: "Audio Tracks", message: message, preferredStyle: .actionSheet)
        
        for track in tracks {
            guard let index = track["index"] as? Int else { continue }
            let name = track["name"] as? String ?? "Audio \(index + 1)"
            let selected = track["selected"] as? Bool ?? false
            alert.addAction(UIAlertAction(title: (selected ? "✓ " : "") + name, style: .default) { [weak self] _ in
                self?.selectAudioTrack(mode: mode, index: index, name: name)
            })
        }
        
        alert.addAction(UIAlertAction(title: muted ? "Unmute" : "Mute", style: .default) { [weak self] _ in
            self?.setMuted(!muted)
        })
        
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        
        if let popover = alert.popoverPresentationController {
            popover.sourceView = audioButton
            popover.sourceRect = audioButton.bounds
        }
        
        present(alert, animated: true)
    }
    
    private func selectAudioTrack(mode: String, index: Int, name: String) {
        let script = """
        (function(){
          function findPlayer(){
            var direct = [document.getElementById('movie_player'),
                          document.querySelector('.html5-video-player')];
            for (var i = 0; i < direct.length; i++) {
              var c = direct[i];
              if (c && typeof c.getAvailableAudioTracks === 'function') { return c; }
            }
            return null;
          }
          
          try {
            var p = findPlayer();
            if (!p || typeof p.setAudioTrack !== 'function') { return 'no'; }
            var tracks = p.getAvailableAudioTracks() || [];
            if (\(index) < 0 || \(index) >= tracks.length) { return 'no'; }
            var v = document.querySelector('video');
            var time = v ? v.currentTime : 0;
            p.setAudioTrack(tracks[\(index)], time);
            return 'ok';
          } catch (e) { return 'no'; }
        })();
        """
        
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let value = result as? String, value == "ok" {
                    self.showAlert(title: "Audio", message: "Selected: \(name)")
                } else {
                    self.showAlert(title: "Audio", message: "Could not change audio track.")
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
                    self.showAlert(title: "Audio", message: muted ? "Muted" : "Unmuted")
                }
            }
        }
    }
    
    private func showAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

// MARK: - WKNavigationDelegate

extension YouTubePlayerViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        progressView.isHidden = true
    }
    
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        progressView.isHidden = true
    }
    
    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        progressView.isHidden = true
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
            UIApplication.shared.open(url)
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

// MARK: - WKScriptMessageHandler

extension YouTubePlayerViewController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        // Handle playback events if needed
    }
}

// MARK: - Weak Handler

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
