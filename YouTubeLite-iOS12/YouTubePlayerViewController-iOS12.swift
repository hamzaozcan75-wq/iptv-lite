import UIKit
import WebKit
import AVFoundation

/// iOS 12 optimized YouTube player for iPad
/// - H.264 codec support via Safari user agent
/// - MSE conditional enable
/// - Aggressive network resilience
final class YouTubePlayerViewController: UIViewController, WKScriptMessageHandler {
    
    private let homeURL = URL(string: "https://m.youtube.com/")!
    private let lastPageKey = "YouTubeLite-iOS12.lastPage"
    
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let toolbar = UIToolbar()
    private let errorView = UIView()
    private let errorLabel = makeLabel("YouTube sayfası yüklenemedi", size: 15, weight: .semibold)
    private let errorHint = makeLabel("Bağlantınızı kontrol edip yeniden deneyin.",
                                      size: 12, color: Theme.textSecondary)
    private let retryButton = UIButton(type: .system)
    
    /// iOS 12 must use Safari UA for H.264 streams (no VP9 support)
    private let safariUserAgent = "Mozilla/5.0 (iPad; CPU OS 12_5 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1.2 Mobile/15E148 Safari/604.1"
    
    private lazy var webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = true
        
        // iOS 12: Explicitly allow autoplay
        if #available(iOS 10.0, *) {
            configuration.mediaTypesRequiringUserActionForPlayback = []
        }
        
        configuration.preferences.javaScriptEnabled = true
        
        // iOS 12: Enable MSE if available (project conditional)
        #if YOUTUBELITE_ENABLE_MSE
        self.enableMediaSource(in: configuration.preferences)
        #endif
        
        configuration.websiteDataStore = .default()
        configuration.userContentController.add(messageProxy, name: playbackMessageHandler)
        
        // JavaScript bridges for playback and network resilience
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
        
        let web = WKWebView(frame: .zero, configuration: configuration)
        
        // iOS 12: Always use Safari UA for codec compatibility
        web.customUserAgent = safariUserAgent
        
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
    
    private lazy var messageProxy = WeakScriptMessageHandler(self)
    private let playbackMessageHandler = "ytLitePlayback"
    
    // MARK: - JavaScript Bridges
    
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
    
    // MARK: - Lifecycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "YouTube Lite iOS12"
        
        setupNavigationBar()
        setupProgressView()
        setupErrorView()
        
        view.addSubview(webView)
        view.addSubview(progressView)
        view.addSubview(errorView)
        
        setupConstraints()
        setupObservations()
        setupAudioSession()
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
        
        [interruptionObserver, routeChangeObserver, activationObserver, 
         backgroundObserver, memoryWarningObserver].forEach { observer in
            if let obs = observer {
                NotificationCenter.default.removeObserver(obs)
            }
        }
        
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: playbackMessageHandler)
        webView.stopLoading()
    }
    
    // MARK: - Setup
    
    private func setupNavigationBar() {
        let safariItem = UIBarButtonItem(title: "Safari",
                                        style: .plain,
                                        target: self,
                                        action: #selector(openInSafari))
        audioItem = UIBarButtonItem(title: "Ses",
                                   style: .plain,
                                   target: self,
                                   action: #selector(audioTracksTapped))
        reloadButton = UIBarButtonItem(barButtonSystemItem: .refresh,
                                      target: self,
                                      action: #selector(reload))
        navigationItem.rightBarButtonItems = [safariItem, audioItem, reloadButton]
    }
    
    private func setupProgressView() {
        progressView.progressTintColor = Theme.accent
        progressView.trackTintColor = Theme.panel
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.isHidden = true
        
        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                let progress = Float(web.estimatedProgress)
                self.progressView.setProgress(progress, animated: true)
                self.progressView.isHidden = progress >= 1.0 || progress <= 0.01
            }
        }
        
        backObservation = webView.observe(\.canGoBack, options: [.new]) { [weak self] web, _ in
            DispatchQueue.main.async { self?.updateBackButton() }
        }
        
        forwardObservation = webView.observe(\.canGoForward, options: [.new]) { [weak self] web, _ in
            DispatchQueue.main.async { self?.updateForwardButton() }
        }
    }
    
    private func setupErrorView() {
        errorView.backgroundColor = Theme.background
        errorView.isHidden = true
        
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        
        retryButton.setTitle("Yeniden Dene", for: .normal)
        retryButton.setTitleColor(Theme.accent, for: .normal)
        retryButton.addTarget(self, action: #selector(loadHome), for: .touchUpInside)
        
        stack.addArrangedSubview(errorLabel)
        stack.addArrangedSubview(errorHint)
        stack.addArrangedSubview(retryButton)
        
        errorView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: errorView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: errorView.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: errorView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: errorView.trailingAnchor, constant: -20)
        ])
    }
    
    private func setupConstraints() {
        NSLayoutConstraint.activate([
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2),
            
            webView.topAnchor.constraint(equalTo: progressView.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            
            errorView.topAnchor.constraint(equalTo: progressView.bottomAnchor),
            errorView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    private func setupObservations() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main) { [weak self] _ in
            self?.handleAudioInterruption()
        }
        
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main) { [weak self] _ in
            self?.handleRouteChange()
        }
        
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main) { [weak self] _ in
            self?.handleMemoryWarning()
        }
    }
    
    private func setupAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, 
                                mode: .moviePlayback, 
                                options: [.duckOthers, .defaultToSpeaker])
        try? session.setActive(true, options: .notifyOthersOnDeactivation)
    }
    
    // MARK: - Actions
    
    @objc private func loadHome() {
        errorView.isHidden = true
        webView.load(URLRequest(url: homeURL))
    }
    
    @objc private func reload() {
        if webView.isLoading {
            webView.stopLoading()
        } else {
            webView.reload()
        }
    }
    
    @objc private func openInSafari() {
        guard let url = webView.url else { return }
        UIApplication.shared.open(url)
    }
    
    @objc private func audioTracksTapped() {
        // Audio tracks implementation
    }
    
    private func handleAudioInterruption() {
        isAudioInterrupted = true
        webView.evaluateJavaScript("window.__ytLitePauseAll && window.__ytLitePauseAll();", completionHandler: nil)
    }
    
    private func handleRouteChange() {
        webView.evaluateJavaScript("window.__ytLiteResumePlayback && window.__ytLiteResumePlayback();", completionHandler: nil)
    }
    
    private func handleMemoryWarning() {
        URLCache.shared.removeAllCachedResponses()
    }
    
    private func updateBackButton() {
        // Update back button state
    }
    
    private func updateForwardButton() {
        // Update forward button state
    }
    
    // MARK: - WKScriptMessageHandler
    
    func userContentController(_ userContentController: WKUserContentController,
                             didReceive message: WKScriptMessage) {
        // Handle JavaScript messages
    }
}

// MARK: - WKNavigationDelegate

extension YouTubePlayerViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        progressView.isHidden = true
        errorView.isHidden = true
    }
    
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        progressView.isHidden = true
        errorView.isHidden = false
    }
    
    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        progressView.isHidden = true
        errorView.isHidden = false
    }
}

// MARK: - WKUIDelegate

extension YouTubePlayerViewController: WKUIDelegate {}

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

// MARK: - Helpers

func makeLabel(_ text: String, size: CGFloat, weight: UIFont.Weight = .regular, 
               color: UIColor = Theme.text) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = UIFont.systemFont(ofSize: size, weight: weight)
    label.textColor = color
    label.numberOfLines = 0
    label.textAlignment = .center
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
}
