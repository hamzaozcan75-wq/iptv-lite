import UIKit

final class MediaCell: UITableViewCell {
    static let reuseID = "MediaCell"

    private let logoView = UIImageView()
    private let fallbackLabel = makeLabel("", size: 18, weight: .bold, color: Theme.textFaint)
    private let nameLabel = makeLabel("", size: 15, weight: .semibold)
    private let subtitleLabel = makeLabel("", size: 11, color: Theme.textSecondary)
    private let progressLabel = makeLabel("", size: 10, color: Theme.accent)
    private let favoriteLabel = makeLabel("★", size: 13, weight: .semibold, color: Theme.accent)
    private var imageToken = UUID()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.background
        let selected = UIView()
        selected.backgroundColor = Theme.accentSoft
        selectedBackgroundView = selected

        logoView.backgroundColor = Theme.panelRaised
        logoView.layer.cornerRadius = 9
        logoView.clipsToBounds = true
        logoView.contentMode = .scaleAspectFit
        logoView.translatesAutoresizingMaskIntoConstraints = false
        fallbackLabel.textAlignment = .center
        fallbackLabel.translatesAutoresizingMaskIntoConstraints = false
        logoView.addSubview(fallbackLabel)

        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        progressLabel.translatesAutoresizingMaskIntoConstraints = false
        favoriteLabel.translatesAutoresizingMaskIntoConstraints = false
        favoriteLabel.isHidden = true

        contentView.addSubview(logoView)
        contentView.addSubview(nameLabel)
        contentView.addSubview(subtitleLabel)
        contentView.addSubview(progressLabel)
        contentView.addSubview(favoriteLabel)

        NSLayoutConstraint.activate([
            logoView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            logoView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            logoView.widthAnchor.constraint(equalToConstant: 46),
            logoView.heightAnchor.constraint(equalToConstant: 46),

            fallbackLabel.centerXAnchor.constraint(equalTo: logoView.centerXAnchor),
            fallbackLabel.centerYAnchor.constraint(equalTo: logoView.centerYAnchor),

            nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            nameLabel.leadingAnchor.constraint(equalTo: logoView.trailingAnchor, constant: 11),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: favoriteLabel.leadingAnchor, constant: -8),

            subtitleLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
            subtitleLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -34),

            progressLabel.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 2),
            progressLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            progressLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -34),

            favoriteLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            favoriteLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageToken = UUID()
        logoView.image = nil
        fallbackLabel.text = ""
        progressLabel.text = ""
        favoriteLabel.isHidden = true
        accessoryType = .none
    }

    func configure(item: MediaItem,
                   favorite: Bool = false,
                   progress: WatchProgress? = nil,
                   showsDisclosure: Bool = false) {
        let token = UUID()
        imageToken = token

        nameLabel.text = item.name
        subtitleLabel.text = item.displaySubtitle
        if item.kind == .live {
            subtitleLabel.textColor = Theme.live
        } else {
            subtitleLabel.textColor = Theme.textSecondary
        }

        if let progress = progress, progress.duration > 0 {
            let remaining = max(0, progress.duration - progress.seconds)
            progressLabel.text = "Kaldığınız yer \(MediaCell.time(progress.seconds)) · \(MediaCell.time(remaining)) kaldı"
            progressLabel.isHidden = false
        } else if let progress = progress, progress.seconds > 0 {
            progressLabel.text = "Kaldığınız yer \(MediaCell.time(progress.seconds))"
            progressLabel.isHidden = false
        } else {
            progressLabel.text = ""
            progressLabel.isHidden = true
        }

        favoriteLabel.isHidden = !favorite
        accessoryType = showsDisclosure || item.isSeriesIndex ? .disclosureIndicator : .none

        fallbackLabel.text = item.kind.symbol
        fallbackLabel.isHidden = false
        logoView.image = nil
        logoView.backgroundColor = item.kind == .live ? Theme.accentSoft : Theme.panelRaised
        if let logo = item.logo, !logo.isEmpty {
            ImageLoader.shared.load(logo) { [weak self] image in
                guard let self = self, self.imageToken == token, let image = image else { return }
                self.logoView.image = image
                self.fallbackLabel.isHidden = true
            }
        }
    }

    private static func time(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "0:00" }
        let total = Int(value.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
