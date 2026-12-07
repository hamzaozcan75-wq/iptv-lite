import UIKit

final class CatalogViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private enum SidebarSelection: Equatable {
        case all
        case favorites
        case continueWatching
        case category(String)
    }

    private struct LoadOutcome {
        let catalogs: [MediaKind: LoadedCatalog]
        let counts: [MediaKind: Int]
        let warning: String?
    }

    private var account: Account
    private let kindControl = UISegmentedControl(items: ["Canlı", "Film", "Dizi"])
    private let sidebar = UITableView(frame: .zero, style: .plain)
    private let itemsTable = UITableView(frame: .zero, style: .plain)
    private let searchBar = UISearchBar()
    private let playerPane = PlayerPane()
    private let loadingView = UIView()
    private let loadingSpinner = UIActivityIndicatorView(style: .whiteLarge)
    private let loadingLabel = makeLabel("Liste yükleniyor…", size: 13, color: Theme.textSecondary)
    private lazy var refreshItem = UIBarButtonItem(barButtonSystemItem: .refresh,
                                                   target: self,
                                                   action: #selector(refreshTapped))
    private lazy var categoriesItem = UIBarButtonItem(title: "Kategoriler",
                                                      style: .plain,
                                                      target: self,
                                                      action: #selector(toggleSidebar))

    private var currentKind: MediaKind = .live
    private var selection: SidebarSelection = .all
    private var categories: [Category] = []
    private var allItems: [MediaItem] = []
    private var filteredItems: [MediaItem] = []
    private var loaded: [MediaKind: LoadedCatalog] = [:]
    private var loadToken = UUID()
    private var isLoading = false
    private var searchWork: DispatchWorkItem?

    #if MODERN
    /// Current-iOS list model: cache-first display, manual refresh only.
    private var lastUpdated: Date?
    private var refreshFailure: String?
    private var categoryHeaderView: CategoryHeaderView?
    private var pendingScrollRestore: (sidebar: CGPoint, items: CGPoint)?
    #endif

    /// Compact-width (iPhone) support. On a phone the category column becomes
    /// a slide-over drawer instead of taking a fixed 248pt slice of the width.
    private var sidebarLeading: NSLayoutConstraint!
    private var sidebarDim: UIView!
    private var regularContentConstraints: [NSLayoutConstraint] = []
    private var compactContentConstraints: [NSLayoutConstraint] = []
    private var sidebarOverlayVisible = false
    private var lastCompactLayout: Bool?

    /// Opening an account or switching segment does not re-download a huge
    /// playlist every time. The refresh button always forces an update.
    private let autoRefreshInterval: TimeInterval = 10 * 60

    init(account: Account) {
        self.account = account
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        searchWork?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = account.name
        navigationItem.prompt = "\(account.mode.title) · \(account.displayHost)"
        // Never replace the back button on iPhone; the category drawer lives
        // on the right side next to refresh.
        navigationItem.rightBarButtonItem = refreshItem

        kindControl.selectedSegmentIndex = 0
        kindControl.tintColor = Theme.accent
        kindControl.addTarget(self, action: #selector(kindChanged), for: .valueChanged)
        kindControl.translatesAutoresizingMaskIntoConstraints = false

        searchBar.delegate = self
        searchBar.searchBarStyle = .minimal
        searchBar.barTintColor = Theme.panel
        searchBar.backgroundColor = Theme.panel
        searchBar.isTranslucent = false
        searchBar.tintColor = Theme.accent
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.backgroundImage = UIImage()
        styleSearchField()

        sidebar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.backgroundColor = Theme.panel
        sidebar.separatorColor = Theme.border
        sidebar.separatorInset = UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 12)
        sidebar.rowHeight = 38
        sidebar.dataSource = self
        sidebar.delegate = self
        sidebar.tableFooterView = UIView()
        sidebar.contentInset = UIEdgeInsets(top: 6, left: 0, bottom: 12, right: 0)

        itemsTable.translatesAutoresizingMaskIntoConstraints = false
        itemsTable.backgroundColor = Theme.background
        itemsTable.separatorColor = Theme.border
        itemsTable.separatorInset = UIEdgeInsets(top: 0, left: 70, bottom: 0, right: 0)
        itemsTable.rowHeight = 70
        itemsTable.dataSource = self
        itemsTable.delegate = self
        itemsTable.tableFooterView = UIView()
        itemsTable.keyboardDismissMode = .onDrag
        itemsTable.register(MediaCell.self, forCellReuseIdentifier: MediaCell.reuseID)

        playerPane.translatesAutoresizingMaskIntoConstraints = false
        playerPane.onFavoriteChanged = { [weak self] in
            self?.reloadContent()
        }

        sidebarDim = UIView()
        sidebarDim.translatesAutoresizingMaskIntoConstraints = false
        sidebarDim.backgroundColor = UIColor(white: 0, alpha: 0.45)
        sidebarDim.isHidden = true
        sidebarDim.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                               action: #selector(dimTapped)))

        view.addSubview(sidebar)
        view.addSubview(kindControl)
        view.addSubview(playerPane)
        view.addSubview(searchBar)
        view.addSubview(itemsTable)
        view.addSubview(sidebarDim)
        setupLoading()

        sidebarLeading = sidebar.leadingAnchor.constraint(equalTo: view.leadingAnchor)

        // On iPad the category column is a permanent sidebar. On compact
        // widths (iPhone) it is hidden off-screen and the content uses the
        // full width; the "Kategoriler" button slides it in over the content.
        regularContentConstraints = [
            kindControl.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: 14),
            playerPane.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            searchBar.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: 6),
            itemsTable.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor)
        ]
        compactContentConstraints = [
            kindControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            playerPane.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            itemsTable.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        ]

        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            sidebarLeading,
            sidebar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 248),

            kindControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            kindControl.widthAnchor.constraint(equalToConstant: 270),
            kindControl.heightAnchor.constraint(equalToConstant: 30),

            playerPane.topAnchor.constraint(equalTo: kindControl.bottomAnchor, constant: 10),
            playerPane.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            playerPane.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: 0.36),

            searchBar.topAnchor.constraint(equalTo: playerPane.bottomAnchor),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            searchBar.heightAnchor.constraint(equalToConstant: 44),

            itemsTable.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            itemsTable.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            itemsTable.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            sidebarDim.topAnchor.constraint(equalTo: view.topAnchor),
            sidebarDim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sidebarDim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            sidebarDim.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        NSLayoutConstraint.activate(regularContentConstraints)

        playerPane.install(in: self)
        updateSidebarSelection()
        _ = showCachedIfAvailable(kind: currentKind)
        autoLoad(kind: currentKind)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if loaded[currentKind] != nil {
            reloadContent()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || navigationController?.isBeingDismissed == true {
            playerPane.stop()
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateCompactLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateCompactLayout()
    }

    private var usesCompactLayout: Bool {
        return traitCollection.horizontalSizeClass == .compact
    }

    private func updateCompactLayout() {
        let compact = usesCompactLayout
        guard compact != lastCompactLayout else { return }
        lastCompactLayout = compact

        NSLayoutConstraint.deactivate(compact ? regularContentConstraints : compactContentConstraints)
        NSLayoutConstraint.activate(compact ? compactContentConstraints : regularContentConstraints)

        if compact {
            navigationItem.rightBarButtonItems = [refreshItem, categoriesItem]
            sidebar.layer.shadowColor = UIColor.black.cgColor
            sidebar.layer.shadowOpacity = 0.35
            sidebar.layer.shadowRadius = 10
            sidebar.layer.shadowOffset = CGSize(width: 2, height: 0)
            sidebarLeading.constant = -248
            sidebarDim.isHidden = true
            sidebarOverlayVisible = false
        } else {
            navigationItem.rightBarButtonItems = [refreshItem]
            sidebar.layer.shadowOpacity = 0
            sidebarLeading.constant = 0
            sidebarDim.isHidden = true
            sidebarOverlayVisible = false
        }
        view.setNeedsLayout()
    }

    @objc private func toggleSidebar() {
        if sidebarOverlayVisible {
            hideSidebarOverlay()
        } else {
            showSidebarOverlay()
        }
    }

    private func showSidebarOverlay() {
        guard lastCompactLayout == true else { return }
        sidebarOverlayVisible = true
        sidebarDim.isHidden = false
        view.bringSubviewToFront(sidebarDim)
        view.bringSubviewToFront(sidebar)
        if let indexPath = indexPath(for: selection) {
            sidebar.scrollToRow(at: indexPath, at: .middle, animated: false)
        }
        sidebarLeading.constant = 0
        UIView.animate(withDuration: 0.22) {
            self.view.layoutIfNeeded()
        }
    }

    @objc private func dimTapped() {
        hideSidebarOverlay()
    }

    private func hideSidebarOverlay() {
        guard sidebarOverlayVisible else { return }
        sidebarOverlayVisible = false
        sidebarLeading.constant = -248
        UIView.animate(withDuration: 0.22, animations: {
            self.view.layoutIfNeeded()
        }, completion: { _ in
            if !self.sidebarOverlayVisible {
                self.sidebarDim.isHidden = true
            }
        })
    }

    // MARK: - Layout

    private func setupLoading() {
        loadingView.translatesAutoresizingMaskIntoConstraints = false
        loadingView.backgroundColor = Theme.background.withAlphaComponent(0.94)
        loadingView.isHidden = true
        view.addSubview(loadingView)

        loadingSpinner.color = Theme.textSecondary
        loadingSpinner.hidesWhenStopped = true
        loadingSpinner.translatesAutoresizingMaskIntoConstraints = false
        loadingLabel.translatesAutoresizingMaskIntoConstraints = false

        loadingView.addSubview(loadingSpinner)
        loadingView.addSubview(loadingLabel)

        NSLayoutConstraint.activate([
            loadingView.topAnchor.constraint(equalTo: view.topAnchor),
            loadingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            loadingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            loadingView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            loadingSpinner.centerXAnchor.constraint(equalTo: loadingView.centerXAnchor),
            loadingSpinner.centerYAnchor.constraint(equalTo: loadingView.centerYAnchor, constant: -14),

            loadingLabel.topAnchor.constraint(equalTo: loadingSpinner.bottomAnchor, constant: 10),
            loadingLabel.centerXAnchor.constraint(equalTo: loadingView.centerXAnchor)
        ])
    }

    private func showLoading(_ visible: Bool) {
        loadingView.isHidden = !visible
        if visible {
            loadingSpinner.startAnimating()
        } else {
            loadingSpinner.stopAnimating()
        }
    }

    // MARK: - Loading

    @objc private func kindChanged() {
        let kinds: [MediaKind] = [.live, .movie, .series]
        let index = max(0, min(kindControl.selectedSegmentIndex, kinds.count - 1))
        currentKind = kinds[index]
        selection = .all

        #if MODERN
        // The previous kind's update time must not linger while the new
        // kind's cache is being read.
        lastUpdated = nil
        refreshFailure = nil
        pendingScrollRestore = nil
        #endif

        searchBar.text = ""
        searchBar.resignFirstResponder()
        loadToken = UUID()
        isLoading = false
        searchBar.isUserInteractionEnabled = true
        setRefreshing(false)
        playerPane.stop()
        updateSidebarSelection()

        if let catalog = loaded[currentKind] {
            showLoading(false)
            apply(catalog: catalog, warning: nil)
        } else if showCachedIfAvailable(kind: currentKind) {
            showLoading(false)
            autoLoad(kind: currentKind)
        } else {
            categories = []
            allItems = []
            filteredItems = []
            sidebar.reloadData()
            itemsTable.reloadData()
            itemsTable.backgroundView = nil
            autoLoad(kind: currentKind)
        }
    }

    @objc private func refreshTapped() {
        guard !isLoading else { return }
        requestLoad(kind: currentKind)
    }

    /// Modern: cache-first display, manual refresh only. Legacy: refresh when
    /// the cached catalog is older than `autoRefreshInterval`.
    private func autoLoad(kind: MediaKind) {
        #if MODERN
        // Current-iOS build: never refresh automatically once a cache exists.
        // The first open for an account+kind fills the cache once; after that
        // only the explicit "Güncelle" action performs a network request.
        if Store.shared.catalogCacheExists(accountID: account.id, kind: kind) {
            setRefreshing(false)
            return
        }
        requestLoad(kind: kind)
        #else
        if Store.shared.catalogCacheIsFresh(accountID: account.id,
                                            kind: kind,
                                            maxAge: autoRefreshInterval) {
            setRefreshing(false)
            return
        }
        requestLoad(kind: kind)
        #endif
    }

    private func requestLoad(kind: MediaKind) {
        let token = UUID()
        loadToken = token
        isLoading = true

        #if MODERN
        refreshFailure = nil
        #endif

        // Keep the already displayed (cached) catalog on screen while the
        // refresh runs. The full-screen blocker is only used on first load.
        let hasData = !allItems.isEmpty

        #if MODERN
        // Remember where the lists were before the swap so a successful
        // refresh does not throw the user back to the top. First loads and
        // kind switches start without a restore target.
        pendingScrollRestore = hasData
            ? (sidebar: sidebar.contentOffset, items: itemsTable.contentOffset)
            : nil
        #endif

        showLoading(!hasData)
        if !hasData {
            itemsTable.backgroundView = nil
        }
        searchBar.isUserInteractionEnabled = hasData
        setRefreshing(true)

        let account = self.account
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let outcome = self.loadOutcome(account: account, kind: kind)

            DispatchQueue.main.async {
                guard token == self.loadToken else { return }
                self.isLoading = false
                self.showLoading(false)
                self.searchBar.isUserInteractionEnabled = true
                self.setRefreshing(false)

                switch outcome {
                case .failure(let error):
                    self.handleLoadFailure(kind: kind, error: error)
                case .success(let value):
                    if let catalog = value.catalogs[kind] {
                        // Discard any catalog for the other two kinds so a
                        // single screen never keeps every list in memory.
                        self.loaded = [kind: catalog]
                    }
                    self.updateAccountStats(counts: value.counts)
                    if let catalog = value.catalogs[kind] ?? self.loaded[kind] {
                        self.apply(catalog: catalog, warning: value.warning)
                    } else {
                        self.handleLoadFailure(kind: kind,
                                               error: APIError(message: "Liste yüklenemedi."))
                    }
                }
            }
        }
    }

    /// Loads one catalog. M3U accounts whose URL is an Xtream `get.php`
    /// endpoint are loaded through `player_api.php` for every kind. Their
    /// playlist export cannot be used as the primary source: series are
    /// emitted one episode per line (grouped by series title instead of
    /// category), so a 139-category panel appears as tens of thousands of
    /// fake categories and the download is hundreds of megabytes. If the API
    /// is not available, the playlist is parsed as before.
    private func loadOutcome(account: Account, kind: MediaKind) -> Result<LoadOutcome, Error> {
        let xtream: Account? = account.mode == .xtream ? account : account.xtreamEquivalent

        if let xtream = xtream {
            do {
                let api = XtreamAPI(account: xtream)
                let catalog = try api.load(kind: kind)
                if account.mode == .m3u, catalog.items.isEmpty {
                    // A get.php URL that answers the API with an empty list is
                    // not a usable Xtream panel; parse the playlist instead.
                    throw APIError(message: "API boş liste döndürdü.")
                }
                Store.shared.saveCatalog(catalog, accountID: account.id, kind: kind)
                return .success(LoadOutcome(catalogs: [kind: catalog],
                                            counts: [kind: catalog.items.count],
                                            warning: catalog.warning))
            } catch {
                guard account.mode == .m3u else { return .failure(error) }
                // API unavailable: fall back to the playlist below.
            }
        }

        return loadM3UOutcome(account: account, kind: kind)
    }

    private func loadM3UOutcome(account: Account, kind: MediaKind) -> Result<LoadOutcome, Error> {
        do {
            let result = try M3ULoader.load(account: account)
            #if MODERN
            // The M3U loader can silently fall back to the downloaded
            // playlist file when the network is down. For the current
            // build that is a failed refresh: keep the list that is
            // already on screen and leave "last updated" untouched.
            if result.usedCache {
                throw APIError(message: result.warning ?? "Liste güncellenemedi.")
            }
            #endif
            var counts: [MediaKind: Int] = [:]
            var selected: LoadedCatalog?
            for mediaKind in MediaKind.allCases {
                guard let catalog = result.catalogs[mediaKind] else { continue }
                counts[mediaKind] = catalog.items.count
                Store.shared.saveCatalog(catalog,
                                         accountID: account.id,
                                         kind: mediaKind)
                if mediaKind == kind {
                    selected = catalog
                }
            }
            // Only the catalog that is currently on screen is kept in
            // memory. The other kinds live in the disk cache and are
            // loaded back when the user switches segment.
            let catalogs = selected.map { [kind: $0] } ?? [:]
            return .success(LoadOutcome(catalogs: catalogs,
                                        counts: counts,
                                        warning: result.warning))
        } catch {
            return .failure(error)
        }
    }

    /// On a failed update the previous catalog must stay usable. Only when
    /// there is no cached catalog at all do we fall back to the error screen.
    private func handleLoadFailure(kind: MediaKind, error: Error) {
        guard kind == currentKind else { return }

        #if MODERN
        // A failed manual refresh must never erase the list that is already
        // on screen. Keep it, keep the previous "last updated" value, and
        // report the failure inline instead of presenting a blocking alert.
        guard let catalog = loaded[kind] ?? Store.shared.cachedCatalog(accountID: account.id,
                                                                       kind: kind) else {
            showLoadError(error.localizedDescription)
            return
        }
        loaded = [kind: catalog]
        apply(catalog: catalog, warning: nil)
        refreshFailure = error.localizedDescription
        updateCategoryHeader()
        #else
        guard let catalog = loaded[kind] ?? Store.shared.cachedCatalog(accountID: account.id,
                                                                       kind: kind),
              !catalog.items.isEmpty else {
            showLoadError(error.localizedDescription)
            return
        }
        loaded = [kind: catalog]
        apply(catalog: catalog,
              warning: "Liste güncellenemedi; son kaydedilen liste gösteriliyor. (\(error.localizedDescription))")
        #endif
    }

    private func setRefreshing(_ refreshing: Bool) {
        let base = "\(account.mode.title) · \(account.displayHost)"
        navigationItem.prompt = refreshing ? "\(base) · Güncelleniyor…" : base
        refreshItem.isEnabled = !refreshing

        #if MODERN
        updateCategoryHeader()
        #endif
    }

    @discardableResult
    private func showCachedIfAvailable(kind: MediaKind) -> Bool {
        #if MODERN
        if let cached = Store.shared.cachedCatalog(accountID: account.id, kind: kind) {
            if kind == currentKind {
                loaded = [kind: cached]
                apply(catalog: cached, warning: nil)
            }
            return true
        }
        // An unreadable cache must not leave the screen empty forever. Drop it
        // so autoLoad performs the one allowed first fetch.
        if Store.shared.catalogCacheExists(accountID: account.id, kind: kind) {
            Store.shared.removeCatalogCache(accountID: account.id, kind: kind)
        }
        return false
        #else
        guard let cached = Store.shared.cachedCatalog(accountID: account.id, kind: kind),
              !cached.items.isEmpty else { return false }
        if kind == currentKind {
            loaded = [kind: cached]
            apply(catalog: cached, warning: nil)
        }
        return true
        #endif
    }

    private func updateAccountStats(counts: [MediaKind: Int]) {
        for (kind, count) in counts {
            switch kind {
            case .live: account.liveCount = count
            case .movie: account.movieCount = count
            case .series: account.seriesCount = count
            }
        }
        account.statsUpdated = Date()
        Store.shared.updateAccount(account)
    }

    private func apply(catalog: LoadedCatalog, warning: String?) {
        categories = catalog.categories
        allItems = catalog.items
        if case .category(let id) = selection, !categories.contains(where: { $0.id == id }) {
            selection = .all
        }

        #if MODERN
        lastUpdated = Store.shared.catalogCacheDate(accountID: account.id, kind: currentKind)
        refreshFailure = nil
        #endif

        reloadContent()
        if let warning = warning, !warning.isEmpty, presentedViewController == nil {
            let alert = UIAlertController(title: "Liste", message: warning, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Tamam", style: .default))
            present(alert, animated: true, completion: nil)
        }
    }

    private func reloadContent() {
        var base: [MediaItem]
        switch selection {
        case .all:
            base = allItems
        case .favorites:
            let favorites = Set(Store.shared.favorites.map { $0.item.key })
            base = allItems.filter { favorites.contains($0.key) }
        case .continueWatching:
            let keys = Set(Store.shared.progress.keys)
            base = allItems.filter { keys.contains($0.key) }
        case .category(let id):
            base = allItems.filter { $0.categoryID == id }
        }

        let query = currentQuery
        if query.isEmpty {
            filteredItems = base
        } else {
            filteredItems = base.filter { item in
                item.name.range(of: query,
                                options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    || item.categoryName.range(of: query,
                                               options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }

        sidebar.reloadData()
        updateSidebarSelection()
        itemsTable.reloadData()
        updateEmptyState(query: query)
        updateSearchPlaceholder()

        #if MODERN
        restorePendingScrollIfNeeded()
        #endif
    }

    #if MODERN
    /// Keeps the category list scroll position and the item list position
    /// stable when a manual refresh swaps in a new list.
    private func restorePendingScrollIfNeeded() {
        guard let restore = pendingScrollRestore else { return }
        pendingScrollRestore = nil
        view.layoutIfNeeded()
        sidebar.layoutIfNeeded()
        itemsTable.layoutIfNeeded()
        sidebar.setContentOffset(clampedOffset(restore.sidebar, for: sidebar), animated: false)
        itemsTable.setContentOffset(clampedOffset(restore.items, for: itemsTable), animated: false)
    }

    private func clampedOffset(_ offset: CGPoint, for table: UITableView) -> CGPoint {
        let minY = -table.adjustedContentInset.top
        let maxY = max(minY, table.contentSize.height - table.bounds.height
                       + table.adjustedContentInset.bottom)
        return CGPoint(x: offset.x, y: min(max(offset.y, minY), maxY))
    }

    private func updateCategoryHeader() {
        categoryHeaderView?.configure(updatedAt: lastUpdated,
                                      isRefreshing: isLoading,
                                      failure: refreshFailure)
    }
    #endif

    private func updateEmptyState(query: String) {
        if filteredItems.isEmpty {
            let title: String
            let hint: String
            if !query.isEmpty {
                title = "Sonuç bulunamadı"
                hint = visibleCategories.isEmpty
                    ? "Farklı bir arama deneyin."
                    : (usesCompactLayout
                        ? "Kategoriler düğmesinden bir kategori seçebilirsiniz."
                        : "Soldaki kategori listesinden bir kategori seçebilirsiniz.")
            } else if selection == .favorites {
                title = "Bu hesapta favori yok"
                hint = "Yayın listesindeki ☆ simgesine dokunarak favori ekleyin."
            } else if selection == .continueWatching {
                title = "Devam eden yayın yok"
                hint = "Bir film veya bölüm izlemeye başladığınızda burada görünür."
            } else if allItems.isEmpty {
                title = "Bu listede yayın yok"
                hint = "Hesabı düzenleyip listeyi yenileyin."
            } else {
                title = "Bu kategoride yayın yok"
                hint = "Başka bir kategori seçin."
            }
            itemsTable.backgroundView = makeEmptyState(title: title, hint: hint, retry: false)
        } else {
            itemsTable.backgroundView = nil
        }
    }

    private func showLoadError(_ message: String) {
        categories = []
        allItems = []
        filteredItems = []

        #if MODERN
        lastUpdated = nil
        refreshFailure = nil
        #endif

        sidebar.reloadData()
        itemsTable.reloadData()
        itemsTable.backgroundView = makeEmptyState(title: "Liste yüklenemedi",
                                                   hint: message,
                                                   retry: true)
    }

    private func makeEmptyState(title: String, hint: String, retry: Bool) -> UIView {
        let container = UIView()
        let titleLabel = makeLabel(title, size: 16, weight: .semibold)
        titleLabel.textAlignment = .center
        let hintLabel = makeLabel(hint, size: 12, color: Theme.textSecondary)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [titleLabel, hintLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        var constraints = [
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: -12),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -20)
        ]

        if retry {
            let button = UIButton(type: .system)
            button.setTitle("Yeniden dene", for: .normal)
            button.setTitleColor(Theme.background, for: .normal)
            button.titleLabel?.font = Theme.font(14, weight: .semibold)
            button.backgroundColor = Theme.accent
            button.layer.cornerRadius = 9
            button.contentEdgeInsets = UIEdgeInsets(top: 9, left: 16, bottom: 9, right: 16)
            button.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
            stack.addArrangedSubview(button)
            constraints.append(button.heightAnchor.constraint(equalToConstant: 36))
        }

        NSLayoutConstraint.activate(constraints)
        return container
    }

    @objc private func retryTapped() {
        requestLoad(kind: currentKind)
    }

    // MARK: - Sidebar

    private var libraryRows: [(SidebarSelection, String, String)] {
        let favorites = Store.shared.favorites(for: currentKind)
            .filter { $0.accountID == account.id }
            .count
        let continueCount = Store.shared.continueItems(for: currentKind)
            .filter { $0.accountID == account.id }
            .count
        return [
            (.all, "Tümü", "▦"),
            (.favorites, "Favoriler (\(favorites))", "★"),
            (.continueWatching, "Devam Et (\(continueCount))", "▶")
        ]
    }

    private var currentQuery: String {
        return (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Searching also narrows the category column, so a category can be found
    /// by typing part of its name even in very long lists. The selected
    /// category is always kept visible while its channels are being filtered.
    private var visibleCategories: [Category] {
        let query = currentQuery
        guard !query.isEmpty else { return categories }
        var result = categories.filter {
            $0.name.range(of: query,
                          options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        if case .category(let id) = selection,
           !result.contains(where: { $0.id == id }),
           let selected = categories.first(where: { $0.id == id }) {
            result.insert(selected, at: 0)
        }
        return result
    }

    private func updateSidebarSelection() {
        guard let indexPath = indexPath(for: selection) else { return }
        sidebar.selectRow(at: indexPath, animated: false, scrollPosition: .none)
    }

    private func indexPath(for selection: SidebarSelection) -> IndexPath? {
        switch selection {
        case .all:
            return IndexPath(row: 0, section: 0)
        case .favorites:
            return IndexPath(row: 1, section: 0)
        case .continueWatching:
            return IndexPath(row: 2, section: 0)
        case .category(let id):
            guard let index = visibleCategories.firstIndex(where: { $0.id == id }) else { return nil }
            return IndexPath(row: index, section: 1)
        }
    }

    // MARK: - Table

    func numberOfSections(in tableView: UITableView) -> Int {
        return tableView === sidebar ? 2 : 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if tableView === sidebar {
            return section == 0 ? libraryRows.count : visibleCategories.count
        }
        return filteredItems.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard tableView === sidebar else { return nil }
        return section == 0 ? "KİTAPLIK" : "KATEGORİLER"
    }

    #if MODERN
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard tableView === sidebar, section == 1 else { return nil }
        let header = CategoryHeaderView()
        header.onRefresh = { [weak self] in self?.refreshTapped() }
        header.configure(updatedAt: lastUpdated,
                         isRefreshing: isLoading,
                         failure: refreshFailure)
        categoryHeaderView = header
        return header
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        guard tableView === sidebar else { return UITableView.automaticDimension }
        return section == 1 ? 58 : 30
    }
    #endif

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if tableView === sidebar {
            let cell = SidebarCell(style: .default, reuseIdentifier: SidebarCell.reuseID)
            if indexPath.section == 0 {
                let row = libraryRows[indexPath.row]
                let isSelected = row.0 == selection
                cell.configure(title: row.1, count: nil, symbol: row.2, selected: isSelected)
            } else {
                let category = visibleCategories[indexPath.row]
                let isSelected = selection == .category(category.id)
                cell.configure(title: category.name,
                               count: category.count,
                               symbol: "▸",
                               selected: isSelected)
            }
            return cell
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: MediaCell.reuseID,
                                                 for: indexPath) as! MediaCell
        let item = filteredItems[indexPath.row]
        cell.configure(item: item,
                       favorite: Store.shared.isFavorite(item),
                       progress: Store.shared.progress[item.key],
                       showsDisclosure: item.isSeriesIndex)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if tableView === sidebar {
            if indexPath.section == 0 {
                selection = libraryRows[indexPath.row].0
            } else {
                selection = .category(visibleCategories[indexPath.row].id)
            }
            sidebar.deselectRow(at: indexPath, animated: false)
            updateSidebarSelection()
            reloadContent()
            hideSidebarOverlay()
            return
        }

        itemsTable.deselectRow(at: indexPath, animated: true)
        let item = filteredItems[indexPath.row]
        open(item)
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard tableView === itemsTable else { return nil }
        let item = filteredItems[indexPath.row]
        let favorite = Store.shared.isFavorite(item)
        let action = UIContextualAction(style: favorite ? .destructive : .normal,
                                        title: favorite ? "Çıkar" : "Favori") { _, _, done in
            Store.shared.toggleFavorite(item)
            self.reloadContent()
            done(true)
        }
        action.backgroundColor = favorite ? Theme.danger : Theme.accent
        return UISwipeActionsConfiguration(actions: [action])
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let header = view as? UITableViewHeaderFooterView else { return }
        header.contentView.backgroundColor = Theme.panel
        header.textLabel?.textColor = Theme.textFaint
        header.textLabel?.font = Theme.font(10, weight: .semibold)
    }

    // MARK: - Open and play

    private func open(_ item: MediaItem) {
        if item.isSeriesIndex {
            openSeries(item)
            return
        }
        guard item.playURL != nil else {
            showAlert("Bu öğe için geçerli bir yayın adresi yok.")
            return
        }
        let resume = item.kind == .live ? 0 : Store.shared.progress(for: item)
        if resume > 5 {
            let alert = UIAlertController(title: item.name,
                                          message: "Kaldığınız yerden devam etmek ister misiniz?",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Baştan", style: .default) { _ in
                self.playerPane.play(item: item, resume: 0)
            })
            alert.addAction(UIAlertAction(title: "Devam et", style: .default) { _ in
                self.playerPane.play(item: item, resume: resume)
            })
            alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
            present(alert, animated: true, completion: nil)
            return
        }
        playerPane.play(item: item, resume: 0)
    }

    private func openSeries(_ item: MediaItem) {
        playerPane.stop()
        let episodes = EpisodesViewController(account: account, series: item)
        navigationController?.pushViewController(episodes, animated: true)
    }

    private func showAlert(_ message: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Oynatma", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Tamam", style: .default))
        present(alert, animated: true, completion: nil)
    }

    // MARK: - Search

    /// The default minimal search bar keeps dark text on our dark panel on
    /// iOS 12, which makes typed text unreadable. Style the inner text field
    /// explicitly so text, placeholder and cursor stay visible.
    private var searchTextField: UITextField? {
        if #available(iOS 13.0, *) {
            return searchBar.searchTextField
        }
        return searchBar.value(forKey: "searchField") as? UITextField
    }

    private func styleSearchField() {
        guard let field = searchTextField else { return }

        field.textColor = Theme.text
        field.tintColor = Theme.accent
        field.font = Theme.font(15)
        field.keyboardAppearance = .dark
        field.returnKeyType = .search
        field.borderStyle = .none
        field.background = nil
        field.backgroundColor = Theme.field
        field.layer.cornerRadius = 9
        field.clipsToBounds = true
        field.attributedPlaceholder = Theme.placeholder("Kanal, film veya dizi ara")
        field.clearButtonMode = .whileEditing
        if let glass = field.leftView as? UIImageView {
            glass.tintColor = Theme.textFaint
        }
    }

    private func updateSearchPlaceholder() {
        guard let field = searchTextField else { return }
        let text: String
        if case .category(let id) = selection,
           let category = categories.first(where: { $0.id == id }) {
            text = "\(category.name) içinde ara"
        } else {
            text = "Kanal, film veya dizi ara"
        }
        field.attributedPlaceholder = Theme.placeholder(text)
    }

    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        searchBar.setShowsCancelButton(true, animated: true)
    }

    func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
        searchBar.setShowsCancelButton(false, animated: true)
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        searchWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.reloadContent()
        }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        searchWork?.cancel()
        reloadContent()
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        searchBar.text = ""
        searchBar.resignFirstResponder()
        searchWork?.cancel()
        reloadContent()
    }
}

#if MODERN
/// Header above the category rows. It shows the last successful update time
/// and hosts the manual refresh action; nothing here refreshes on its own.
private final class CategoryHeaderView: UIView {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.dateFormat = "d MMM yyyy HH:mm"
        return formatter
    }()

    private let titleLabel = makeLabel("KATEGORİLER",
                                       size: 10,
                                       weight: .semibold,
                                       color: Theme.textFaint)
    private let updatedLabel = makeLabel("", size: 10, color: Theme.textFaint)
    private let refreshButton = UIButton(type: .system)

    var onRefresh: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.panel

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        updatedLabel.translatesAutoresizingMaskIntoConstraints = false

        refreshButton.setTitle("Güncelle", for: .normal)
        refreshButton.setTitleColor(Theme.accent, for: .normal)
        refreshButton.setTitleColor(Theme.textFaint, for: .disabled)
        refreshButton.titleLabel?.font = Theme.font(11, weight: .semibold)
        refreshButton.addTarget(self, action: #selector(refreshTapped), for: .touchUpInside)
        refreshButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(updatedLabel)
        addSubview(refreshButton)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),

            refreshButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            refreshButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            refreshButton.heightAnchor.constraint(equalToConstant: 26),

            updatedLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            updatedLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            updatedLabel.trailingAnchor.constraint(lessThanOrEqualTo: refreshButton.leadingAnchor,
                                                   constant: -8)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(updatedAt: Date?, isRefreshing: Bool, failure: String?) {
        if isRefreshing {
            refreshButton.setTitle("Güncelleniyor…", for: .normal)
            refreshButton.isEnabled = false
        } else {
            refreshButton.setTitle("Güncelle", for: .normal)
            refreshButton.isEnabled = true
        }

        let base: String
        if let updatedAt = updatedAt {
            base = "Son güncelleme: \(Self.formatter.string(from: updatedAt))"
        } else {
            base = "Son güncelleme: henüz yok"
        }

        if let failure = failure, !failure.isEmpty {
            updatedLabel.text = "\(base) · Güncelleme başarısız"
            updatedLabel.textColor = Theme.danger
        } else {
            updatedLabel.text = base
            updatedLabel.textColor = Theme.textFaint
        }
    }

    @objc private func refreshTapped() {
        onRefresh?()
    }
}
#endif

private final class SidebarCell: UITableViewCell {
    static let reuseID = "SidebarCell"

    private let symbolLabel = makeLabel("", size: 12, weight: .semibold, color: Theme.textFaint)
    private let titleLabel = makeLabel("", size: 13, weight: .medium)
    private let countLabel = makeLabel("", size: 10, color: Theme.textFaint)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.panel
        let selected = UIView()
        selected.backgroundColor = Theme.accentSoft
        selectedBackgroundView = selected

        symbolLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(symbolLabel)
        contentView.addSubview(titleLabel)
        contentView.addSubview(countLabel)

        NSLayoutConstraint.activate([
            symbolLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            symbolLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            symbolLabel.widthAnchor.constraint(equalToConstant: 18),

            titleLabel.leadingAnchor.constraint(equalTo: symbolLabel.trailingAnchor, constant: 1),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: countLabel.leadingAnchor, constant: -6),

            countLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            countLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, count: Int?, symbol: String, selected: Bool) {
        symbolLabel.text = symbol
        titleLabel.text = title
        titleLabel.textColor = selected ? Theme.text : Theme.textSecondary
        symbolLabel.textColor = selected ? Theme.accent : Theme.textFaint
        countLabel.text = count.map { "\($0)" } ?? ""
    }
}
