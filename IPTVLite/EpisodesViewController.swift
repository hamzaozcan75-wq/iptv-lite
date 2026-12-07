import UIKit

final class EpisodesViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private struct Season {
        let number: Int
        let items: [MediaItem]
    }

    private let account: Account
    private let series: MediaItem
    private let playerPane = PlayerPane()
    private let table = UITableView(frame: .zero, style: .plain)
    private let loadingView = UIView()
    private let loadingSpinner = UIActivityIndicatorView(style: .whiteLarge)
    private let loadingLabel = makeLabel("Bölümler yükleniyor…", size: 13, color: Theme.textSecondary)

    private var seasons: [Season] = []
    private var loadToken = UUID()

    init(account: Account, series: MediaItem) {
        self.account = account
        self.series = series
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = series.name
        navigationItem.prompt = "\(series.categoryName) · \(account.name)"
        updateFavoriteButton()

        playerPane.translatesAutoresizingMaskIntoConstraints = false
        playerPane.onFavoriteChanged = { [weak self] in
            self?.table.reloadData()
            self?.updateFavoriteButton()
        }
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

        setupLoading()
        NSLayoutConstraint.activate([
            playerPane.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            playerPane.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            playerPane.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            playerPane.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: 0.40),

            table.topAnchor.constraint(equalTo: playerPane.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])

        playerPane.install(in: self)
        loadEpisodes()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || navigationController?.isBeingDismissed == true {
            playerPane.stop()
        }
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
            loadingSpinner.centerYAnchor.constraint(equalTo: loadingView.centerYAnchor, constant: -12),

            loadingLabel.topAnchor.constraint(equalTo: loadingSpinner.bottomAnchor, constant: 10),
            loadingLabel.centerXAnchor.constraint(equalTo: loadingView.centerXAnchor)
        ])
    }

    // MARK: - Load

    private func loadEpisodes() {
        let xtreamAccount: Account
        if account.mode == .xtream {
            xtreamAccount = account
        } else if let derived = account.xtreamEquivalent, series.seriesID != nil {
            // M3U account backed by an Xtream panel: the series list came
            // from player_api.php, so episodes can be loaded from it too.
            xtreamAccount = derived
        } else {
            showEmpty(title: "Bölüm bilgisi yok",
                      hint: "Bu dizi M3U listesinden geldiği için bölümleri ayrıca yüklenemiyor.",
                      retry: false)
            return
        }

        let token = UUID()
        loadToken = token
        loadingView.isHidden = false
        loadingSpinner.startAnimating()
        table.backgroundView = nil

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let result: Result<[MediaItem], Error>
            do {
                let catalog = try XtreamAPI(account: xtreamAccount).loadEpisodes(series: self.series)
                result = .success(catalog.items)
            } catch {
                result = .failure(error)
            }

            DispatchQueue.main.async {
                guard token == self.loadToken else { return }
                self.loadingView.isHidden = true
                self.loadingSpinner.stopAnimating()
                switch result {
                case .failure(let error):
                    self.showEmpty(title: "Bölümler yüklenemedi",
                                   hint: error.localizedDescription,
                                   retry: true)
                case .success(let items):
                    self.makeSeasons(items)
                    if items.isEmpty {
                        self.showEmpty(title: "Bölüm bulunamadı",
                                       hint: "Sağlayıcı bu dizi için bölüm bilgisi göndermedi.",
                                       retry: true)
                    } else {
                        self.table.backgroundView = nil
                        self.table.reloadData()
                    }
                }
            }
        }
    }

    private func makeSeasons(_ items: [MediaItem]) {
        var order: [Int] = []
        var groups: [Int: [MediaItem]] = [:]
        for item in items {
            let number = item.season ?? 1
            if groups[number] == nil {
                order.append(number)
            }
            groups[number, default: []].append(item)
        }
        seasons = order.map { number in
            Season(number: number, items: groups[number] ?? [])
        }
    }

    private func showEmpty(title: String, hint: String, retry: Bool) {
        seasons = []
        table.reloadData()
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
        table.backgroundView = container
    }

    @objc private func retryTapped() {
        loadEpisodes()
    }

    // MARK: - Table

    func numberOfSections(in tableView: UITableView) -> Int {
        return seasons.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return seasons[section].items.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return "Sezon \(seasons[section].number)"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: MediaCell.reuseID,
                                                 for: indexPath) as! MediaCell
        let item = seasons[indexPath.section].items[indexPath.row]
        var display = item
        if let range = item.name.range(of: " · ") {
            display.name = String(item.name[range.upperBound...])
        }
        cell.configure(item: display,
                       favorite: Store.shared.isFavorite(item),
                       progress: Store.shared.progress[item.key],
                       showsDisclosure: false)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = seasons[indexPath.section].items[indexPath.row]
        let resume = Store.shared.progress(for: item)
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

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let item = seasons[indexPath.section].items[indexPath.row]
        let favorite = Store.shared.isFavorite(item)
        let action = UIContextualAction(style: favorite ? .destructive : .normal,
                                        title: favorite ? "Çıkar" : "Favori") { _, _, done in
            Store.shared.toggleFavorite(item)
            self.table.reloadData()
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

    // MARK: - Favorites

    private func updateFavoriteButton() {
        let favorite = Store.shared.isFavorite(series)
        let item = UIBarButtonItem(title: favorite ? "★" : "☆",
                                   style: .plain,
                                   target: self,
                                   action: #selector(toggleSeriesFavorite))
        item.tintColor = favorite ? Theme.accent : Theme.textSecondary
        navigationItem.rightBarButtonItem = item
    }

    @objc private func toggleSeriesFavorite() {
        Store.shared.toggleFavorite(series)
        updateFavoriteButton()
        table.reloadData()
    }
}
