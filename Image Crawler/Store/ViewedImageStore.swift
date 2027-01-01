//
//  ViewedImageStore.swift
//  Image Crawler
//
//  Remembers the images opened most recently, across every session, so the
//  Recently viewed screen can take the user back to one quickly.
//

import Foundation
import Combine

struct ViewedImageEntry: Codable, Identifiable, Equatable {
    let sessionID: String
    var sessionName: String
    let imageID: Int64
    let width: Int
    let height: Int
    let byteSize: Int
    let openedAt: Double

    var id: String {
        "\(sessionID)-\(imageID)"
    }
}

@MainActor
final class ViewedImageStore: ObservableObject {
    static let shared = ViewedImageStore()

    @Published private(set) var entries: [ViewedImageEntry] = []

    private static let storageKey = "imagecrawler.recentlyViewed.v1"
    private static let maxCount = 60

    private init() {
        if let data = UserDefaults.standard.data(forKey: ViewedImageStore.storageKey),
           let decoded = try? JSONDecoder().decode([ViewedImageEntry].self, from: data) {
            entries = decoded
        }
    }

    /// Notes that an image was opened, moving it to the top of the list.
    func record(sessionID: String, sessionName: String, record: ImageRecord) {
        entries.removeAll { $0.sessionID == sessionID && $0.imageID == record.id }
        let entry = ViewedImageEntry(
            sessionID: sessionID,
            sessionName: sessionName.isEmpty ? "Untitled crawl" : sessionName,
            imageID: record.id,
            width: record.width,
            height: record.height,
            byteSize: record.byteSize,
            openedAt: Date().timeIntervalSince1970
        )
        entries.insert(entry, at: 0)
        if entries.count > ViewedImageStore.maxCount {
            entries = Array(entries.prefix(ViewedImageStore.maxCount))
        }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    /// Removes a single entry, leaving the rest of the list as it is.
    func remove(id: String) {
        entries.removeAll { $0.id == id }
        save()
    }

    /// Puts a removed entry back where it was, for Undo.
    func restore(_ entry: ViewedImageEntry, at index: Int) {
        guard !entries.contains(where: { $0.id == entry.id }) else { return }
        let position = max(0, min(index, entries.count))
        entries.insert(entry, at: position)
        if entries.count > ViewedImageStore.maxCount {
            entries = Array(entries.prefix(ViewedImageStore.maxCount))
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: ViewedImageStore.storageKey)
        }
    }
}
