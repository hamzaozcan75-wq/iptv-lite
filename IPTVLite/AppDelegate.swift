import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        styleAppearance()

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = Theme.background
        window.rootViewController = MainTabBarController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        // Drop decoded thumbnails first; they are the largest reclaimable
        // blocks on the old 1 GB iPad.
        ImageLoader.shared.clear()
    }

    private func styleAppearance() {
        let navigation = UINavigationBar.appearance()
        navigation.isTranslucent = false
        navigation.barTintColor = Theme.panel
        navigation.tintColor = Theme.accent
        navigation.titleTextAttributes = [
            .foregroundColor: Theme.text,
            .font: Theme.font(17, weight: .semibold)
        ]
        if #available(iOS 11.0, *) {
            navigation.largeTitleTextAttributes = [
                .foregroundColor: Theme.text,
                .font: Theme.font(30, weight: .bold)
            ]
        }

        let toolbar = UIToolbar.appearance()
        toolbar.isTranslucent = false
        toolbar.barTintColor = Theme.panel
        toolbar.tintColor = Theme.accent

        let segmented = UISegmentedControl.appearance()
        segmented.tintColor = Theme.accent

        let search = UISearchBar.appearance()
        search.barTintColor = Theme.panel
        search.tintColor = Theme.accent
    }
}
