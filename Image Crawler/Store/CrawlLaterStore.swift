//
//  CrawlLaterStore.swift
//  Image Crawler
//
//  Holds start addresses saved to crawl later, newest first, so the Crawl
//  later screen can keep them across launches.
//

import Foundation
import Combine

final class CrawlLaterStore: ObservableObject {
    static let shared = CrawlLaterStore()

    @Published private(set) var addresses: [String] = []
    @Published private(set) var pinned: Set<String> = []

    private static let storageKey = "imagecrawler.crawlLater.v1"
    private static let pinnedKey = "imagecrawler.crawlLater.pinned.v1"

    private init() {
        let stored = UserDefaults.standard.stringArray(forKey: CrawlLaterStore.storageKey) ?? []
        let cleaned = stored.filter { !$0.isEmpty }
        addresses = cleaned
        let savedPinned = UserDefaults.standard.stringArray(forKey: CrawlLaterStore.pinnedKey) ?? []
        pinned = Set(savedPinned.filter { cleaned.contains($0) })
    }

    func isPinned(_ address: String) -> Bool {
        pinned.contains(address)
    }

    func setPinned(_ address: String, pinned isPinned: Bool) {
        guard addresses.contains(address) else { return }
        var updated = pinned
        if isPinned {
            updated.insert(address)
        } else {
            updated.remove(address)
        }
        guard updated != pinned else { return }
        pinned = updated
        UserDefaults.standard.set(Array(updated).sorted(), forKey: CrawlLaterStore.pinnedKey)
    }

    /// Saves an address at the top of the list, replacing any copy of the same
    /// address. Returns false when the text is not a usable http or https address.
    @discardableResult
    func add(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return false
        }
        let value = url.absoluteString
        var updated = addresses
        updated.removeAll { $0 == value }
        updated.insert(value, at: 0)
        addresses = updated
        UserDefaults.standard.set(updated, forKey: CrawlLaterStore.storageKey)
        return true
    }

    func remove(_ address: String) {
        var updated = addresses
        updated.removeAll { $0 == address }
        guard updated != addresses else { return }
        addresses = updated
        UserDefaults.standard.set(updated, forKey: CrawlLaterStore.storageKey)
        if pinned.contains(address) {
            pinned.remove(address)
            UserDefaults.standard.set(Array(pinned).sorted(), forKey: CrawlLaterStore.pinnedKey)
        }
    }

    func removeAll() {
        guard !addresses.isEmpty else { return }
        addresses = []
        UserDefaults.standard.set([String](), forKey: CrawlLaterStore.storageKey)
        if !pinned.isEmpty {
            pinned = []
            UserDefaults.standard.set([String](), forKey: CrawlLaterStore.pinnedKey)
        }
    }
}
