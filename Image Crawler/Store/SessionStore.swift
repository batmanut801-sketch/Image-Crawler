//
//  SessionStore.swift
//  Image Crawler
//

import Foundation

struct OpenSession {
    let id: String
    let name: String
    let startURL: String
    let createdAt: Date
    let directory: URL
    let database: SessionDatabase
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
    static func create(name: String, startURL: String) async throws -> OpenSession {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let directory = directory(for: id)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let database = try SessionDatabase(fileURL: directory.appendingPathComponent(databaseFileName))
        let created = Date()
        await database.setMeta("name", name)
        await database.setMeta("start_url", startURL)
        await database.setMeta("created_at", String(created.timeIntervalSince1970))
        return OpenSession(id: id, name: name, startURL: startURL, createdAt: created, directory: directory, database: database)
    }

    /// Opens a session that already exists on disk, reading its metadata from the database.
    static func openExisting(id: String) async throws -> OpenSession {
        let directory = directory(for: id)
        let database = try SessionDatabase(fileURL: directory.appendingPathComponent(databaseFileName))
        let name = (await database.meta("name")) ?? "Untitled crawl"
        let startURL = (await database.meta("start_url")) ?? ""
        let createdSeconds = Double((await database.meta("created_at")) ?? "") ?? 0
        let created = createdSeconds > 0 ? Date(timeIntervalSince1970: createdSeconds) : Date()
        return OpenSession(id: id, name: name, startURL: startURL, createdAt: created, directory: directory, database: database)
    }

    static func list() async -> [SessionSummary] {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        var summaries: [SessionSummary] = []
        for entry in entries {
            let databaseURL = entry.appendingPathComponent(databaseFileName)
            guard fileManager.fileExists(atPath: databaseURL.path),
                  let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let name = (await database.meta("name")) ?? "Untitled crawl"
            let startURL = (await database.meta("start_url")) ?? ""
            let createdSeconds = Double((await database.meta("created_at")) ?? "") ?? 0
            let imageCount = await database.imageCount()
            let pageCount = await database.pageCount()
            let cover = await database.coverThumb()
            await database.close()
            summaries.append(SessionSummary(
                id: entry.lastPathComponent,
                name: name,
                startURL: startURL,
                createdAt: createdSeconds > 0 ? Date(timeIntervalSince1970: createdSeconds) : Date(),
                imageCount: imageCount,
                pageCount: pageCount,
                coverThumb: cover
            ))
        }
        return summaries.sorted { $0.createdAt > $1.createdAt }
    }

    static func delete(id: String) {
        try? FileManager.default.removeItem(at: directory(for: id))
    }
}
