import UIKit
import WebKit
import AVFoundation

final class YouTubeViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let homeURL = URL(string: "https://m.youtube.com/")!
    private let lastPageKey = "IPTVLite.youtube.lastPage"
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let toolbar = UIToolbar()
    private let errorView = UIView()
    private let errorLabel = makeLabel("YouTube sayfası yüklenemedi", size: 15, weight: .semibold)
    private let errorHint = makeLabel("Bağlantınızı kontrol edip yeniden deneyin.",
                                      size: 12, color: Theme.textSecondary)
    private let retryButton = UIButton(type: .system)

    // Safari's user agent makes YouTube serve H.264 streams that iOS 12 can
    // decode. Some videos otherwise arrive in codecs the old WebKit cannot play.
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
        configuration.websiteDataStore = .default()

        // Older YouTube builds occasionally start the main player muted or in
        // a state where the audio track is not selected. Unmute the visible
        // player element so sound is always on.
        let audioScript = """
        (function(){
          function forceAudio(){
            var media = document.querySelectorAll('video,audio');
            for (var i = 0; i < media.length; i++) {
              try {
                var m = media[i];
                if (!m.paused && m.offsetWidth > 200) {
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
        web.customUserAgent = safariUserAgent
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
    private var activationObserver: NSObjectProtocol?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "YouTube"

        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Safari",
                                                            style: .plain,
                                                            target: self,
                                                            action: #selector(openInSafari))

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

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        activateAudioSession()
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
        if let observer = activationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if isViewLoaded {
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
                guard let info = note.userInfo,
                      let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw),
                      type == .ended else { return }
                self?.activateAudioSession()
            }
        activationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main) { [weak self] _ in
                self?.activateAudioSession()
            }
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

    /// Pauses HTML5 media when the user switches to an IPTV tab, so two
    /// streams never play at the same time.
    func pausePlayback() {
        guard isViewLoaded, webView.url != nil else { return }
        let script = "document.querySelectorAll('video,audio').forEach(function(e){try{e.pause()}catch(_){}});"
        webView.evaluateJavaScript(script, completionHandler: nil)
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
