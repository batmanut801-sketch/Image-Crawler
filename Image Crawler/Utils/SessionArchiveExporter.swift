//
//  SessionArchiveExporter.swift
//  Image Crawler
//
//  Packs every image of one session into a .zip archive with a plain-text
//  manifest beside the images.
//

import Foundation
import UniformTypeIdentifiers

struct ImageExportRecord: Sendable {
    let id: Int64
    let url: String
    let sourcePage: String
    let mime: String
    let byteSize: Int
    let width: Int
    let height: Int
    let favourite: Bool
}

struct DeletedExportRecord: Sendable {
    let id: Int64
    let url: String
    let sourcePage: String
    let mime: String
    let byteSize: Int
    let width: Int
    let height: Int
    let deletedAt: Double
    let favourite: Bool
}

struct FavouriteArchiveSource: Sendable {
    let sessionID: String
    let sessionName: String
}

struct SelectedFavouriteArchiveSource: Sendable {
    let sessionID: String
    let sessionName: String
    let imageIDs: [Int64]
}

enum ArchiveExportError: Error, LocalizedError {
    case empty
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .empty:
            return "This session has no images to export."
        case .failed(let message):
            return message
        }
    }
}

enum SessionArchiveExporter {
    static func export(sessionName: String, database: SessionDatabase, imageIDs: [Int64]? = nil, archivePrefix: String = "crawl") async throws -> URL {
        let allRecords = await database.exportRecords()
        let records: [ImageExportRecord]
        if let imageIDs {
            let wanted = Set(imageIDs)
            records = allRecords.filter { wanted.contains($0.id) }
        } else {
            records = allRecords
        }
        guard !records.isEmpty else { throw ArchiveExportError.empty }
        let tagsByImage = await database.allImageTags()

        let fileManager = FileManager.default
        let cleanedName = sanitizedName(sessionName)
        let folderName = cleanedName.isEmpty ? "session" : cleanedName
        let workDir = fileManager.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        let stagingDir = workDir.appendingPathComponent(folderName, isDirectory: true)
        let imagesDir = stagingDir.appendingPathComponent("images", isDirectory: true)
        do {
            try fileManager.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        } catch {
            throw ArchiveExportError.failed("Could not prepare the export folder.")
        }
        defer { try? fileManager.removeItem(at: workDir) }

        var blocks: [String] = []
        var exportedCount = 0
        for record in records {
            guard let data = await database.imageData(id: record.id), !data.isEmpty else { continue }
            let fileName = "\(record.id).\(fileExtension(forMime: record.mime))"
            let fileURL = imagesDir.appendingPathComponent(fileName)
            do {
                try data.write(to: fileURL)
            } catch {
                continue
            }
            exportedCount += 1

            let imageTags = tagsByImage[record.id] ?? []
            var lines: [String] = []
            lines.append("#\(record.id)  images/\(fileName)")
            lines.append("  Address: \(record.url)")
            lines.append("  Source page: \(record.sourcePage.isEmpty ? "—" : record.sourcePage)")
            lines.append("  Dimensions: \(record.width) × \(record.height)")
            lines.append("  File size: \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)) (\(data.count) bytes)")
            lines.append("  Tags: \(imageTags.isEmpty ? "—" : imageTags.joined(separator: ", "))")
            if record.favourite {
                lines.append("  Starred: yes")
            }
            blocks.append(lines.joined(separator: "\n"))
        }
        guard exportedCount > 0 else {
            throw ArchiveExportError.failed("None of this session's images could be read.")
        }

        // A whole-session export also carries its recently deleted images, so an
        // import restores the session exactly as it was left.
        var deletedCount = 0
        if imageIDs == nil {
            let deletedRecords = await database.deletedExportRecords()
            let deletedTags = await database.deletedImageTags()
            for record in deletedRecords {
                guard let data = await database.deletedImageData(id: record.id), !data.isEmpty else { continue }
                let fileName = "deleted-\(record.id).\(fileExtension(forMime: record.mime))"
                let fileURL = imagesDir.appendingPathComponent(fileName)
                do {
                    try data.write(to: fileURL)
                } catch {
                    continue
                }
                deletedCount += 1

                let imageTags = deletedTags[record.id] ?? []
                var lines: [String] = []
                lines.append("#\(record.id)  images/\(fileName)")
                lines.append("  Address: \(record.url)")
                lines.append("  Source page: \(record.sourcePage.isEmpty ? "—" : record.sourcePage)")
                lines.append("  Dimensions: \(record.width) × \(record.height)")
                lines.append("  File size: \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)) (\(data.count) bytes)")
                lines.append("  Tags: \(imageTags.isEmpty ? "—" : imageTags.joined(separator: ", "))")
                if record.favourite {
                    lines.append("  Starred: yes")
                }
                lines.append("  Deleted: \(formattedDate(Date(timeIntervalSince1970: record.deletedAt)))")
                blocks.append(lines.joined(separator: "\n"))
            }
        }

        let note = ((await database.meta("note")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var manifest: [String] = [
            "Image Crawler session export",
            "Session: \(sessionName.isEmpty ? "Untitled" : sessionName)",
            "Exported: \(formattedDate(Date()))",
            "Images: \(exportedCount) of \(records.count)"
        ]
        if deletedCount > 0 {
            manifest.append("Deleted images: \(deletedCount)")
        }
        if !note.isEmpty {
            manifest.append("Note: \(escapedNote(note))")
        }
        manifest.append("")
        manifest.append(blocks.joined(separator: "\n\n"))
        let manifestURL = stagingDir.appendingPathComponent("manifest.txt")
        do {
            try manifest.joined(separator: "\n").appending("\n").write(to: manifestURL, atomically: true, encoding: .utf8)
        } catch {
            throw ArchiveExportError.failed("Could not write the manifest.")
        }

        let archiveName = cleanedName.isEmpty ? "\(archivePrefix)-session.zip" : "\(archivePrefix)-\(cleanedName).zip"
        let destinationURL = fileManager.temporaryDirectory.appendingPathComponent(archiveName)
        let folderToZip = stagingDir
        try await Task.detached(priority: .userInitiated) {
            try zipItem(at: folderToZip, to: destinationURL)
        }.value
        return destinationURL
    }

    /// Packs the given deleted images of a session (or every one of them) into a
    /// .zip with a manifest saying when each was deleted.
    static func exportDeletedImages(sessionName: String, database: SessionDatabase, imageIDs: [Int64]? = nil) async throws -> URL {
        let allRecords = await database.deletedExportRecords()
        let records: [DeletedExportRecord]
        if let imageIDs {
            let wanted = Set(imageIDs)
            records = allRecords.filter { wanted.contains($0.id) }
        } else {
            records = allRecords
        }
        guard !records.isEmpty else { throw ArchiveExportError.failed("There are no deleted images to export.") }

        let fileManager = FileManager.default
        let cleanedName = sanitizedName(sessionName)
        let folderName = cleanedName.isEmpty ? "deleted" : cleanedName
        let workDir = fileManager.temporaryDirectory.appendingPathComponent("export-deleted-\(UUID().uuidString)", isDirectory: true)
        let stagingDir = workDir.appendingPathComponent(folderName, isDirectory: true)
        let imagesDir = stagingDir.appendingPathComponent("images", isDirectory: true)
        do {
            try fileManager.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        } catch {
            throw ArchiveExportError.failed("Could not prepare the export folder.")
        }
        defer { try? fileManager.removeItem(at: workDir) }

        var blocks: [String] = []
        var exportedCount = 0
        for record in records {
            guard let data = await database.deletedImageData(id: record.id), !data.isEmpty else { continue }
            let fileName = "\(record.id).\(fileExtension(forMime: record.mime))"
            let fileURL = imagesDir.appendingPathComponent(fileName)
            do {
                try data.write(to: fileURL)
            } catch {
                continue
            }
            exportedCount += 1

            var lines: [String] = []
            lines.append("#\(record.id)  images/\(fileName)")
            lines.append("  Address: \(record.url)")
            lines.append("  Source page: \(record.sourcePage.isEmpty ? "—" : record.sourcePage)")
            lines.append("  Dimensions: \(record.width) × \(record.height)")
            lines.append("  File size: \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)) (\(data.count) bytes)")
            lines.append("  Deleted: \(formattedDate(Date(timeIntervalSince1970: record.deletedAt)))")
            blocks.append(lines.joined(separator: "\n"))
        }
        guard exportedCount > 0 else {
            throw ArchiveExportError.failed("None of these deleted images could be read.")
        }

        var manifest: [String] = [
            "Image Crawler recently deleted export",
            "Session: \(sessionName.isEmpty ? "Untitled" : sessionName)",
            "Exported: \(formattedDate(Date()))",
            "Images: \(exportedCount) of \(records.count)",
            ""
        ]
        manifest.append(blocks.joined(separator: "\n\n"))
        let manifestURL = stagingDir.appendingPathComponent("manifest.txt")
        do {
            try manifest.joined(separator: "\n").appending("\n").write(to: manifestURL, atomically: true, encoding: .utf8)
        } catch {
            throw ArchiveExportError.failed("Could not write the manifest.")
        }

        let archiveName = cleanedName.isEmpty ? "deleted-images.zip" : "deleted-\(cleanedName).zip"
        let destinationURL = fileManager.temporaryDirectory.appendingPathComponent(archiveName)
        let folderToZip = stagingDir
        try await Task.detached(priority: .userInitiated) {
            try zipItem(at: folderToZip, to: destinationURL)
        }.value
        return destinationURL
    }

    /// Packs every starred image across all given sessions into one archive,
    /// with a manifest grouped by session.
    static func exportFavourites(sessions: [FavouriteArchiveSource]) async throws -> URL {
        let fileManager = FileManager.default
        let workDir = fileManager.temporaryDirectory.appendingPathComponent("export-favourites-\(UUID().uuidString)", isDirectory: true)
        let stagingDir = workDir.appendingPathComponent("favourites", isDirectory: true)
        let imagesDir = stagingDir.appendingPathComponent("images", isDirectory: true)
        do {
            try fileManager.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        } catch {
            throw ArchiveExportError.failed("Could not prepare the export folder.")
        }
        defer { try? fileManager.removeItem(at: workDir) }

        var sessionSections: [String] = []
        var exportedCount = 0
        var totalStarred = 0
        for source in sessions {
            let databaseURL = SessionStore.directory(for: source.sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let favourites = await database.favouriteImages()
            let starredIDs = Set(favourites.map { $0.id })
            let allRecords = await database.exportRecords()
            let starred = allRecords.filter { starredIDs.contains($0.id) }
            let tagsByImage = await database.allImageTags()
            guard !starred.isEmpty else {
                await database.close()
                continue
            }
            totalStarred += starred.count
            let cleaned = sanitizedName(source.sessionName)
            let sessionStem = cleaned.isEmpty ? "session" : cleaned
            var blocks: [String] = []
            for record in starred {
                guard let data = await database.imageData(id: record.id), !data.isEmpty else { continue }
                let fileName = "\(sessionStem)-\(record.id).\(fileExtension(forMime: record.mime))"
                let fileURL = imagesDir.appendingPathComponent(fileName)
                do {
                    try data.write(to: fileURL)
                } catch {
                    continue
                }
                exportedCount += 1
                let imageTags = tagsByImage[record.id] ?? []
                var lines: [String] = []
                lines.append("#\(record.id)  images/\(fileName)")
                lines.append("  Address: \(record.url)")
                lines.append("  Source page: \(record.sourcePage.isEmpty ? "—" : record.sourcePage)")
                lines.append("  Dimensions: \(record.width) × \(record.height)")
                lines.append("  File size: \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)) (\(data.count) bytes)")
                lines.append("  Tags: \(imageTags.isEmpty ? "—" : imageTags.joined(separator: ", "))")
                blocks.append(lines.joined(separator: "\n"))
            }
            await database.close()
            guard !blocks.isEmpty else { continue }
            let title = source.sessionName.isEmpty ? "Untitled" : source.sessionName
            sessionSections.append("Session: \(title)\n\n" + blocks.joined(separator: "\n\n"))
        }
        guard totalStarred > 0 else {
            throw ArchiveExportError.failed("There are no starred images to export.")
        }
        guard exportedCount > 0 else {
            throw ArchiveExportError.failed("None of your starred images could be read.")
        }

        var manifest: [String] = [
            "Image Crawler favourites export",
            "Exported: \(formattedDate(Date()))",
            "Images: \(exportedCount) of \(totalStarred)",
            ""
        ]
        manifest.append(sessionSections.joined(separator: "\n\n"))
        let manifestURL = stagingDir.appendingPathComponent("manifest.txt")
        do {
            try manifest.joined(separator: "\n").appending("\n").write(to: manifestURL, atomically: true, encoding: .utf8)
        } catch {
            throw ArchiveExportError.failed("Could not write the manifest.")
        }

        let destinationURL = fileManager.temporaryDirectory.appendingPathComponent("favourites.zip")
        let folderToZip = stagingDir
        try await Task.detached(priority: .userInitiated) {
            try zipItem(at: folderToZip, to: destinationURL)
        }.value
        return destinationURL
    }

    /// Packs only the chosen starred images of the given sessions into one
    /// archive, with a manifest grouped by session.
    static func exportSelectedFavourites(sessions: [SelectedFavouriteArchiveSource]) async throws -> URL {
        let fileManager = FileManager.default
        let workDir = fileManager.temporaryDirectory.appendingPathComponent("export-selected-favourites-\(UUID().uuidString)", isDirectory: true)
        let stagingDir = workDir.appendingPathComponent("favourites", isDirectory: true)
        let imagesDir = stagingDir.appendingPathComponent("images", isDirectory: true)
        do {
            try fileManager.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        } catch {
            throw ArchiveExportError.failed("Could not prepare the export folder.")
        }
        defer { try? fileManager.removeItem(at: workDir) }

        var sessionSections: [String] = []
        var exportedCount = 0
        var totalChosen = 0
        for source in sessions {
            let wanted = Set(source.imageIDs)
            guard !wanted.isEmpty else { continue }
            totalChosen += wanted.count
            let databaseURL = SessionStore.directory(for: source.sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let allRecords = await database.exportRecords()
            let records = allRecords.filter { wanted.contains($0.id) }
            let tagsByImage = await database.allImageTags()
            guard !records.isEmpty else {
                await database.close()
                continue
            }
            let cleaned = sanitizedName(source.sessionName)
            let sessionStem = cleaned.isEmpty ? "session" : cleaned
            var blocks: [String] = []
            for record in records {
                guard let data = await database.imageData(id: record.id), !data.isEmpty else { continue }
                let fileName = "\(sessionStem)-\(record.id).\(fileExtension(forMime: record.mime))"
                let fileURL = imagesDir.appendingPathComponent(fileName)
                do {
                    try data.write(to: fileURL)
                } catch {
                    continue
                }
                exportedCount += 1
                let imageTags = tagsByImage[record.id] ?? []
                var lines: [String] = []
                lines.append("#\(record.id)  images/\(fileName)")
                lines.append("  Address: \(record.url)")
                lines.append("  Source page: \(record.sourcePage.isEmpty ? "—" : record.sourcePage)")
                lines.append("  Dimensions: \(record.width) × \(record.height)")
                lines.append("  File size: \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)) (\(data.count) bytes)")
                lines.append("  Tags: \(imageTags.isEmpty ? "—" : imageTags.joined(separator: ", "))")
                blocks.append(lines.joined(separator: "\n"))
            }
            await database.close()
            guard !blocks.isEmpty else { continue }
            let title = source.sessionName.isEmpty ? "Untitled" : source.sessionName
            sessionSections.append("Session: \(title)\n\n" + blocks.joined(separator: "\n\n"))
        }
        guard totalChosen > 0 else {
            throw ArchiveExportError.failed("There are no chosen favourites to export.")
        }
        guard exportedCount > 0 else {
            throw ArchiveExportError.failed("None of the chosen favourites could be read.")
        }

        var manifest: [String] = [
            "Image Crawler favourites export",
            "Exported: \(formattedDate(Date()))",
            "Images: \(exportedCount) of \(totalChosen)",
            ""
        ]
        manifest.append(sessionSections.joined(separator: "\n\n"))
        let manifestURL = stagingDir.appendingPathComponent("manifest.txt")
        do {
            try manifest.joined(separator: "\n").appending("\n").write(to: manifestURL, atomically: true, encoding: .utf8)
        } catch {
            throw ArchiveExportError.failed("Could not write the manifest.")
        }

        let destinationURL = fileManager.temporaryDirectory.appendingPathComponent("favourites-selection.zip")
        let folderToZip = stagingDir
        try await Task.detached(priority: .userInitiated) {
            try zipItem(at: folderToZip, to: destinationURL)
        }.value
        return destinationURL
    }

    /// Packs the chosen images from one host across sessions into one archive,
    /// with a manifest grouped by session.
    static func exportHostImages(host: String, sessions: [SelectedFavouriteArchiveSource]) async throws -> URL {
        let fileManager = FileManager.default
        let workDir = fileManager.temporaryDirectory.appendingPathComponent("export-host-\(UUID().uuidString)", isDirectory: true)
        let stagingDir = workDir.appendingPathComponent("host", isDirectory: true)
        let imagesDir = stagingDir.appendingPathComponent("images", isDirectory: true)
        do {
            try fileManager.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        } catch {
            throw ArchiveExportError.failed("Could not prepare the export folder.")
        }
        defer { try? fileManager.removeItem(at: workDir) }

        var sessionSections: [String] = []
        var exportedCount = 0
        var totalChosen = 0
        for source in sessions {
            let wanted = Set(source.imageIDs)
            guard !wanted.isEmpty else { continue }
            totalChosen += wanted.count
            let databaseURL = SessionStore.directory(for: source.sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let allRecords = await database.exportRecords()
            let records = allRecords.filter { wanted.contains($0.id) }
            let tagsByImage = await database.allImageTags()
            guard !records.isEmpty else {
                await database.close()
                continue
            }
            let cleaned = sanitizedName(source.sessionName)
            let sessionStem = cleaned.isEmpty ? "session" : cleaned
            var blocks: [String] = []
            for record in records {
                guard let data = await database.imageData(id: record.id), !data.isEmpty else { continue }
                let fileName = "\(sessionStem)-\(record.id).\(fileExtension(forMime: record.mime))"
                let fileURL = imagesDir.appendingPathComponent(fileName)
                do {
                    try data.write(to: fileURL)
                } catch {
                    continue
                }
                exportedCount += 1
                let imageTags = tagsByImage[record.id] ?? []
                var lines: [String] = []
                lines.append("#\(record.id)  images/\(fileName)")
                lines.append("  Address: \(record.url)")
                lines.append("  Source page: \(record.sourcePage.isEmpty ? "—" : record.sourcePage)")
                lines.append("  Dimensions: \(record.width) × \(record.height)")
                lines.append("  File size: \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)) (\(data.count) bytes)")
                lines.append("  Tags: \(imageTags.isEmpty ? "—" : imageTags.joined(separator: ", "))")
                blocks.append(lines.joined(separator: "\n"))
            }
            await database.close()
            guard !blocks.isEmpty else { continue }
            let title = source.sessionName.isEmpty ? "Untitled" : source.sessionName
            sessionSections.append("Session: \(title)\n\n" + blocks.joined(separator: "\n\n"))
        }
        guard totalChosen > 0 else {
            throw ArchiveExportError.failed("There are no images from this host to export.")
        }
        guard exportedCount > 0 else {
            throw ArchiveExportError.failed("None of this host's images could be read.")
        }

        var manifest: [String] = [
            "Image Crawler host export",
            "Host: \(host)",
            "Exported: \(formattedDate(Date()))",
            "Images: \(exportedCount) of \(totalChosen)",
            ""
        ]
        manifest.append(sessionSections.joined(separator: "\n\n"))
        let manifestURL = stagingDir.appendingPathComponent("manifest.txt")
        do {
            try manifest.joined(separator: "\n").appending("\n").write(to: manifestURL, atomically: true, encoding: .utf8)
        } catch {
            throw ArchiveExportError.failed("Could not write the manifest.")
        }

        let cleanedHost = sanitizedName(host)
        let archiveName = cleanedHost.isEmpty ? "host-images.zip" : "host-\(cleanedHost).zip"
        let destinationURL = fileManager.temporaryDirectory.appendingPathComponent(archiveName)
        let folderToZip = stagingDir
        try await Task.detached(priority: .userInitiated) {
            try zipItem(at: folderToZip, to: destinationURL)
        }.value
        return destinationURL
    }

    /// Packs every image of the given sessions into one archive, a folder per
    /// session named after the session, with a manifest at the top.
    static func exportSessions(sessions: [FavouriteArchiveSource]) async throws -> URL {
        let fileManager = FileManager.default
        let workDir = fileManager.temporaryDirectory.appendingPathComponent("export-sessions-\(UUID().uuidString)", isDirectory: true)
        let stagingDir = workDir.appendingPathComponent("sessions", isDirectory: true)
        do {
            try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        } catch {
            throw ArchiveExportError.failed("Could not prepare the export folder.")
        }
        defer { try? fileManager.removeItem(at: workDir) }

        var usedFolders = Set<String>()
        var sessionSections: [String] = []
        var exportedCount = 0
        var totalImages = 0
        var exportedSessions = 0
        for source in sessions {
            let databaseURL = SessionStore.directory(for: source.sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let records = await database.exportRecords()
            let tagsByImage = await database.allImageTags()
            guard !records.isEmpty else {
                await database.close()
                continue
            }
            totalImages += records.count
            let cleaned = sanitizedName(source.sessionName)
            let baseFolder = cleaned.isEmpty ? "session" : cleaned
            var folderName = baseFolder
            var suffix = 2
            while usedFolders.contains(folderName) {
                folderName = "\(baseFolder)-\(suffix)"
                suffix += 1
            }
            usedFolders.insert(folderName)
            let sessionDir = stagingDir.appendingPathComponent(folderName, isDirectory: true)
            do {
                try fileManager.createDirectory(at: sessionDir, withIntermediateDirectories: true)
            } catch {
                await database.close()
                continue
            }
            var blocks: [String] = []
            for record in records {
                guard let data = await database.imageData(id: record.id), !data.isEmpty else { continue }
                let fileName = "\(record.id).\(fileExtension(forMime: record.mime))"
                let fileURL = sessionDir.appendingPathComponent(fileName)
                do {
                    try data.write(to: fileURL)
                } catch {
                    continue
                }
                exportedCount += 1
                let imageTags = tagsByImage[record.id] ?? []
                var lines: [String] = []
                lines.append("#\(record.id)  \(folderName)/\(fileName)")
                lines.append("  Address: \(record.url)")
                lines.append("  Source page: \(record.sourcePage.isEmpty ? "—" : record.sourcePage)")
                lines.append("  Dimensions: \(record.width) × \(record.height)")
                lines.append("  File size: \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)) (\(data.count) bytes)")
                lines.append("  Tags: \(imageTags.isEmpty ? "—" : imageTags.joined(separator: ", "))")
                if record.favourite {
                    lines.append("  Starred: yes")
                }
                blocks.append(lines.joined(separator: "\n"))
            }
            await database.close()
            guard !blocks.isEmpty else {
                try? fileManager.removeItem(at: sessionDir)
                continue
            }
            exportedSessions += 1
            let title = source.sessionName.isEmpty ? "Untitled" : source.sessionName
            sessionSections.append("Session: \(title)  (folder: \(folderName)/)\n\n" + blocks.joined(separator: "\n\n"))
        }
        guard totalImages > 0 else {
            throw ArchiveExportError.failed("The selected sessions have no images to export.")
        }
        guard exportedCount > 0 else {
            throw ArchiveExportError.failed("None of the selected sessions' images could be read.")
        }

        var manifest: [String] = [
            "Image Crawler sessions export",
            "Exported: \(formattedDate(Date()))",
            "Sessions: \(exportedSessions)",
            "Images: \(exportedCount) of \(totalImages)",
            ""
        ]
        manifest.append(sessionSections.joined(separator: "\n\n"))
        let manifestURL = stagingDir.appendingPathComponent("manifest.txt")
        do {
            try manifest.joined(separator: "\n").appending("\n").write(to: manifestURL, atomically: true, encoding: .utf8)
        } catch {
            throw ArchiveExportError.failed("Could not write the manifest.")
        }

        let destinationURL = fileManager.temporaryDirectory.appendingPathComponent("crawl-sessions.zip")
        let folderToZip = stagingDir
        try await Task.detached(priority: .userInitiated) {
            try zipItem(at: folderToZip, to: destinationURL)
        }.value
        return destinationURL
    }

    private static func zipItem(at folderURL: URL, to destinationURL: URL) throws {
        let coordinator = NSFileCoordinator()
        var coordinatorError: NSError?
        var copyError: Error?
        var copied = false
        coordinator.coordinate(readingItemAt: folderURL, options: [.forUploading], error: &coordinatorError) { zipURL in
            do {
                let fileManager = FileManager.default
                if fileManager.fileExists(atPath: destinationURL.path) {
                    try fileManager.removeItem(at: destinationURL)
                }
                try fileManager.copyItem(at: zipURL, to: destinationURL)
                copied = true
            } catch {
                copyError = error
            }
        }
        if let coordinatorError {
            throw ArchiveExportError.failed("Could not pack the archive: \(coordinatorError.localizedDescription)")
        }
        if let copyError {
            throw ArchiveExportError.failed("Could not write the archive: \(copyError.localizedDescription)")
        }
        guard copied else {
            throw ArchiveExportError.failed("Could not pack the archive.")
        }
    }

    private static func fileExtension(forMime mime: String) -> String {
        let lowered = mime.lowercased()
        let base = lowered.split(separator: ";").first.map(String.init) ?? lowered
        if let type = UTType(mimeType: base), let ext = type.preferredFilenameExtension, !ext.isEmpty {
            return ext
        }
        return "bin"
    }

    private static func sanitizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }

    private static func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// Keeps a session note on one manifest line.
    private static func escapedNote(_ note: String) -> String {
        note.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
    }
}
