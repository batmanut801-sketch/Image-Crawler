//
//  CrawlNotificationStore.swift
//  Image Crawler
//
//  The Notify when finished choice and the local notification posted when a
//  crawl ends while the app is in the background.
//

import Foundation
import Combine
import UserNotifications
import UIKit

@MainActor
final class CrawlNotificationStore: ObservableObject {
    static let shared = CrawlNotificationStore()

    private static let storageKey = "imagecrawler.notifyOnFinish.v1"

    @Published var notifyOnFinish: Bool {
        didSet {
            UserDefaults.standard.set(notifyOnFinish, forKey: CrawlNotificationStore.storageKey)
            if notifyOnFinish {
                requestAuthorizationIfNeeded()
            }
        }
    }

    private init() {
        notifyOnFinish = UserDefaults.standard.bool(forKey: CrawlNotificationStore.storageKey)
    }

    nonisolated static func isEnabled() -> Bool {
        UserDefaults.standard.bool(forKey: storageKey)
    }

    private func requestAuthorizationIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }
}

enum CrawlFinishNotifier {
    /// Posts a notification about the finished crawl, only when the choice is
    /// on and the app is in the background.
    @MainActor
    static func notifyIfFinishedInBackground(sessionName: String, imagesSaved: Int) {
        guard CrawlNotificationStore.isEnabled() else { return }
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = "Crawl finished"
        let name = sessionName.isEmpty ? "Your session" : "“\(sessionName)”"
        content.body = "\(name) saved \(imagesSaved) \(imagesSaved == 1 ? "image" : "images")."
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
