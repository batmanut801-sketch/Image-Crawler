//
//  RecentAddressStore.swift
//  Image Crawler
//
//  Remembers the start addresses of recent crawls, newest first, so the New
//  Crawl screen can offer them again without retyping.
//

import Foundation
import Combine

final class RecentAddressStore: ObservableObject {
    static let shared = RecentAddressStore()

    @Published private(set) var addresses: [String] = []

    private static let storageKey = "imagecrawler.recentStartURLs.v1"
    private static let maxCount = 8

    private init() {
        let stored = UserDefaults.standard.stringArray(forKey: RecentAddressStore.storageKey) ?? []
        addresses = stored.filter { !$0.isEmpty }
    }

    func record(_ urls: [URL]) {
        let values = urls.map { $0.absoluteString }.filter { !$0.isEmpty }
        guard !values.isEmpty else { return }
        var updated = addresses
        for value in values.reversed() {
            updated.removeAll { $0 == value }
            updated.insert(value, at: 0)
        }
        if updated.count > RecentAddressStore.maxCount {
            updated = Array(updated.prefix(RecentAddressStore.maxCount))
        }
        guard updated != addresses else { return }
        addresses = updated
        UserDefaults.standard.set(updated, forKey: RecentAddressStore.storageKey)
    }
}
