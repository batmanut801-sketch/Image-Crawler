//
//  RecentlyDeletedRetentionStore.swift
//  Image Crawler
//
//  How long recently deleted images are kept. When a number of days is
//  chosen, opening the app removes deleted images older than that from every
//  session for good.
//

import Foundation
import Combine

@MainActor
final class RecentlyDeletedRetentionStore: ObservableObject {
    static let shared = RecentlyDeletedRetentionStore()

    /// Zero means kept until the user clears them.
    static let optionDays = [0, 7, 30, 90]
    private static let storageKey = "imagecrawler.recentlyDeletedDays.v1"

    @Published var days: Int {
        didSet {
            UserDefaults.standard.set(days, forKey: RecentlyDeletedRetentionStore.storageKey)
        }
    }

    private init() {
        days = RecentlyDeletedRetentionStore.currentDays()
    }

    nonisolated static func currentDays() -> Int {
        UserDefaults.standard.integer(forKey: storageKey)
    }

    static func label(for days: Int) -> String {
        days <= 0 ? "Never" : "\(days) days"
    }
}

enum RecentlyDeletedCleaner {
    /// Removes recently deleted images older than the chosen number of days
    /// from every session. Does nothing when the choice is Never.
    static func purgeExpired() async {
        let days = RecentlyDeletedRetentionStore.currentDays()
        guard days > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: SessionStore.rootDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for entry in entries {
            let databaseURL = entry.appendingPathComponent(SessionStore.databaseFileName)
            guard fileManager.fileExists(atPath: databaseURL.path),
                  let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            _ = await database.clearDeletedImages(olderThan: cutoff)
            await database.close()
        }
    }
}
