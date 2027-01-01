//
//  CrawlHistoryStore.swift
//  Image Crawler
//
//  Keeps a record of every finished crawl, so the History screen can show
//  what was run, when, from which address, how many images it saved and any
//  error that came up.
//

import Foundation
import Combine

struct CrawlHistoryEntry: Codable, Identifiable, Equatable {
    let id: String
    let sessionID: String
    let sessionName: String
    let date: Double
    let startAddress: String
    let imagesSaved: Int
    let error: String?
}

@MainActor
final class CrawlHistoryStore: ObservableObject {
    static let shared = CrawlHistoryStore()

    @Published private(set) var entries: [CrawlHistoryEntry] = []

    private static let storageKey = "imagecrawler.crawlHistory.v1"
    private static let maxCount = 200

    private init() {
        if let data = UserDefaults.standard.data(forKey: CrawlHistoryStore.storageKey),
           let decoded = try? JSONDecoder().decode([CrawlHistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    /// Notes a crawl that finished, newest first.
    func record(sessionID: String, sessionName: String, startAddress: String, imagesSaved: Int, error: String?) {
        let entry = CrawlHistoryEntry(
            id: UUID().uuidString,
            sessionID: sessionID,
            sessionName: sessionName.isEmpty ? "Untitled crawl" : sessionName,
            date: Date().timeIntervalSince1970,
            startAddress: startAddress,
            imagesSaved: imagesSaved,
            error: error
        )
        entries.insert(entry, at: 0)
        if entries.count > CrawlHistoryStore.maxCount {
            entries = Array(entries.prefix(CrawlHistoryStore.maxCount))
        }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    /// Removes a single entry, leaving the rest of the history as it is.
    func remove(id: String) {
        entries.removeAll { $0.id == id }
        save()
    }

    /// Puts a removed entry back where it was, for Undo.
    func restore(_ entry: CrawlHistoryEntry, at index: Int) {
        guard !entries.contains(where: { $0.id == entry.id }) else { return }
        let position = max(0, min(index, entries.count))
        entries.insert(entry, at: position)
        if entries.count > CrawlHistoryStore.maxCount {
            entries = Array(entries.prefix(CrawlHistoryStore.maxCount))
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: CrawlHistoryStore.storageKey)
        }
    }
}
