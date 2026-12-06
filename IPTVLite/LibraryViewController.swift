import UIKit

final class LibraryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    enum Mode {
        case favorites
        case continueWatching

        var title: String {
            switch self {
            case .favorites: return "Favoriler"
            case .continueWatching: return "Devam Et"
            }
        }
    }

    private var mode: Mode
    private let playerPane = PlayerPane()
    private let segmented = UISegmentedControl(items: ["Favoriler", "Devam Et"])
    private let summaryLabel = makeLabel("", size: 11, color: Theme.textFaint)
    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyView = UIView()
    private let emptyTitle = makeLabel("", size: 16, weight: .semibold)
    private let emptyHint = makeLabel("", size: 12, color: Theme.textSecondary)
    private var items: [MediaItem] = []
    private var selectedListID: UUID?
    private lazy var listsItem = UIBarButtonItem(title: "Listeler",
                                                 style: .plain,
                                                 target: self,
                                                 action: #selector(listsTapped))
    private lazy var clearItem = UIBarButtonItem(title: "Temizle",
                                                 style: .plain,
                                                 target: self,
                                                 action: #selector(clearTapped))

    init(mode: Mode) {
        self.mode = mode
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "Kitaplık"
        navigationItem.rightBarButtonItem = clearItem

        segmented.selectedSegmentIndex = mode == .favorites ? 0 : 1
        segmented.tintColor = Theme.accent
        segmented.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        segmented.translatesAutoresizingMaskIntoConstraints = false

        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        summaryLabel.numberOfLines = 1

        playerPane.translatesAutoresizingMaskIntoConstraints = false
        playerPane.onFavoriteChanged = { [weak self] in
            self?.reloadData()
        }
        view.addSubview(segmented)
        view.addSubview(summaryLabel)
        view.addSubview(playerPane)

        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = Theme.background
        table.separatorColor = Theme.border
        table.separatorInset = UIEdgeInsets(top: 0, left: 70, bottom: 0, right: 0)
        table.rowHeight = 70
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.register(MediaCell.self, forCellReuseIdentifier: MediaCell.reuseID)
        view.addSubview(table)

        setupEmpty()
        NSLayoutConstraint.activate([
            segmented.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            segmented.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            segmented.widthAnchor.constraint(equalToConstant: 260),
            segmented.heightAnchor.constraint(equalToConstant: 30),

            summaryLabel.centerYAnchor.constraint(equalTo: segmented.centerYAnchor),
            summaryLabel.leadingAnchor.constraint(equalTo: segmented.trailingAnchor, constant: 14),
            summaryLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -18),

            playerPane.topAnchor.constraint(equalTo: segmented.bottomAnchor, constant: 10),
            playerPane.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            playerPane.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            playerPane.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: 0.38),

            table.topAnchor.constraint(equalTo: playerPane.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])

        playerPane.install(in: self)
        reloadData()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadData()
    }

    func setMode(_ mode: Mode) {
        self.mode = mode
        guard isViewLoaded else { return }
        segmented.selectedSegmentIndex = mode == .favorites ? 0 : 1
        reloadData()
    }

    private func setupEmpty() {
        emptyView.translatesAutoresizingMaskIntoConstraints = false
        emptyView.isHidden = true
        view.addSubview(emptyView)

        emptyTitle.textAlignment = .center
        emptyHint.textAlignment = .center
        emptyHint.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [emptyTitle, emptyHint])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyView.addSubview(stack)

        NSLayoutConstraint.activate([
            emptyView.topAnchor.constraint(equalTo: table.topAnchor),
            emptyView.leadingAnchor.constraint(equalTo: table.leadingAnchor),
            emptyView.trailingAnchor.constraint(equalTo: table.trailingAnchor),
            emptyView.bottomAnchor.constraint(equalTo: table.bottomAnchor),

            stack.centerXAnchor.constraint(equalTo: emptyView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: emptyView.centerYAnchor, constant: -8),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: emptyView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: emptyView.trailingAnchor, constant: -20)
        ])
    }

    // MARK: - Data

    private func reloadData() {
        // A deleted list must not keep filtering the table.
        if let id = selectedListID,
           !Store.shared.favoriteLists.contains(where: { $0.id == id }) {
            selectedListID = nil
        }

        let totalFavorites = Store.shared.favorites.count
        let visibleFavorites = Store.shared.favoriteCount(in: selectedListID)
        let continueCount = Store.shared.progress.count

        if #available(iOS 13.0, *) {
            segmented.setTitle("Favoriler \(visibleFavorites)", forSegmentAt: 0)
            segmented.setTitle("Devam Et \(continueCount)", forSegmentAt: 1)
        } else {
            segmented.setTitle("Favoriler (\(visibleFavorites))", forSegmentAt: 0)
            segmented.setTitle("Devam Et (\(continueCount))", forSegmentAt: 1)
        }

        switch mode {
        case .favorites:
            items = Store.shared.favorites(in: selectedListID).map { $0.item }
            if let list = Store.shared.favoriteList(id: selectedListID) {
                summaryLabel.text = "\"\(list.name)\" · \(items.count) favori"
                emptyTitle.text = "Bu listede favori yok"
                emptyHint.text = "Başka bir liste seçin veya oynatıcıdaki ☆ simgesiyle bu listeye favori ekleyin."
            } else {
                summaryLabel.text = "Tüm listeler · \(totalFavorites) favori"
                emptyTitle.text = "Henüz favori yok"
                emptyHint.text = "Canlı kanal, film veya dizilerdeki ☆ simgesine dokunarak favori ekleyin."
            }
        case .continueWatching:
            items = Store.shared.progress.values
                .sorted { $0.updatedAt > $1.updatedAt }
                .map { $0.item }
            summaryLabel.text = "Tüm hesaplardan \(continueCount) yarım kalan yayın"
            emptyTitle.text = "Devam eden yayın yok"
            emptyHint.text = "Bir film veya bölümü izlemeye başladığınızda burada görünür."
        }

        updateNavButtons()
        emptyView.isHidden = !items.isEmpty
        table.isHidden = items.isEmpty
        clearItem.isEnabled = !items.isEmpty
        table.reloadData()
    }

    private func updateNavButtons() {
        navigationItem.leftBarButtonItem = mode == .favorites ? listsItem : nil
        navigationItem.rightBarButtonItem = clearItem
        listsItem.title = selectedListID == nil ? "Listeler" : "Liste"
    }

    private func selectList(_ id: UUID?) {
        selectedListID = id
        // New favorites added from the player or catalog go to the list that is
        // currently being viewed. "Tümü" falls back to the default list.
        Store.shared.setActiveFavoriteList(id)
        reloadData()
    }

    @objc private func listsTapped() {
        let sheet = UIAlertController(title: "Favori listesi",
                                      message: "Görüntülenecek listeyi seçin.",
                                      preferredStyle: .actionSheet)
        if let popover = sheet.popoverPresentationController {
            popover.barButtonItem = listsItem
        }

        let allTitle = selectedListID == nil ? "✓ Tüm listeler" : "Tüm listeler"
        sheet.addAction(UIAlertAction(title: allTitle, style: .default) { [weak self] _ in
            self?.selectList(nil)
        })

        for list in Store.shared.favoriteLists {
            let count = Store.shared.favoriteCount(in: list.id)
            let title = (list.id == selectedListID ? "✓ " : "") + "\(list.name) (\(count))"
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.selectList(list.id)
            })
        }

        sheet.addAction(UIAlertAction(title: "Yeni liste…", style: .default) { [weak self] _ in
            self?.promptNewList()
        })
        sheet.addAction(UIAlertAction(title: "Listeleri yönet", style: .default) { [weak self] _ in
            self?.manageLists()
        })
        sheet.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
        present(sheet, animated: true, completion: nil)
    }

    private func promptNewList() {
        let alert = UIAlertController(title: "Yeni favori listesi",
                                      message: "Listeye bir ad verin.",
                                      preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "Örn. Filmler, Diziler, Aile"
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Oluştur", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let name = alert?.textFields?.first?.text else { return }
            if let list = Store.shared.createFavoriteList(named: name) {
                self.selectList(list.id)
            } else {
                self.showAlert("Liste oluşturulamadı. Ad boş veya aynı adlı bir liste var.")
            }
        })
        present(alert, animated: true, completion: nil)
    }

    private func manageLists() {
        let controller = FavoriteListsViewController(selectedListID: selectedListID)
        controller.onSelect = { [weak self] id in
            self?.selectList(id)
        }
        if let navigation = navigationController {
            navigation.pushViewController(controller, animated: true)
        } else {
            let navigation = UINavigationController(rootViewController: controller)
            navigation.navigationBar.barTintColor = Theme.panel
            navigation.navigationBar.tintColor = Theme.accent
            navigation.navigationBar.titleTextAttributes = [.foregroundColor: Theme.text]
            navigation.navigationBar.isTranslucent = false
            present(navigation, animated: true, completion: nil)
        }
    }

    private func presentMoveSheet(for item: MediaItem) {
        let current = Store.shared.favoriteListID(for: item)
        let targets = Store.shared.favoriteLists.filter { $0.id != current }
        guard !targets.isEmpty else {
            showAlert("Taşımak için önce yeni bir liste oluşturun.")
            return
        }

        let sheet = UIAlertController(title: "Listeye taşı",
                                      message: item.name,
                                      preferredStyle: .actionSheet)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX,
                                        y: view.bounds.midY,
                                        width: 1,
                                        height: 1)
            popover.permittedArrowDirections = []
        }
        for list in targets {
            sheet.addAction(UIAlertAction(title: list.name, style: .default) { [weak self] _ in
                Store.shared.moveFavorite(item, to: list.id)
                self?.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
        present(sheet, animated: true, completion: nil)
    }

    // MARK: - Table

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: MediaCell.reuseID,
                                                 for: indexPath) as! MediaCell
        let item = items[indexPath.row]
        cell.configure(item: item,
                       favorite: Store.shared.isFavorite(item),
                       progress: Store.shared.progress[item.key],
                       showsDisclosure: item.isSeriesIndex)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        if item.isSeriesIndex {
            openSeries(item)
            return
        }
        play(item)
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let item = items[indexPath.row]
        switch mode {
        case .favorites:
            let remove = UIContextualAction(style: .destructive, title: "Çıkar") { _, _, done in
                Store.shared.removeFavorite(item)
                self.reloadData()
                done(true)
            }
            let move = UIContextualAction(style: .normal, title: "Taşı") { [weak self] _, _, done in
                done(true)
                self?.presentMoveSheet(for: item)
            }
            move.backgroundColor = Theme.accent
            return UISwipeActionsConfiguration(actions: [remove, move])
        case .continueWatching:
            let finish = UIContextualAction(style: .normal, title: "Bitir") { _, _, done in
                Store.shared.removeProgress(item)
                self.reloadData()
                done(true)
            }
            finish.backgroundColor = Theme.textFaint
            return UISwipeActionsConfiguration(actions: [finish])
        }
    }

    // MARK: - Playback

    private func play(_ item: MediaItem) {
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
        guard let account = Store.shared.account(id: item.accountID) else {
            showAlert("Bu dizinin hesabı bulunamadı. Hesabı yeniden ekleyin.")
            return
        }
        playerPane.stop()
        let episodes = EpisodesViewController(account: account, series: item)
        navigationController?.pushViewController(episodes, animated: true)
    }

    private func showAlert(_ message: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Kitaplık", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Tamam", style: .default))
        present(alert, animated: true, completion: nil)
    }

    // MARK: - Actions

    @objc private func modeChanged() {
        mode = segmented.selectedSegmentIndex == 0 ? .favorites : .continueWatching
        reloadData()
    }

    @objc private func clearTapped() {
        let title: String
        let message: String
        if mode == .continueWatching {
            title = "İzleme geçmişini temizle"
            message = "Tüm hesaplardaki yarım kalan izleme konumları silinsin mi?"
        } else if let id = selectedListID,
                  let list = Store.shared.favoriteList(id: id) {
            title = "\"\(list.name)\" listesini temizle"
            message = "Bu listedeki favoriler silinsin mi? Liste korunur."
        } else {
            title = "Favorileri temizle"
            message = "Tüm hesaplardaki favoriler silinsin mi? Favori listeleri korunur."
        }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Temizle", style: .destructive) { _ in
            if self.mode == .continueWatching {
                Store.shared.clearProgress()
            } else {
                Store.shared.clearFavorites(in: self.selectedListID)
            }
            self.reloadData()
        })
        present(alert, animated: true, completion: nil)
    }
}
