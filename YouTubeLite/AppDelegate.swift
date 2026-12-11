import UIKit
import AVFoundation

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        
        // Audio session configuration for background playback
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Audio session error: \(error)")
        }
        
        // Window setup
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.backgroundColor = .black
        
        let mainVC = YouTubePlayerViewController()
        let navController = UINavigationController(rootViewController: mainVC)
        navController.navigationBar.barStyle = .black
        navController.navigationBar.isTranslucent = false
        navController.navigationBar.barTintColor = UIColor(white: 0.1, alpha: 1.0)
        navController.navigationBar.tintColor = UIColor(red: 1.0, green: 0.0, blue: 0.0, alpha: 1.0)
        
        window?.rootViewController = navController
        window?.makeKeyAndVisible()
        
        return true
    }

    func applicationWillResignActive(_ application: UIApplication) {
        // Pause if needed
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        // Keep audio playing
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        // Resume if needed
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Audio session reactivation error: \(error)")
        }
    }
}
