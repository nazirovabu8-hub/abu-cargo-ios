import FirebaseCore
import GoogleSignIn
import SwiftUI

enum FirebaseBootstrap {
    /// Unit tests run inside the app without GoogleService-Info.plist: Firebase stays off.
    static let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    static func configure() {
        guard !isUnitTest else { return }
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
    }
}

@main
struct AbuCargoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var lang = Lang.shared
    @StateObject private var session: Session
    @StateObject private var store = ClientStore()

    init() {
        FirebaseBootstrap.configure()
        _session = StateObject(wrappedValue: Session())
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if FirebaseBootstrap.isUnitTest { Color.clear } else { RootView() }
            }
                // re-draw all texts when the language changes (data and the open tab stay)
                .id(lang.code)
                .environmentObject(lang)
                .environmentObject(session)
                .environmentObject(store)
                .tint(Brand.blue)
                .onOpenURL { GIDSignIn.sharedInstance.handle($0) }
        }
    }
}
