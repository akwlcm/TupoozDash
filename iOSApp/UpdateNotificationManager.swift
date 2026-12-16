// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import Foundation
import UIKit
import UserNotifications

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// Posts a lightweight local system notification when a newer GitHub release is detected,
/// and opens the pinned GitHub Releases page in Safari when tapped (never auto-downloads).
final class UpdateNotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = UpdateNotificationManager()

    private let lock = NSLock()
    private var lastNotifiedTag: String?

    private override init() {
        super.init()
    }

    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    func postUpdateNotification(
        currentVersion: String,
        release: AppReleaseInfo,
        force: Bool = false
    ) {
        let shouldPost: Bool = lock.withLock {
            if !force && lastNotifiedTag == release.tagName {
                return false
            }
            lastNotifiedTag = release.tagName
            return true
        }
        guard shouldPost else { return }

        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                self.scheduleLocalNotification(currentVersion: currentVersion, release: release)
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted {
                        self.scheduleLocalNotification(currentVersion: currentVersion, release: release)
                    }
                }
            default:
                break
            }
        }
    }

    private func scheduleLocalNotification(currentVersion: String, release: AppReleaseInfo) {
        let content = UNMutableNotificationContent()
        content.title = "发现新版本 NinebotDash \(release.tagName)"
        content.body = "当前版本 v\(currentVersion)，点击前往 GitHub 页面下载更新（不自动下载）"
        content.sound = .default
        content.userInfo = [
            "releaseURL": AppUpdateChecker.sanitizedReleaseURL(release.releaseURL),
            "tagName": release.tagName
        ]

        let request = UNNotificationRequest(
            identifier: "ninebotdash.update.\(release.tagName)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    // Show notification banner even while the app is open in the foreground.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    // Open the pinned GitHub Releases page when the user taps the update notification.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let rawURL = response.notification.request.content.userInfo["releaseURL"] as? String
        let safeURLString = AppUpdateChecker.sanitizedReleaseURL(rawURL)
        if let url = URL(string: safeURLString) {
            DispatchQueue.main.async {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }
        completionHandler()
    }
}
#endif
