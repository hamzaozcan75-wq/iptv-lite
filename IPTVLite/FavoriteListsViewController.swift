import UIKit

/// Manages the named favorite lists. The screen is pushed from the library;
/// tapping a row selects that list and returns to the favorites table.
final class FavoriteListsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private var selectedListID: UUID?
    private var lists: [FavoriteList] = []

    var onSelect: ((UUID?) -> Void)?

    init(selectedListID: UUID?) {
        self.selectedListID = selectedListID
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "Favori Listeleri"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add,
                                                            target: self,
                                                            action: #selector(addTapped))

        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = Theme.background
        table.separatorColor = Theme.border
        table.rowHeight = 58
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        view.addSubview(table)

        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])

        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }

    private func reload() {
        lists = Store.shared.favoriteLists
        if let id = selectedListID, !lists.contains(where: { $0.id == id }) {
            selectedListID = nil
        }
        table.reloadData()
    }

    private func favoriteCount(_ id: UUID?) -> Int {
        return Store.shared.favoriteCount(in: id)
    }

    // MARK: - Table

    func numberOfSections(in tableView: UITableView) -> Int {
        return 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? 1 : lists.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 ? "GÖRÜNÜM" : "LİSTELER"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        return "Yeni favoriler, Kitaplık ekranında seçili olan listeye eklenir. Bir favoriyi başka bir listeye taşımak için Kitaplık'ta satırı sola kaydırın."
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "FavoriteListCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "FavoriteListCell")
        cell.backgroundColor = Theme.background
        cell.textLabel?.textColor = Theme.text
        cell.textLabel?.font = Theme.font(15, weight: .medium)
        cell.detailTextLabel?.textColor = Theme.textSecondary
        cell.detailTextLabel?.font = Theme.font(11)
        cell.tintColor = Theme.accent

        let selected = UIView()
        selected.backgroundColor = Theme.accentSoft
        cell.selectedBackgroundView = selected

        if indexPath.section == 0 {
            cell.textLabel?.text = "Tüm listeler"
            cell.detailTextLabel?.text = "\(favoriteCount(nil)) favori"
            cell.accessoryType = selectedListID == nil ? .checkmark : .none
        } else {
            let list = lists[indexPath.row]
            cell.textLabel?.text = list.name
            cell.detailTextLabel?.text = "\(favoriteCount(list.id)) favori"
            cell.accessoryType = list.id == selectedListID ? .checkmark : .none
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let id: UUID?
        if indexPath.section == 0 {
            id = nil
        } else {
            id = lists[indexPath.row].id
        }
        selectedListID = id
        Store.shared.setActiveFavoriteList(id)
        onSelect?(id)
        table.reloadData()
        navigationController?.popViewController(animated: true)
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let header = view as? UITableViewHeaderFooterView else { return }
        header.contentView.backgroundColor = Theme.panel
        header.textLabel?.textColor = Theme.textFaint
        header.textLabel?.font = Theme.font(10, weight: .semibold)
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 1 else { return nil }
        let list = lists[indexPath.row]

        let rename = UIContextualAction(style: .normal, title: "Adlandır") { [weak self] _, _, done in
            done(true)
            self?.promptRename(list)
        }
        rename.backgroundColor = Theme.accent

        guard lists.count > 1 else {
            return UISwipeActionsConfiguration(actions: [rename])
        }

        let delete = UIContextualAction(style: .destructive, title: "Sil") { [weak self] _, _, done in
            done(true)
            self?.confirmDelete(list)
        }
        return UISwipeActionsConfiguration(actions: [delete, rename])
    }

    // MARK: - Actions

    @objc private func addTapped() {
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
                self.selectedListID = list.id
                Store.shared.setActiveFavoriteList(list.id)
                self.onSelect?(list.id)
                self.reload()
            } else {
                self.showAlert("Liste oluşturulamadı. Ad boş veya aynı adlı bir liste var.")
            }
        })
        present(alert, animated: true, completion: nil)
    }

    private func promptRename(_ list: FavoriteList) {
        let alert = UIAlertController(title: "Listeyi yeniden adlandır",
                                      message: nil,
                                      preferredStyle: .alert)
        alert.addTextField { field in
            field.text = list.name
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Kaydet", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let name = alert?.textFields?.first?.text else { return }
            if Store.shared.renameFavoriteList(id: list.id, to: name) {
                self.reload()
            } else {
                self.showAlert("Ad boş veya aynı adlı bir liste var.")
            }
        })
        present(alert, animated: true, completion: nil)
    }

    private func confirmDelete(_ list: FavoriteList) {
        let count = Store.shared.favoriteCount(in: list.id)
        let alert = UIAlertController(title: "\"\(list.name)\" listesini sil",
                                      message: "Bu listedeki \(count) favori de silinecek.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Sil", style: .destructive) { [weak self] _ in
            Store.shared.deleteFavoriteList(id: list.id)
            if self?.selectedListID == list.id {
                self?.selectedListID = nil
                self?.onSelect?(nil)
            }
            self?.reload()
        })
        present(alert, animated: true, completion: nil)
    }

    private func showAlert(_ message: String) {
        let alert = UIAlertController(title: "Favori Listeleri", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Tamam", style: .default))
        present(alert, animated: true, completion: nil)
    }
}
