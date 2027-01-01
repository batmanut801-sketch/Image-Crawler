//
//  WidgetSnapshot.swift
//  Image Crawler
//
//  Copies a session's name, image count and last few thumbnails into the shared
//  App Group container so the Home Screen widget can show them, preferring the
//  newest pinned session that has images over the newest session overall.
//

import Foundation
import WidgetKit

struct WidgetSnapshotData: Codable {
    let sessionName: String
    let imageCount: Int
    let favouriteCount: Int
    let deletedCount: Int
    let deletedBytes: Int
    let pageCount: Int

    enum CodingKeys: String, CodingKey {
        case sessionName
        case imageCount
        case favouriteCount
        case deletedCount
        case deletedBytes
        case pageCount
    }

    init(sessionName: String, imageCount: Int, favouriteCount: Int, deletedCount: Int, deletedBytes: Int, pageCount: Int) {
        self.sessionName = sessionName
        self.imageCount = imageCount
        self.favouriteCount = favouriteCount
        self.deletedCount = deletedCount
        self.deletedBytes = deletedBytes
        self.pageCount = pageCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionName = try container.decode(String.self, forKey: .sessionName)
        imageCount = try container.decode(Int.self, forKey: .imageCount)
        favouriteCount = try container.decodeIfPresent(Int.self, forKey: .favouriteCount) ?? 0
        deletedCount = try container.decodeIfPresent(Int.self, forKey: .deletedCount) ?? 0
        deletedBytes = try container.decodeIfPresent(Int.self, forKey: .deletedBytes) ?? 0
        pageCount = try container.decodeIfPresent(Int.self, forKey: .pageCount) ?? 0
    }
}

enum WidgetSnapshot {
    static let groupIdentifier = "group.com.organizationName.Image-Crawler.shared"
    static let snapshotFileName = "widget-snapshot.json"
    static let thumbnailCount = 4

    static func thumbnailFileName(_ index: Int) -> String {
        "widget-thumb-\(index).jpg"
    }

    static func update(sessionName: String, imageCount: Int, favouriteCount: Int, deletedCount: Int, deletedBytes: Int, pageCount: Int, thumbnails: [Data]) {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier) else {
            return
        }
        if let data = try? JSONEncoder().encode(WidgetSnapshotData(sessionName: sessionName, imageCount: imageCount, favouriteCount: favouriteCount, deletedCount: deletedCount, deletedBytes: deletedBytes, pageCount: pageCount)) {
            try? data.write(to: container.appendingPathComponent(snapshotFileName), options: .atomic)
        }
        for index in 0..<thumbnailCount {
            let fileURL = container.appendingPathComponent(thumbnailFileName(index))
            if index < thumbnails.count {
                try? thumbnails[index].write(to: fileURL, options: .atomic)
            } else if FileManager.default.fileExists(atPath: fileURL.path) {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
