import UIKit
import AVFoundation

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Set the category once. The player activates the session when the
        // first video starts, so launching the app does not stop music that
        // the user is already listening to in another app.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])

        window = UIWindow(frame: UIScreen.main.bounds)
        window?.backgroundColor = .black

        let mainVC = YouTubePlayerViewController()
        let navController = UINavigationController(rootViewController: mainVC)
        navController.navigationBar.barStyle = .black
        navController.navigationBar.isTranslucent = false
        navController.navigationBar.barTintColor = UIColor(white: 0.07, alpha: 1.0)
        navController.navigationBar.tintColor = UIColor(red: 1.0, green: 0.22, blue: 0.22, alpha: 1.0)
        navController.navigationBar.titleTextAttributes = [.foregroundColor: UIColor.white]

        window?.rootViewController = navController
        window?.makeKeyAndVisible()
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        // The YouTube web player keeps running because the app declares the
        // audio background mode. The view controller re-activates the audio
        // session and resumes media that WebKit paused by itself.
    }
}
