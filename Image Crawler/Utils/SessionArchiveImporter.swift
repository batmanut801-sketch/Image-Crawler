//
//  SessionArchiveImporter.swift
//  Image Crawler
//
//  Restores a session from a .zip archive exported by SessionArchiveExporter:
//  reads its manifest, checks that it is a session export and rebuilds the
//  session with its images, tags, note and starred / recently deleted state.
//

import Foundation

struct ArchiveImportSummary: Sendable {
    let sessionNames: [String]
    let restoredImages: Int
    let restoredStarred: Int
    let restoredDeleted: Int
    let restoredTags: Int
    let restoredNotes: Int
    let skippedImages: Int

    var sessionCount: Int { sessionNames.count }
}

enum ArchiveImportError: Error, LocalizedError {
    case notArchive
    case missingManifest
    case corruptManifest
    case notSessionExport(String)
    case emptyArchive
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notArchive:
            return "This file is not a ZIP archive. Pick a session archive exported from Image Crawler."
        case .missingManifest:
            return "This archive has no manifest, so it is not an Image Crawler export."
        case .corruptManifest:
            return "This archive's manifest is damaged and cannot be read."
        case .notSessionExport(let message):
            return message
        case .emptyArchive:
            return "None of the images in this archive could be restored. It may be damaged or incomplete."
        case .failed(let message):
            return message
        }
    }
}

typealias ArchiveImportProgressHandler = @MainActor @Sendable (_ fraction: Double, _ message: String) -> Void

struct ArchivePreviewSession: Identifiable {
    let id = UUID()
    let name: String
    let imageCount: Int
}

struct ArchivePreview {
    let exportedDate: Date?
    let sessions: [ArchivePreviewSession]
    let totalImages: Int
    let totalBytes: Int
}

enum SessionArchiveImporter {
    /// The session export's manifest header line.
    private static let singleHeader = "Image Crawler session export"
    private static let multiHeader = "Image Crawler sessions export"

    static func importArchive(at url: URL, onProgress: @escaping ArchiveImportProgressHandler) async throws -> ArchiveImportSummary {
        await onProgress(0.02, "Opening archive…")
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let reader: ZipArchiveReader
        do {
            reader = try ZipArchiveReader(url: url)
        } catch ZipArchiveError.unsupported(let message) {
            throw ArchiveImportError.failed(message)
        } catch ZipArchiveError.unreadable {
            throw ArchiveImportError.failed("The file could not be opened. Make sure it is still available in the Files app and try again.")
        } catch {
            throw ArchiveImportError.notArchive
        }

        guard let manifestPath = findManifest(in: reader.paths) else {
            throw ArchiveImportError.missingManifest
        }
        let manifestData: Data?
        do {
            manifestData = try reader.data(forPath: manifestPath)
        } catch {
            throw ArchiveImportError.corruptManifest
        }
        guard let manifestData, let manifestText = String(data: manifestData, encoding: .utf8) else {
            throw ArchiveImportError.missingManifest
        }

        await onProgress(0.06, "Checking manifest…")
        let folderPrefix = directoryPrefix(of: manifestPath)
        let sections = try parseManifest(manifestText)
            .filter { !$0.images.isEmpty }
        let plannedImages = sections.reduce(0) { $0 + $1.images.count }
        guard plannedImages > 0 else { throw ArchiveImportError.emptyArchive }

        var created: [OpenSession] = []
        var restoredImages = 0
        var restoredStarred = 0
        var restoredDeleted = 0
        var restoredTags = 0
        var restoredNotes = 0
        var skipped = 0
        var processed = 0

        do {
            for section in sections {
                let trimmedName = section.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let sessionName = trimmedName.isEmpty ? "Imported session" : trimmedName
                let session = try await SessionStore.create(name: sessionName, startURLs: [], settings: CrawlSettings())
                created.append(session)
                let database = session.database
                if !section.note.isEmpty {
                    await database.setMeta("note", section.note)
                    restoredNotes += 1
                }

                for image in section.images {
                    processed += 1
                    let fraction = 0.08 + 0.9 * Double(processed) / Double(plannedImages)
                    await onProgress(fraction, "Restoring \(sessionName) — image \(processed) of \(plannedImages)")

                    let path = folderPrefix + image.path
                    let bytes: Data?
                    do {
                        bytes = try reader.data(forPath: path)
                    } catch {
                        bytes = nil
                    }
                    guard let bytes, !bytes.isEmpty, let info = ImageDecoding.inspect(data: bytes) else {
                        skipped += 1
                        continue
                    }

                    let mime = mimeType(for: bytes)
                    let thumb = ImageDecoding.thumbnailData(from: bytes, maxPixel: 360) ?? (bytes.count < 300_000 ? bytes : Data())
                    let hash = ImageDecoding.contentHash(of: bytes)

                    if image.deleted {
                        let now = Date().timeIntervalSince1970
                        let url = image.url.isEmpty ? "imported://deleted-image/\(image.archiveID)" : image.url
                        await database.insertDeletedImage(
                            url: url,
                            sourcePage: image.sourcePage,
                            mime: mime,
                            byteSize: bytes.count,
                            width: info.width,
                            height: info.height,
                            thumb: thumb,
                            hash: hash,
                            favourite: image.starred,
                            createdAt: now,
                            deletedAt: image.deletedAt?.timeIntervalSince1970 ?? now,
                            data: bytes,
                            tags: image.tags
                        )
                        restoredDeleted += 1
                        if image.starred { restoredStarred += 1 }
                        if !image.tags.isEmpty { restoredTags += 1 }
                    } else {
                        let url = image.url.isEmpty ? "imported://image/\(image.archiveID)" : image.url
                        let outcome = await database.insertImage(
                            url: url,
                            sourcePage: image.sourcePage,
                            mime: mime,
                            byteSize: bytes.count,
                            width: info.width,
                            height: info.height,
                            hash: hash,
                            skipDuplicates: false,
                            data: bytes,
                            thumb: thumb
                        )
                        if case .inserted(let newID) = outcome {
                            restoredImages += 1
                            if !image.tags.isEmpty {
                                await database.setTags(ids: [newID], tags: image.tags)
                                restoredTags += 1
                            }
                            if image.starred {
                                await database.setFavourite(ids: [newID], value: true)
                                restoredStarred += 1
                            }
                        } else {
                            skipped += 1
                        }
                    }
                }
                await database.close()
            }
        } catch {
            for session in created {
                await session.database.close()
                SessionStore.delete(id: session.id)
            }
            throw error
        }

        guard restoredImages + restoredDeleted > 0 else {
            for session in created {
                SessionStore.delete(id: session.id)
            }
            throw ArchiveImportError.emptyArchive
        }

        await onProgress(1, "Finished")
        return ArchiveImportSummary(
            sessionNames: created.map { $0.name },
            restoredImages: restoredImages,
            restoredStarred: restoredStarred,
            restoredDeleted: restoredDeleted,
            restoredTags: restoredTags,
            restoredNotes: restoredNotes,
            skippedImages: skipped
        )
    }

    /// Reads an archive's manifest without restoring anything, telling what
    /// sessions and images it holds and how much space they take.
    static func previewArchive(at url: URL) async throws -> ArchivePreview {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let reader: ZipArchiveReader
        do {
            reader = try ZipArchiveReader(url: url)
        } catch ZipArchiveError.unsupported(let message) {
            throw ArchiveImportError.failed(message)
        } catch ZipArchiveError.unreadable {
            throw ArchiveImportError.failed("The file could not be opened. Make sure it is still available in the Files app and try again.")
        } catch {
            throw ArchiveImportError.notArchive
        }

        guard let manifestPath = findManifest(in: reader.paths) else {
            throw ArchiveImportError.missingManifest
        }
        let manifestData: Data?
        do {
            manifestData = try reader.data(forPath: manifestPath)
        } catch {
            throw ArchiveImportError.corruptManifest
        }
        guard let manifestData, let manifestText = String(data: manifestData, encoding: .utf8) else {
            throw ArchiveImportError.missingManifest
        }

        let folderPrefix = directoryPrefix(of: manifestPath)
        let sections = try parseManifest(manifestText).filter { !$0.images.isEmpty }
        guard !sections.isEmpty else { throw ArchiveImportError.emptyArchive }

        var rows: [ArchivePreviewSession] = []
        var totalImages = 0
        var totalBytes = 0
        for section in sections {
            var count = 0
            for image in section.images {
                let path = folderPrefix + image.path
                guard reader.contains(path) else { continue }
                count += 1
                totalBytes += reader.size(forPath: path) ?? 0
            }
            guard count > 0 else { continue }
            let trimmed = section.name.trimmingCharacters(in: .whitespacesAndNewlines)
            rows.append(ArchivePreviewSession(name: trimmed.isEmpty ? "Imported session" : trimmed, imageCount: count))
            totalImages += count
        }
        guard totalImages > 0 else { throw ArchiveImportError.emptyArchive }
        return ArchivePreview(
            exportedDate: parseExportedDate(in: manifestText),
            sessions: rows,
            totalImages: totalImages,
            totalBytes: totalBytes
        )
    }

    // MARK: - Manifest

    private struct ParsedImage {
        let archiveID: Int
        let path: String
        let url: String
        let sourcePage: String
        let tags: [String]
        let starred: Bool
        let deleted: Bool
        let deletedAt: Date?
    }

    private struct ParsedSection {
        let name: String
        let note: String
        let images: [ParsedImage]
    }

    private static func findManifest(in paths: [String]) -> String? {
        paths
            .filter { $0.split(separator: "/").last.map(String.init)?.lowercased() == "manifest.txt" }
            .min { lhs, rhs in
                let leftDepth = lhs.split(separator: "/").count
                let rightDepth = rhs.split(separator: "/").count
                if leftDepth != rightDepth { return leftDepth < rightDepth }
                return lhs < rhs
            }
    }

    private static func directoryPrefix(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[...slash])
    }

    private static func parseManifest(_ text: String) throws -> [ParsedSection] {
        let lines = text.components(separatedBy: "\n").map { line -> String in
            line.hasSuffix("\r") ? String(line.dropLast()) : line
        }
        guard let headerLine = lines.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?.trimmingCharacters(in: .whitespaces) else {
            throw ArchiveImportError.corruptManifest
        }
        let single: Bool
        switch headerLine {
        case singleHeader:
            single = true
        case multiHeader:
            single = false
        case "Image Crawler favourites export":
            throw ArchiveImportError.notSessionExport("This archive holds starred images, not a whole session. Export a session archive to import it back.")
        case "Image Crawler host export":
            throw ArchiveImportError.notSessionExport("This archive holds one host's images, not a whole session. Export a session archive to import it back.")
        case "Image Crawler recently deleted export":
            throw ArchiveImportError.notSessionExport("This archive holds recently deleted images, not a whole session. Export a session archive to import it back.")
        default:
            throw ArchiveImportError.corruptManifest
        }

        var sections: [ParsedSection] = []
        var headerName = ""
        var headerNote = ""

        var sectionName: String?
        var sectionNote = ""
        var sectionImages: [ParsedImage] = []

        var blockID: Int?
        var blockPath: String?
        var blockURL = ""
        var blockSourcePage = ""
        var blockTags: [String] = []
        var blockStarred = false
        var blockDeleted = false
        var blockDeletedAt: Date?

        func resetBlock() {
            blockID = nil
            blockPath = nil
            blockURL = ""
            blockSourcePage = ""
            blockTags = []
            blockStarred = false
            blockDeleted = false
            blockDeletedAt = nil
        }

        func flushBlock() {
            defer { resetBlock() }
            guard let path = blockPath, !path.isEmpty else { return }
            sectionImages.append(ParsedImage(
                archiveID: blockID ?? 0,
                path: path,
                url: blockURL,
                sourcePage: blockSourcePage,
                tags: blockTags,
                starred: blockStarred,
                deleted: blockDeleted,
                deletedAt: blockDeletedAt
            ))
        }

        func flushSection() {
            flushBlock()
            defer {
                sectionName = nil
                sectionNote = ""
                sectionImages = []
            }
            guard let name = sectionName else { return }
            sections.append(ParsedSection(name: name, note: sectionNote, images: sectionImages))
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if trimmed.hasPrefix("#") {
                flushBlock()
                if let header = parseBlockHeader(trimmed) {
                    blockID = header.id
                    blockPath = header.path
                }
                continue
            }

            if line.first?.isWhitespace == true {
                guard let colon = trimmed.firstIndex(of: ":") else { continue }
                let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                switch key {
                case "address":
                    blockURL = (value == "—" || value == "-") ? "" : value
                case "source page":
                    blockSourcePage = (value == "—" || value == "-") ? "" : value
                case "tags":
                    if value != "—" && !value.isEmpty {
                        blockTags = value
                            .components(separatedBy: ",")
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                    }
                case "starred":
                    let lowered = value.lowercased()
                    blockStarred = lowered == "yes" || lowered == "true" || lowered == "starred" || value == "★"
                case "deleted":
                    blockDeleted = true
                    blockDeletedAt = parseDate(value)
                default:
                    break
                }
                continue
            }

            if trimmed.hasPrefix("Session:") {
                let body = String(trimmed.dropFirst("Session:".count)).trimmingCharacters(in: .whitespaces)
                if body.contains("(folder:") {
                    let name: String
                    if let folderRange = body.range(of: "(folder:") {
                        name = String(body[..<folderRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    } else {
                        name = body
                    }
                    flushSection()
                    sectionName = name
                } else if single {
                    headerName = body
                } else if sectionName == nil {
                    sectionName = body
                }
            } else if trimmed.hasPrefix("Note:") {
                let value = String(trimmed.dropFirst("Note:".count)).trimmingCharacters(in: .whitespaces)
                let note = unescapeNote(value)
                if single {
                    headerNote = note
                } else if sectionName != nil {
                    sectionNote = note
                } else {
                    headerNote = note
                }
            }
        }

        if single {
            flushBlock()
            let images = sectionImages
            sectionImages = []
            let name = headerName.trimmingCharacters(in: .whitespacesAndNewlines)
            return [ParsedSection(name: name.isEmpty ? "Imported session" : name, note: headerNote, images: images)]
        }
        flushSection()
        return sections
    }

    private static func parseBlockHeader(_ line: String) -> (id: Int, path: String)? {
        let rest = line.dropFirst()
        let digits = rest.prefix { $0.isNumber }
        guard !digits.isEmpty, let id = Int(digits) else { return nil }
        let path = rest.dropFirst(digits.count).trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty else { return nil }
        return (id, path)
    }

    private static func unescapeNote(_ text: String) -> String {
        var result = ""
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "\\", index + 1 < characters.count {
                let next = characters[index + 1]
                if next == "n" {
                    result.append("\n")
                    index += 2
                    continue
                } else if next == "\\" {
                    result.append("\\")
                    index += 2
                    continue
                }
            }
            result.append(character)
            index += 1
        }
        return result
    }

    private static func parseDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.date(from: text)
    }

    private static func parseExportedDate(in manifestText: String) -> Date? {
        for line in manifestText.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("Exported:") else { continue }
            let value = String(trimmed.dropFirst("Exported:".count)).trimmingCharacters(in: .whitespaces)
            if let date = parseDate(value) {
                return date
            }
        }
        return nil
    }

    // MARK: - Helpers

    private static func mimeType(for data: Data) -> String {
        switch ImageDecoding.format(of: data) {
        case .jpeg: return "image/jpeg"
        case .png: return "image/png"
        case .gif: return "image/gif"
        case .webp: return "image/webp"
        case .other: return "image"
        }
    }
}
