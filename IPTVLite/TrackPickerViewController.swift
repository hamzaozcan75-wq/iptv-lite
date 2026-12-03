import UIKit
import AVFoundation

final class TrackPickerViewController: UITableViewController {
    private struct Row {
        let title: String
        let selected: Bool
        let action: () -> Void
    }

    private struct Section {
        let title: String
        let rows: [Row]
    }

    private var sections: [Section] = []

    init(playerItem: AVPlayerItem,
         audioGroup: AVMediaSelectionGroup?,
         subtitleGroup: AVMediaSelectionGroup?) {
        super.init(style: .plain)

        var built: [Section] = []

        if let group = audioGroup {
            let current = playerItem.currentMediaSelection.selectedMediaOption(in: group)
            let rows = group.options.map { option in
                Row(title: option.displayName,
                    selected: current == option,
                    action: { playerItem.select(option, in: group) })
            }
            if !rows.isEmpty {
                built.append(Section(title: "Ses", rows: rows))
            }
        }

        if let group = subtitleGroup {
            let current = playerItem.currentMediaSelection.selectedMediaOption(in: group)
            var rows = group.options.map { option in
                Row(title: option.displayName,
                    selected: current == option,
                    action: { playerItem.select(option, in: group) })
            }
            rows.insert(Row(title: "Kapalı", selected: current == nil, action: {
                playerItem.select(nil, in: group)
            }), at: 0)
            built.append(Section(title: "Altyazı", rows: rows))
        }

        sections = built
        title = "Ses ve Altyazı"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.panel
        tableView.backgroundColor = Theme.panel
        tableView.separatorColor = Theme.border
        tableView.rowHeight = 48
        tableView.tableFooterView = UIView()
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done,
                                                            target: self,
                                                            action: #selector(close))
    }

    @objc private func close() {
        dismiss(animated: true, completion: nil)
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return sections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sections[section].rows.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return sections[section].title
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "TrackCell")
            ?? UITableViewCell(style: .default, reuseIdentifier: "TrackCell")
        let row = sections[indexPath.section].rows[indexPath.row]
        cell.textLabel?.text = row.title
        cell.textLabel?.textColor = Theme.text
        cell.textLabel?.font = Theme.font(15)
        cell.backgroundColor = Theme.panel
        cell.accessoryType = row.selected ? .checkmark : .none
        cell.tintColor = Theme.accent
        let selected = UIView()
        selected.backgroundColor = Theme.accentSoft
        cell.selectedBackgroundView = selected
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        sections[indexPath.section].rows[indexPath.row].action()
        dismiss(animated: true, completion: nil)
    }

    override func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.textColor = Theme.textSecondary
            header.textLabel?.font = Theme.font(11, weight: .semibold)
        }
    }
}
