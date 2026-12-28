import SwiftUI

@main struct StreamlineApp: App {
    @UIApplicationDelegateAdaptor(BackgroundDelegate.self) var appDelegate
    @StateObject private var library = MediaLibrary(activate:HomeFeedStore.activate)
    @StateObject private var downloads = DownloadStore.shared
    var body: some Scene {
        WindowGroup {
            RootView().id(library.scope).environmentObject(library).environmentObject(downloads)
                .preferredColorScheme(.dark).tint(Theme.accent)
        }
    }
}
enum Theme {
    static let background = Color.black
    static let surface = Color(white:0.10)
    static let accent = Color(red:0.04,green:0.61,blue:1)
    static let ink = Color.white
}
class BackgroundDelegate: NSObject, UIApplicationDelegate {
    static let defaultOrientationMask: UIInterfaceOrientationMask = UIDevice.current.userInterfaceIdiom == .phone ? .portrait : .allButUpsideDown
    // Set only while a player is open; otherwise a folded phone browses in portrait and an unfolded Duo turns freely.
    static var playerMask: UIInterfaceOrientationMask?
    static var orientationMask: UIInterfaceOrientationMask { playerMask ?? browsingMask(for:nil) }
    static func browsingMask(for window:UIWindow?) -> UIInterfaceOrientationMask {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return .allButUpsideDown }
        let size = (window?.windowScene ?? UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene}).first)?.coordinateSpace.bounds.size ?? .zero
        return PlayerOrientationPolicy.isLarge(size) ? .allButUpsideDown : .portrait
    }
    func application(_ application:UIApplication,supportedInterfaceOrientationsFor window:UIWindow?) -> UIInterfaceOrientationMask { Self.playerMask ?? Self.browsingMask(for:window) }

    func application(_ application:UIApplication,didFinishLaunchingWithOptions launchOptions:[UIApplication.LaunchOptionsKey:Any]? = nil) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--background-download-demo") {
            try? DownloadStore.shared.start(stream:MediaStream(name:"Public Blender trailer",url:"https://download.blender.org/peach/trailer/trailer_480p.mov"),title:"Background download verification",videoID:"background-download-test")
        }
        #endif
        return true
    }
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        DownloadStore.shared.backgroundCompletion = completionHandler
    }
}
