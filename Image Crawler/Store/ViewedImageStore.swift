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

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: ViewedImageStore.storageKey)
        }
    }
}
