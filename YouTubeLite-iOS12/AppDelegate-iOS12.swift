import UIKit
import AVFoundation

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        
        // iOS 12 Specific: Aggressive audio configuration
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, 
                                mode: .moviePlayback, 
                                options: [.duckOthers, .defaultToSpeaker])
        try? session.setActive(true, options: .notifyOthersOnDeactivation)
        
        // iOS 12 Network Configuration
        let sessionConfig = URLSessionConfiguration.default
        sessionConfig.timeoutIntervalForRequest = 25
        sessionConfig.timeoutIntervalForResource = 300
        sessionConfig.requestCachePolicy = .returnCacheDataElseLoad
        sessionConfig.httpMaximumConnectionsPerHost = 4  // iOS 12: Conservative
        sessionConfig.waitsForConnectivity = true
        
        URLSession.shared.configuration.requestCachePolicy = .returnCacheDataElseLoad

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
        
        // iOS 12 Memory Warning Handling
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMemoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil)
        
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        // iOS 12: Maintain audio session for background playback
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true, options: .notifyOthersOnDeactivation)
    }
    
    func applicationWillEnterForeground(_ application: UIApplication) {
        // iOS 12: Restore audio session
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
    }
    
    func applicationDidBecomeActive(_ application: UIApplication) {
        // iOS 12: Ensure audio continues
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
    }
    
    @objc private func handleMemoryWarning() {
        // iOS 12: Aggressive memory management
        URLCache.shared.removeAllCachedResponses()
        if let cookies = HTTPCookieStorage.shared.cookies {
            for cookie in cookies {
                HTTPCookieStorage.shared.deleteCookie(cookie)
            }
        }
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}
