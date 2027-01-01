//
//  SessionStore.swift
//  Image Crawler
//

import Foundation

struct OpenSession {
    let id: String
    let name: String
    let startURL: String
    let startURLs: [URL]
    let createdAt: Date
    let directory: URL
    let database: SessionDatabase
    let settings: CrawlSettings?
    let locked: Bool
}

enum SessionStore {
    static let databaseFileName = "session.sqlite"

    static var rootDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("CrawlSessions", isDirectory: true)
    }

    static func directory(for id: String) -> URL {
        rootDirectory.appendingPathComponent(id, isDirectory: true)
    }

    /// Creates a fresh session folder holding its own database, ready for a crawl.
    /// The crawl settings are stored with the session so it can be continued later.
    static func create(name: String, startURLs: [URL], settings: CrawlSettings) async throws -> OpenSession {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let directory = directory(for: id)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let database = try SessionDatabase(fileURL: directory.appendingPathComponent(databaseFileName))
        let created = Date()
        let firstURL = startURLs.first?.absoluteString ?? ""
        await database.setMeta("name", name)
        await database.setMeta("start_url", firstURL)
        if let data = try? JSONEncoder().encode(startURLs.map { $0.absoluteString }), let json = String(data: data, encoding: .utf8) {
            await database.setMeta("start_urls", json)
        }
        await database.setMeta("created_at", String(created.timeIntervalSince1970))
        if let data = try? JSONEncoder().encode(settings), let json = String(data: data, encoding: .utf8) {
            await database.setMeta("settings", json)
        }
        return OpenSession(id: id, name: name, startURL: firstURL, startURLs: startURLs, createdAt: created, directory: directory, database: database, settings: settings, locked: false)
    }

    /// Opens a session that already exists on disk, reading its metadata from the database.
    static func openExisting(id: String) async throws -> OpenSession {
        let directory = directory(for: id)
        let database = try SessionDatabase(fileURL: directory.appendingPathComponent(databaseFileName))
        let name = (await database.meta("name")) ?? "Untitled crawl"
        let startURL = (await database.meta("start_url")) ?? ""
        var startURLs: [URL] = []
        if let json = await database.meta("start_urls"), let data = json.data(using: .utf8),
           let strings = try? JSONDecoder().decode([String].self, from: data) {
            startURLs = strings.compactMap { URL(string: $0) }
        }
        if startURLs.isEmpty, let single = URL(string: startURL) {
            startURLs = [single]
        }
        let createdSeconds = Double((await database.meta("created_at")) ?? "") ?? 0
        let created = createdSeconds > 0 ? Date(timeIntervalSince1970: createdSeconds) : Date()
        var settings: CrawlSettings?
        if let json = await database.meta("settings"), let data = json.data(using: .utf8) {
            settings = try? JSONDecoder().decode(CrawlSettings.self, from: data)
        }
        let locked = (await database.meta("locked")) == "1"
        return OpenSession(id: id, name: name, startURL: startURL, startURLs: startURLs, createdAt: created, directory: directory, database: database, settings: settings, locked: locked)
    }

    static func list() async -> [SessionSummary] {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            StarredWidgetSnapshot.update(sessions: [])
            return []
        }
        var summaries: [SessionSummary] = []
        var starredSessions: [(id: String, name: String, thumbnails: [Data])] = []
        var starredThumbnailTotal = 0
        for entry in entries {
            let databaseURL = entry.appendingPathComponent(databaseFileName)
            guard fileManager.fileExists(atPath: databaseURL.path),
                  let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let name = (await database.meta("name")) ?? "Untitled crawl"
            let startURL = (await database.meta("start_url")) ?? ""
            let createdSeconds = Double((await database.meta("created_at")) ?? "") ?? 0
            let imageCount = await database.imageCount()
            let pageCount = await database.pageCount()
            let storage = await database.totalBytes()
            let cover = await database.coverThumb()
            let pinned = (await database.meta("pinned")) == "1"
            let locked = (await database.meta("locked")) == "1"
            let note = ((await database.meta("note")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let favourites = await database.favouriteCount()
            if favourites > 0, starredThumbnailTotal < StarredWidgetSnapshot.maxThumbnails {
                let starredRecords = await database.favouriteImages()
                let remaining = min(StarredWidgetSnapshot.maxPerSession, StarredWidgetSnapshot.maxThumbnails - starredThumbnailTotal)
                var thumbs: [Data] = []
                for record in starredRecords where thumbs.count < remaining {
                    if !record.thumbData.isEmpty {
                        thumbs.append(record.thumbData)
                    }
                }
                if !thumbs.isEmpty {
                    starredSessions.append((id: entry.lastPathComponent, name: name, thumbnails: thumbs))
                    starredThumbnailTotal += thumbs.count
                }
            }
            let deleted = await database.deletedCount()
            let deletedBytes = await database.deletedStorageBytes()
            let finishedSeconds = Double((await database.meta("finished_at")) ?? "") ?? 0
            let duration: Double? = (createdSeconds > 0 && finishedSeconds > 0 && finishedSeconds >= createdSeconds)
                ? finishedSeconds - createdSeconds
                : nil
            await database.close()
            summaries.append(SessionSummary(
                id: entry.lastPathComponent,
                name: name,
                startURL: startURL,
                createdAt: createdSeconds > 0 ? Date(timeIntervalSince1970: createdSeconds) : Date(),
                imageCount: imageCount,
                pageCount: pageCount,
                coverThumb: cover,
                pinned: pinned,
                storageBytes: storage,
                hasNote: !note.isEmpty,
                noteText: note,
                favouriteCount: favourites,
                deletedCount: deleted,
                deletedBytes: deletedBytes,
                locked: locked,
                durationSeconds: duration
            ))
        }
        let sorted = summaries.sorted { $0.createdAt > $1.createdAt }
        let widgetSession = sorted.first(where: { $0.pinned && $0.imageCount > 0 })
            ?? sorted.first(where: { $0.imageCount > 0 })
        if let widgetSession,
           let database = try? SessionDatabase(fileURL: directory(for: widgetSession.id).appendingPathComponent(databaseFileName)) {
            let thumbs = await database.latestThumbnails(limit: WidgetSnapshot.thumbnailCount)
            await database.close()
            if !thumbs.isEmpty {
                WidgetSnapshot.update(sessionName: widgetSession.name, imageCount: widgetSession.imageCount, favouriteCount: widgetSession.favouriteCount, deletedCount: widgetSession.deletedCount, deletedBytes: widgetSession.deletedBytes, pageCount: widgetSession.pageCount, thumbnails: thumbs)
            }
        }
        StarredWidgetSnapshot.update(sessions: starredSessions)
        return sorted
    }

    static func setLocked(id: String, locked: Bool) async {
        let databaseURL = directory(for: id).appendingPathComponent(databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        await database.setMeta("locked", locked ? "1" : "0")
        await database.close()
    }

    static func setPinned(id: String, pinned: Bool) async {
        let databaseURL = directory(for: id).appendingPathComponent(databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        await database.setMeta("pinned", pinned ? "1" : "0")
        await database.close()
        // Rewrites the widget snapshot for the new pin state and reloads its timelines.
        _ = await list()
    }

    static func delete(id: String) {
        try? FileManager.default.removeItem(at: directory(for: id))
    }
}
