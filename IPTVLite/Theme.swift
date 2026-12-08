import UIKit

enum Theme {
    static let background = UIColor(red: 0.043, green: 0.051, blue: 0.070, alpha: 1.0)
    static let panel = UIColor(red: 0.070, green: 0.082, blue: 0.110, alpha: 1.0)
    static let panelRaised = UIColor(red: 0.098, green: 0.114, blue: 0.149, alpha: 1.0)
    static let field = UIColor(red: 0.122, green: 0.141, blue: 0.180, alpha: 1.0)
    static let border = UIColor(white: 1.0, alpha: 0.075)
    static let accent = UIColor(red: 0.318, green: 0.686, blue: 1.0, alpha: 1.0)
    static let accentSoft = UIColor(red: 0.318, green: 0.686, blue: 1.0, alpha: 0.18)
    static let violet = UIColor(red: 0.580, green: 0.470, blue: 1.0, alpha: 1.0)
    static let text = UIColor(white: 0.96, alpha: 1.0)
    static let textSecondary = UIColor(red: 0.650, green: 0.690, blue: 0.760, alpha: 1.0)
    static let textFaint = UIColor(red: 0.540, green: 0.580, blue: 0.650, alpha: 1.0)
    static let live = UIColor(red: 1.0, green: 0.320, blue: 0.380, alpha: 1.0)
    static let danger = UIColor(red: 1.0, green: 0.360, blue: 0.400, alpha: 1.0)
    static let success = UIColor(red: 0.320, green: 0.850, blue: 0.560, alpha: 1.0)

    static func font(_ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        return UIFont.systemFont(ofSize: size, weight: weight)
    }

    static func placeholder(_ text: String) -> NSAttributedString {
        return NSAttributedString(string: text, attributes: [
            .foregroundColor: Theme.textFaint,
            .font: Theme.font(15)
        ])
    }
}

extension UIView {
    func pinEdges(to other: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -insets.right),
            topAnchor.constraint(equalTo: other.topAnchor, constant: insets.top),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -insets.bottom)
        ])
    }

    func addBorder(_ color: UIColor = Theme.border, width: CGFloat = 1.0) {
        layer.borderColor = color.cgColor
        layer.borderWidth = width
    }
}

func makeLabel(_ text: String,
               size: CGFloat,
               weight: UIFont.Weight = .regular,
               color: UIColor = Theme.text) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = Theme.font(size, weight: weight)
    label.textColor = color
    label.numberOfLines = 1
    return label
}

final class BadgeLabel: UILabel {
    var insets = UIEdgeInsets(top: 3, left: 7, bottom: 3, right: 7)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right,
                      height: size.height + insets.top + insets.bottom)
    }
}

extension Notification.Name {
    static let accountsChanged = Notification.Name("IPTVLite.accountsChanged")
    static let libraryChanged = Notification.Name("IPTVLite.libraryChanged")
    static let pausePlayback = Notification.Name("IPTVLite.pausePlayback")
    /// Posted when an IPTV stream starts or resumes. YouTube listens for the
    /// opposite direction (its own play event pauses IPTV), so at most one
    /// player is ever audible.
    static let iptvPlaybackStarted = Notification.Name("IPTVLite.iptvPlaybackStarted")
}
