// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import AppIntents
import Darwin
import SwiftUI
import UIKit

final class AppOrientationDelegate: NSObject, UIApplicationDelegate {
    static var orientationMask: UIInterfaceOrientationMask = .allButUpsideDown

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientationMask
    }
}

@MainActor
enum OrientationController {
    static func lockLandscape() {
        AppOrientationDelegate.orientationMask = .landscape
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            if !windowScene.interfaceOrientation.isLandscape {
                let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: .landscapeRight)
                windowScene.requestGeometryUpdate(prefs) { _ in }
            }
        }
    }

    static func unlockToDefault() {
        AppOrientationDelegate.orientationMask = .allButUpsideDown
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            if windowScene.interfaceOrientation.isLandscape {
                let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: .portrait)
                windowScene.requestGeometryUpdate(prefs) { _ in }
            }
        }
    }
}

struct OpenNinebotDashIntent: AppIntent {
    static var title: LocalizedStringResource = "打开 NinebotDash"
    static var description = IntentDescription("打开 NinebotDash，配合系统「快捷指令」实现上车自动拉起 App。")
    static var openAppWhenRun: Bool = true
#if compiler(>=6.2)
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes = .foreground(.immediate)
#endif

    func perform() async throws -> some IntentResult {
        // Shortcuts brings the app to foreground; DashboardController owns Wi-Fi/BLE auto-cast.
        .result()
    }
}

@main
struct NinebotDashApp: App {
    @UIApplicationDelegateAdaptor(AppOrientationDelegate.self) private var appDelegate

    init() {
        // Prevent sudden process termination if a dashboard/HTTP peer resets a socket mid-write.
        signal(SIGPIPE, SIG_IGN)
        UpdateNotificationManager.shared.install()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
#endif
