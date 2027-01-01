//
//  StarredWidgetSnapshot.swift
//  Image Crawler
//
//  Copies a pool of starred image thumbnails into the shared App Group
//  container so the starred image widget can show one at random, grouped by
//  the session each came from.
//

import Foundation
import WidgetKit

struct StarredWidgetData: Codable {
    struct Session: Codable {
        let id: String
        let name: String
        let thumbnails: [String]
    }

    let sessions: [Session]
}

enum StarredWidgetSnapshot {
    static let groupIdentifier = "group.com.organizationName.Image-Crawler.shared"
    static let snapshotFileName = "starred-widget.json"
    static let thumbnailPrefix = "starred-widget-thumb-"
    static let maxThumbnails = 40
    static let maxPerSession = 12

    static func update(sessions: [(id: String, name: String, thumbnails: [Data])]) {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier) else {
            return
        }
        let fileManager = FileManager.default
        if let existing = try? fileManager.contentsOfDirectory(atPath: container.path) {
            for name in existing where name.hasPrefix(thumbnailPrefix) {
                try? fileManager.removeItem(at: container.appendingPathComponent(name))
            }
        }
        var stored: [StarredWidgetData.Session] = []
        var index = 0
        for session in sessions {
            var fileNames: [String] = []
            for data in session.thumbnails {
                guard index < maxThumbnails else { break }
                let fileName = "\(thumbnailPrefix)\(index).jpg"
                let fileURL = container.appendingPathComponent(fileName)
                if (try? data.write(to: fileURL, options: .atomic)) != nil {
                    fileNames.append(fileName)
                    index += 1
                }
            }
            if !fileNames.isEmpty {
                stored.append(StarredWidgetData.Session(id: session.id, name: session.name, thumbnails: fileNames))
            }
        }
        if let encoded = try? JSONEncoder().encode(StarredWidgetData(sessions: stored)) {
            try? encoded.write(to: container.appendingPathComponent(snapshotFileName), options: .atomic)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
