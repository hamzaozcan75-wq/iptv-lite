import UIKit

final class MainTabBarController: UITabBarController, UITabBarControllerDelegate {
    let accountsController = AccountsViewController()
    let libraryController = LibraryViewController(mode: .favorites)
    let youtubeController = YouTubeViewController()

    private(set) var accountsNavigation: UINavigationController!
    private(set) var libraryNavigation: UINavigationController!
    private(set) var youtubeNavigation: UINavigationController!
    private var lastSelectedIndex = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        accountsNavigation = navigationController(root: accountsController,
                                                  title: "Hesaplar",
                                                  icon: TabIcons.accounts())
        libraryNavigation = navigationController(root: libraryController,
                                                 title: "Kitaplık",
                                                 icon: TabIcons.star())
        youtubeNavigation = navigationController(root: youtubeController,
                                                 title: "YouTube",
                                                 icon: TabIcons.play())

        viewControllers = [accountsNavigation, libraryNavigation, youtubeNavigation]
        selectedIndex = 0
        delegate = self

        tabBar.isTranslucent = false
        tabBar.barTintColor = Theme.panel
        tabBar.tintColor = Theme.accent
        if #available(iOS 10.0, *) {
            tabBar.unselectedItemTintColor = Theme.textFaint
        }
        tabBar.items?.forEach { item in
            item.setTitleTextAttributes([.font: Theme.font(10, weight: .medium),
                                         .foregroundColor: Theme.textFaint], for: .normal)
            item.setTitleTextAttributes([.font: Theme.font(10, weight: .semibold),
                                         .foregroundColor: Theme.accent], for: .selected)
        }

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(storeChanged),
                                               name: .accountsChanged,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(storeChanged),
                                               name: .libraryChanged,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(iptvPlaybackStarted),
                                               name: .iptvPlaybackStarted,
                                               object: nil)

        storeChanged()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func navigationController(root: UIViewController,
                                      title: String,
                                      icon: UIImage) -> UINavigationController {
        root.tabBarItem = UITabBarItem(title: title, image: icon, selectedImage: icon)
        let navigation = UINavigationController(rootViewController: root)
        navigation.navigationBar.barTintColor = Theme.panel
        navigation.navigationBar.tintColor = Theme.accent
        navigation.navigationBar.titleTextAttributes = [.foregroundColor: Theme.text]
        navigation.navigationBar.isTranslucent = false
        return navigation
    }

    func showLibrary(mode: LibraryViewController.Mode) {
        NotificationCenter.default.post(name: .pausePlayback, object: nil)
        libraryController.setMode(mode)
        libraryNavigation.popToRootViewController(animated: false)
        lastSelectedIndex = 1
        selectedIndex = 1
    }

    func tabBarController(_ tabBarController: UITabBarController,
                          didSelect viewController: UIViewController) {
        guard selectedIndex != lastSelectedIndex else { return }
        lastSelectedIndex = selectedIndex
        // Leaving an IPTV tab stops its stream. YouTube is intentionally not
        // paused here: it keeps playing in the background until an IPTV
        // stream or a new YouTube video starts.
        NotificationCenter.default.post(name: .pausePlayback, object: nil)
    }

    @objc private func iptvPlaybackStarted() {
        // One player at a time: an IPTV stream starting must silence YouTube,
        // even when it was playing in the background.
        youtubeController.pausePlayback()
    }

    @objc private func storeChanged() {
        let favorites = Store.shared.favorites.count
        let libraryItem = tabBar.items?[1]
        libraryItem?.badgeValue = favorites > 0 ? "\(favorites)" : nil
        libraryItem?.badgeColor = Theme.accent
    }
}

enum TabIcons {
    static func accounts() -> UIImage {
        return draw(size: CGSize(width: 26, height: 26)) { context in
            context.setStrokeColor(UIColor.black.cgColor)
            context.setLineWidth(1.7)
            context.strokeEllipse(in: CGRect(x: 8.5, y: 3.5, width: 9, height: 9))
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 4.5, y: 22))
            path.addCurve(to: CGPoint(x: 21.5, y: 22),
                          controlPoint1: CGPoint(x: 5, y: 14.5),
                          controlPoint2: CGPoint(x: 21, y: 14.5))
            context.addPath(path.cgPath)
            context.strokePath()
        }
    }

    static func star() -> UIImage {
        return draw(size: CGSize(width: 26, height: 26)) { context in
            let center = CGPoint(x: 13, y: 13)
            let outer: CGFloat = 10.5
            let inner: CGFloat = 4.6
            let path = UIBezierPath()
            for index in 0..<10 {
                let radius = index % 2 == 0 ? outer : inner
                let angle = -CGFloat.pi / 2 + CGFloat(index) * CGFloat.pi / 5
                let point = CGPoint(x: center.x + cos(angle) * radius,
                                    y: center.y + sin(angle) * radius)
                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
            path.close()
            context.setStrokeColor(UIColor.black.cgColor)
            context.setLineWidth(1.6)
            context.addPath(path.cgPath)
            context.strokePath()
        }
    }

    static func play() -> UIImage {
        return draw(size: CGSize(width: 26, height: 26)) { context in
            context.setStrokeColor(UIColor.black.cgColor)
            context.setLineWidth(1.6)
            let rect = CGRect(x: 2.5, y: 5.5, width: 21, height: 15)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 4)
            context.addPath(path.cgPath)
            context.strokePath()

            let triangle = UIBezierPath()
            triangle.move(to: CGPoint(x: 11, y: 9))
            triangle.addLine(to: CGPoint(x: 17.5, y: 13))
            triangle.addLine(to: CGPoint(x: 11, y: 17))
            triangle.close()
            context.setFillColor(UIColor.black.cgColor)
            context.addPath(triangle.cgPath)
            context.fillPath()
        }
    }

    private static func draw(size: CGSize, actions: (CGContext) -> Void) -> UIImage {
        UIGraphicsBeginImageContextWithOptions(size, false, 0)
        guard let context = UIGraphicsGetCurrentContext() else {
            UIGraphicsEndImageContext()
            return UIImage()
        }
        actions(context)
        let image = UIGraphicsGetImageFromCurrentImageContext() ?? UIImage()
        UIGraphicsEndImageContext()
        return image.withRenderingMode(.alwaysTemplate)
    }
}
