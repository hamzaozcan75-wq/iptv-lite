import UIKit
import AVFoundation

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Aggressive audio session for stability and network resilience
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, 
                                mode: .moviePlayback, 
                                options: [.duckOthers, .defaultToSpeaker])
        try? session.setActive(true, options: .notifyOthersOnDeactivation)
        
        // Network resilience: configure URLSession
        let sessionConfig = URLSessionConfiguration.default
        sessionConfig.timeoutIntervalForRequest = 30
        sessionConfig.timeoutIntervalForResource = 300
        sessionConfig.requestCachePolicy = .returnCacheDataElseLoad
        sessionConfig.httpMaximumConnectionsPerHost = 6
        sessionConfig.waitsForConnectivity = true
        
        // WebKit configuration for better streaming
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
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        // Keep audio session active for background playback
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true, options: .notifyOthersOnDeactivation)
    }
    
    func applicationWillEnterForeground(_ application: UIApplication) {
        // Maintain audio session
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
    }
    
    func applicationDidBecomeActive(_ application: UIApplication) {
        // Ensure audio continues
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
    }
}
