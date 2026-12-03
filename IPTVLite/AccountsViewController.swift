import UIKit

final class AccountsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let header = AccountsHeaderView()
    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyView = UIView()
    private let emptyLabel = makeLabel("Henüz hesap eklenmedi", size: 17, weight: .semibold)
    private let emptyHint = makeLabel("M3U listesi veya Xtream hesabı ekleyerek başlayın.",
                                      size: 13, color: Theme.textSecondary)
    private let emptyButton = UIButton(type: .system)

    private var accounts: [Account] {
        return Store.shared.accounts
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "IPTV Lite"

        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Hakkında",
                                                           style: .plain,
                                                           target: self,
                                                           action: #selector(aboutTapped))
        let addButton = UIBarButtonItem(barButtonSystemItem: .add,
                                        target: self,
                                        action: #selector(addTapped))
        navigationItem.rightBarButtonItems = [addButton, editButtonItem]

        setupHeader()
        setupTable()
        setupEmpty()
        layout()

        header.favoritesTile.addTarget(self, action: #selector(openFavorites), for: .touchUpInside)
        header.continueTile.addTarget(self, action: #selector(openContinue), for: .touchUpInside)

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(storeChanged),
                                               name: .accountsChanged,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(storeChanged),
                                               name: .libraryChanged,
                                               object: nil)

        refresh()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    // MARK: - Layout

    private func setupHeader() {
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)
    }

    private func setupTable() {
        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = Theme.background
        table.separatorColor = Theme.border
        table.separatorInset = UIEdgeInsets(top: 0, left: 74, bottom: 0, right: 16)
        table.rowHeight = 82
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.register(AccountCell.self, forCellReuseIdentifier: AccountCell.reuseID)
        table.allowsSelectionDuringEditing = false
        view.addSubview(table)
    }

    private func setupEmpty() {
        emptyView.translatesAutoresizingMaskIntoConstraints = false
        emptyView.isHidden = true
        view.addSubview(emptyView)

        emptyLabel.textAlignment = .center
        emptyHint.textAlignment = .center
        emptyHint.numberOfLines = 0

        emptyButton.setTitle("Hesap Ekle", for: .normal)
        emptyButton.setTitleColor(Theme.background, for: .normal)
        emptyButton.titleLabel?.font = Theme.font(15, weight: .semibold)
        emptyButton.backgroundColor = Theme.accent
        emptyButton.layer.cornerRadius = 10
        emptyButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 18, bottom: 10, right: 18)
        emptyButton.addTarget(self, action: #selector(addTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [emptyLabel, emptyHint, emptyButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: emptyView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: emptyView.centerYAnchor, constant: -20),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: emptyView.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: emptyView.trailingAnchor, constant: -24)
        ])
    }

    private func layout() {
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 190),

            table.topAnchor.constraint(equalTo: header.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            emptyView.topAnchor.constraint(equalTo: header.bottomAnchor),
            emptyView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emptyView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emptyView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
    }

    private func refresh() {
        header.update(favorites: Store.shared.favorites.count,
                      continueCount: Store.shared.progress.count,
                      accountCount: accounts.count)
        emptyView.isHidden = !accounts.isEmpty
        table.isHidden = accounts.isEmpty
        table.reloadData()
    }

    @objc private func storeChanged() {
        refresh()
    }

    // MARK: - Actions

    @objc private func addTapped() {
        let editor = AccountEditorViewController(account: nil)
        presentEditor(editor)
    }

    private func presentEditor(_ editor: AccountEditorViewController) {
        let navigation = UINavigationController(rootViewController: editor)
        navigation.navigationBar.barTintColor = Theme.panel
        navigation.navigationBar.tintColor = Theme.accent
        navigation.navigationBar.titleTextAttributes = [.foregroundColor: Theme.text]
        navigation.navigationBar.isTranslucent = false
        navigation.modalPresentationStyle = .formSheet
        navigation.preferredContentSize = CGSize(width: 560, height: 680)
        present(navigation, animated: true, completion: nil)
    }

    @objc private func aboutTapped() {
        navigationController?.pushViewController(AboutViewController(), animated: true)
    }

    @objc private func openFavorites() {
        openLibrary(mode: .favorites)
    }

    @objc private func openContinue() {
        openLibrary(mode: .continueWatching)
    }

    private func openLibrary(mode: LibraryViewController.Mode) {
        if let main = tabBarController as? MainTabBarController {
            main.showLibrary(mode: mode)
            return
        }
        let library = LibraryViewController(mode: mode)
        navigationController?.pushViewController(library, animated: true)
    }

    private func selectAccount(_ account: Account) {
        var opened = account
        opened.lastOpened = Date()
        Store.shared.updateAccount(opened)
        navigationController?.pushViewController(CatalogViewController(account: opened), animated: true)
    }

    private func editAccount(_ account: Account) {
        presentEditor(AccountEditorViewController(account: account))
    }

    private func confirmDelete(_ account: Account, at indexPath: IndexPath) {
        let alert = UIAlertController(title: "Hesabı sil",
                                      message: "\"\(account.name)\" hesabı, favorileri ve izleme konumları silinsin mi?",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, completion: nil))
        alert.addAction(UIAlertAction(title: "Sil", style: .destructive) { _ in
            Store.shared.deleteAccount(account.id)
            self.refresh()
        })
        present(alert, animated: true, completion: nil)
    }

    // MARK: - Table

    func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return accounts.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: AccountCell.reuseID,
                                                 for: indexPath) as! AccountCell
        cell.configure(accounts[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        selectAccount(accounts[indexPath.row])
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return true
    }

    func tableView(_ tableView: UITableView,
                   commit editingStyle: UITableViewCell.EditingStyle,
                   forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        confirmDelete(accounts[indexPath.row], at: indexPath)
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        return true
    }

    func tableView(_ tableView: UITableView,
                   moveRowAt sourceIndexPath: IndexPath,
                   to destinationIndexPath: IndexPath) {
        Store.shared.moveAccount(from: sourceIndexPath.row, to: destinationIndexPath.row)
        tableView.reloadData()
    }

    func tableView(_ tableView: UITableView,
                   leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let account = accounts[indexPath.row]
        let edit = UIContextualAction(style: .normal, title: "Düzenle") { _, _, done in
            done(true)
            self.editAccount(account)
        }
        edit.backgroundColor = Theme.accent
        return UISwipeActionsConfiguration(actions: [edit])
    }

    func tableView(_ tableView: UITableView, didEndEditingRowAt indexPath: IndexPath?) {
        refresh()
    }
}

// MARK: - Header

private final class AccountsHeaderView: UIView {
    let favoritesTile = LibraryTile(title: "Favoriler", symbol: "★")
    let continueTile = LibraryTile(title: "Devam Et", symbol: "▶")
    private let titleLabel = makeLabel("Hesap kitaplığı", size: 24, weight: .bold)
    private let subtitleLabel = makeLabel("Tüm hesaplarınız tek ekranda", size: 12, color: Theme.textSecondary)
    private let sectionLabel = makeLabel("HESAPLAR", size: 11, weight: .semibold, color: Theme.textFaint)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.background

        let brand = makeLabel("IPTV LITE", size: 10, weight: .bold, color: Theme.accent)
        brand.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        sectionLabel.translatesAutoresizingMaskIntoConstraints = false
        favoritesTile.translatesAutoresizingMaskIntoConstraints = false
        continueTile.translatesAutoresizingMaskIntoConstraints = false

        addSubview(brand)
        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(favoritesTile)
        addSubview(continueTile)
        addSubview(sectionLabel)

        NSLayoutConstraint.activate([
            brand.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            brand.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),

            titleLabel.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 2),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -22),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),

            favoritesTile.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 14),
            favoritesTile.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            favoritesTile.heightAnchor.constraint(equalToConstant: 58),
            favoritesTile.trailingAnchor.constraint(equalTo: centerXAnchor, constant: -6),

            continueTile.topAnchor.constraint(equalTo: favoritesTile.topAnchor),
            continueTile.leadingAnchor.constraint(equalTo: centerXAnchor, constant: 6),
            continueTile.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
            continueTile.heightAnchor.constraint(equalTo: favoritesTile.heightAnchor),

            sectionLabel.topAnchor.constraint(equalTo: favoritesTile.bottomAnchor, constant: 18),
            sectionLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(favorites: Int, continueCount: Int, accountCount: Int) {
        favoritesTile.value = favorites
        continueTile.value = continueCount
        sectionLabel.text = "HESAPLAR · \(accountCount)"
    }
}

private final class LibraryTile: UIControl {
    private let symbolLabel = makeLabel("", size: 22, weight: .semibold, color: Theme.accent)
    private let titleLabel = makeLabel("", size: 12, weight: .medium, color: Theme.textSecondary)
    private let valueLabel = makeLabel("0", size: 21, weight: .bold)

    var value: Int = 0 {
        didSet { valueLabel.text = "\(value)" }
    }

    init(title: String, symbol: String) {
        super.init(frame: .zero)
        backgroundColor = Theme.panel
        layer.cornerRadius = 12
        addBorder()

        symbolLabel.text = symbol
        titleLabel.text = title

        let text = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        text.axis = .vertical
        text.spacing = 0
        text.translatesAutoresizingMaskIntoConstraints = false

        symbolLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(symbolLabel)
        addSubview(text)

        NSLayoutConstraint.activate([
            symbolLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            symbolLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            symbolLabel.widthAnchor.constraint(equalToConstant: 26),

            text.leadingAnchor.constraint(equalTo: symbolLabel.trailingAnchor, constant: 8),
            text.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            text.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            alpha = isHighlighted ? 0.65 : 1.0
        }
    }
}

// MARK: - Account cell

private final class AccountCell: UITableViewCell {
    static let reuseID = "AccountCell"

    private let icon = UILabel()
    private let nameLabel = makeLabel("", size: 16, weight: .semibold)
    private let hostLabel = makeLabel("", size: 11, color: Theme.textSecondary)
    private let statsLabel = makeLabel("", size: 11, color: Theme.textFaint)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.background
        selectionStyle = .default
        let selected = UIView()
        selected.backgroundColor = Theme.accentSoft
        selectedBackgroundView = selected
        accessoryType = .disclosureIndicator

        icon.textAlignment = .center
        icon.font = Theme.font(19, weight: .bold)
        icon.textColor = Theme.accent
        icon.backgroundColor = Theme.accentSoft
        icon.layer.cornerRadius = 12
        icon.clipsToBounds = true
        icon.translatesAutoresizingMaskIntoConstraints = false

        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        hostLabel.translatesAutoresizingMaskIntoConstraints = false
        statsLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(icon)
        contentView.addSubview(nameLabel)
        contentView.addSubview(hostLabel)
        contentView.addSubview(statsLabel)

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            icon.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 46),
            icon.heightAnchor.constraint(equalToConstant: 46),

            nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            nameLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -38),

            hostLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
            hostLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            hostLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),

            statsLabel.topAnchor.constraint(equalTo: hostLabel.bottomAnchor, constant: 3),
            statsLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            statsLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ account: Account) {
        let trimmed = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
        icon.text = trimmed.isEmpty ? "IP" : String(trimmed.prefix(1)).uppercased()
        nameLabel.text = account.name
        hostLabel.text = "\(account.mode.title) · \(account.displayHost)"
        statsLabel.text = account.statsText
    }
}
