//
//  SessionDatabase.swift
//  Image Crawler
//
//  Each crawl session owns one SQLite file. A writer actor serialises access so
//  the crawler's worker tasks can save images while the gallery reads them.
//

import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum DatabaseError: Error, LocalizedError {
    case open(String)
    case query(String)

    var errorDescription: String? {
        switch self {
        case .open(let message): return "Could not open the session database: \(message)"
        case .query(let message): return "Database error: \(message)"
        }
    }
}

enum ImageInsertOutcome: Sendable {
    case inserted(Int64)
    case duplicateHash
    case duplicateURL
    case failed
}

/// An image record together with its content hash.
struct HashedImage {
    let hash: String
    let record: ImageRecord
}

/// A tagged image's address, content hash and tags.
struct TaggedImageIdentity: Sendable {
    let url: String
    let hash: String
    let tags: [String]
}

actor SessionDatabase {
    private nonisolated(unsafe) var handle: OpaquePointer?
    let fileURL: URL

    init(fileURL: URL) throws {
        self.fileURL = fileURL
        var opened: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let result = sqlite3_open_v2(fileURL.path, &opened, flags, nil)
        guard result == SQLITE_OK, let opened else {
            if let opened { sqlite3_close(opened) }
            throw DatabaseError.open("code \(result)")
        }
        sqlite3_busy_timeout(opened, 5000)
        do {
            try SessionDatabase.bootstrap(opened)
        } catch {
            sqlite3_close(opened)
            throw error
        }
        self.handle = opened
    }

    deinit {
        if let handle {
            sqlite3_close(handle)
        }
    }

    // MARK: - Schema

    private static func bootstrap(_ handle: OpaquePointer) throws {
        try run(handle, "PRAGMA journal_mode=WAL;")
        try run(handle, "CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT);")
        try run(handle, """
            CREATE TABLE IF NOT EXISTS images(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                url TEXT NOT NULL UNIQUE,
                source_page TEXT,
                mime TEXT,
                byte_size INTEGER,
                width INTEGER,
                height INTEGER,
                thumb BLOB,
                hash TEXT,
                favourite INTEGER NOT NULL DEFAULT 0,
                created_at REAL
            );
            """)
        try run(handle, "CREATE TABLE IF NOT EXISTS image_data(image_id INTEGER PRIMARY KEY, data BLOB NOT NULL);")
        try addColumnIfNeeded(handle, table: "images", column: "hash", definition: "TEXT")
        try addColumnIfNeeded(handle, table: "images", column: "favourite", definition: "INTEGER NOT NULL DEFAULT 0")
        try run(handle, "CREATE TABLE IF NOT EXISTS image_tags(image_id INTEGER NOT NULL, tag TEXT NOT NULL, PRIMARY KEY(image_id, tag));")
        try run(handle, "CREATE INDEX IF NOT EXISTS idx_image_tags_tag ON image_tags(tag);")
        try run(handle, """
            CREATE TABLE IF NOT EXISTS deleted_images(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                url TEXT NOT NULL,
                source_page TEXT,
                mime TEXT,
                byte_size INTEGER,
                width INTEGER,
                height INTEGER,
                thumb BLOB,
                hash TEXT,
                favourite INTEGER NOT NULL DEFAULT 0,
                created_at REAL,
                deleted_at REAL,
                data BLOB NOT NULL,
                tags TEXT
            );
            """)
        try run(handle, "CREATE INDEX IF NOT EXISTS idx_images_hash ON images(hash);")
        try run(handle, """
            CREATE TABLE IF NOT EXISTS pages(
                url TEXT PRIMARY KEY,
                depth INTEGER,
                status INTEGER,
                images_found INTEGER,
                crawled_at REAL,
                title TEXT
            );
            """)
        try addColumnIfNeeded(handle, table: "pages", column: "title", definition: "TEXT")
    }

    private static func addColumnIfNeeded(_ handle: OpaquePointer, table: String, column: String, definition: String) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "PRAGMA table_info(\(table));", -1, &statement, nil) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            if columnText(statement, 1) == column {
                return
            }
        }
        try run(handle, "ALTER TABLE \(table) ADD COLUMN \(column) \(definition);")
    }

    private static func run(_ handle: OpaquePointer, _ sql: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &errorPointer) != SQLITE_OK {
            var message = "unknown error"
            if let errorPointer {
                message = String(cString: errorPointer)
                sqlite3_free(errorPointer)
            }
            throw DatabaseError.query(message)
        }
    }

    // MARK: - Meta

    func setMeta(_ key: String, _ value: String) {
        guard let handle else { return }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "INSERT OR REPLACE INTO meta(key, value) VALUES(?, ?);", -1, &statement, nil) == SQLITE_OK,
              let statement else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, key, -1, sqliteTransient)
        sqlite3_bind_text(statement, 2, value, -1, sqliteTransient)
        sqlite3_step(statement)
    }

    func meta(_ key: String) -> String? {
        guard let handle else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT value FROM meta WHERE key = ?;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, key, -1, sqliteTransient)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return SessionDatabase.columnText(statement, 0)
    }

    // MARK: - Images

    /// Stores an image, telling apart the ways it can be skipped.
    func insertImage(url: String, sourcePage: String, mime: String, byteSize: Int, width: Int, height: Int, hash: String?, skipDuplicates: Bool, data: Data, thumb: Data) -> ImageInsertOutcome {
        guard let handle else { return .failed }
        if skipDuplicates, let hash, hashExists(hash) {
            return .duplicateHash
        }
        var statement: OpaquePointer?
        let sql = "INSERT OR IGNORE INTO images(url, source_page, mime, byte_size, width, height, thumb, hash, created_at) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?);"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return .failed }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, url, -1, sqliteTransient)
        sqlite3_bind_text(statement, 2, sourcePage, -1, sqliteTransient)
        sqlite3_bind_text(statement, 3, mime, -1, sqliteTransient)
        sqlite3_bind_int64(statement, 4, Int64(byteSize))
        sqlite3_bind_int64(statement, 5, Int64(width))
        sqlite3_bind_int64(statement, 6, Int64(height))
        thumb.withUnsafeBytes { buffer in
            _ = sqlite3_bind_blob(statement, 7, buffer.baseAddress, Int32(thumb.count), sqliteTransient)
        }
        if let hash {
            sqlite3_bind_text(statement, 8, hash, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(statement, 8)
        }
        sqlite3_bind_double(statement, 9, Date().timeIntervalSince1970)
        guard sqlite3_step(statement) == SQLITE_DONE else { return .failed }
        guard sqlite3_changes(handle) > 0 else { return .duplicateURL }
        let imageID = sqlite3_last_insert_rowid(handle)

        var blobStatement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "INSERT OR REPLACE INTO image_data(image_id, data) VALUES(?, ?);", -1, &blobStatement, nil) == SQLITE_OK,
              let blobStatement else { return .inserted(imageID) }
        defer { sqlite3_finalize(blobStatement) }
        sqlite3_bind_int64(blobStatement, 1, imageID)
        data.withUnsafeBytes { buffer in
            _ = sqlite3_bind_blob(blobStatement, 2, buffer.baseAddress, Int32(data.count), sqliteTransient)
        }
        sqlite3_step(blobStatement)
        return .inserted(imageID)
    }

    /// One image's record by id, for screens that only know the image's id.
    func imageRecord(id: Int64) -> ImageRecord? {
        guard let handle else { return nil }
        var statement: OpaquePointer?
        let sql = "SELECT id, url, source_page, byte_size, width, height, thumb, created_at, favourite FROM images WHERE id = ? LIMIT 1;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, id)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        let recordID = sqlite3_column_int64(statement, 0)
        let url = SessionDatabase.columnText(statement, 1) ?? ""
        let sourcePage = SessionDatabase.columnText(statement, 2) ?? ""
        let byteSize = Int(sqlite3_column_int64(statement, 3))
        let width = Int(sqlite3_column_int64(statement, 4))
        let height = Int(sqlite3_column_int64(statement, 5))
        let thumb = SessionDatabase.columnBlob(statement, 6)
        let createdAt = sqlite3_column_double(statement, 7)
        let favourite = sqlite3_column_int64(statement, 8) != 0
        return ImageRecord(id: recordID, url: url, sourcePage: sourcePage, width: width, height: height, byteSize: byteSize, thumbData: thumb, createdAt: createdAt, favourite: favourite)
    }

    func records() -> [ImageRecord] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = "SELECT id, url, source_page, byte_size, width, height, thumb, created_at, favourite FROM images ORDER BY id ASC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [ImageRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let url = SessionDatabase.columnText(statement, 1) ?? ""
            let sourcePage = SessionDatabase.columnText(statement, 2) ?? ""
            let byteSize = Int(sqlite3_column_int64(statement, 3))
            let width = Int(sqlite3_column_int64(statement, 4))
            let height = Int(sqlite3_column_int64(statement, 5))
            let thumb = SessionDatabase.columnBlob(statement, 6)
            let createdAt = sqlite3_column_double(statement, 7)
            let favourite = sqlite3_column_int64(statement, 8) != 0
            result.append(ImageRecord(id: id, url: url, sourcePage: sourcePage, width: width, height: height, byteSize: byteSize, thumbData: thumb, createdAt: createdAt, favourite: favourite))
        }
        return result
    }

    /// The session's biggest saved image by file size, if it has any.
    func largestImage() -> ImageRecord? {
        guard let handle else { return nil }
        var statement: OpaquePointer?
        let sql = "SELECT id, url, source_page, byte_size, width, height, thumb, created_at, favourite FROM images ORDER BY byte_size DESC, id ASC LIMIT 1;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        let id = sqlite3_column_int64(statement, 0)
        let url = SessionDatabase.columnText(statement, 1) ?? ""
        let source = SessionDatabase.columnText(statement, 2) ?? ""
        let byteSize = Int(sqlite3_column_int64(statement, 3))
        let width = Int(sqlite3_column_int64(statement, 4))
        let height = Int(sqlite3_column_int64(statement, 5))
        let thumb = SessionDatabase.columnBlob(statement, 6)
        let createdAt = sqlite3_column_double(statement, 7)
        let favourite = sqlite3_column_int64(statement, 8) != 0
        return ImageRecord(id: id, url: url, sourcePage: source, width: width, height: height, byteSize: byteSize, thumbData: thumb, createdAt: createdAt, favourite: favourite)
    }

    func searchImages(query: String) -> [ImageRecord] {
        guard let handle else { return [] }
        let pattern = "%\(SessionDatabase.likeEscaped(query))%"
        let tagPattern = "%\(SessionDatabase.likeEscaped(query.lowercased()))%"
        var statement: OpaquePointer?
        let sql = "SELECT id, url, source_page, byte_size, width, height, thumb, created_at, favourite FROM images WHERE url LIKE ? ESCAPE '\\' OR IFNULL(source_page, '') LIKE ? ESCAPE '\\' OR EXISTS (SELECT 1 FROM image_tags t WHERE t.image_id = images.id AND t.tag LIKE ? ESCAPE '\\') ORDER BY id ASC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, pattern, -1, sqliteTransient)
        sqlite3_bind_text(statement, 2, pattern, -1, sqliteTransient)
        sqlite3_bind_text(statement, 3, tagPattern, -1, sqliteTransient)
        var result: [ImageRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let url = SessionDatabase.columnText(statement, 1) ?? ""
            let source = SessionDatabase.columnText(statement, 2) ?? ""
            let byteSize = Int(sqlite3_column_int64(statement, 3))
            let width = Int(sqlite3_column_int64(statement, 4))
            let height = Int(sqlite3_column_int64(statement, 5))
            let thumb = SessionDatabase.columnBlob(statement, 6)
            let createdAt = sqlite3_column_double(statement, 7)
            let favourite = sqlite3_column_int64(statement, 8) != 0
            result.append(ImageRecord(id: id, url: url, sourcePage: source, width: width, height: height, byteSize: byteSize, thumbData: thumb, createdAt: createdAt, favourite: favourite))
        }
        return result
    }

    /// Every image that carries a content hash, paired with that hash.
    func hashedImages() -> [HashedImage] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = "SELECT id, url, source_page, byte_size, width, height, thumb, created_at, favourite, hash FROM images WHERE hash IS NOT NULL AND hash <> '' ORDER BY id ASC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [HashedImage] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let url = SessionDatabase.columnText(statement, 1) ?? ""
            let sourcePage = SessionDatabase.columnText(statement, 2) ?? ""
            let byteSize = Int(sqlite3_column_int64(statement, 3))
            let width = Int(sqlite3_column_int64(statement, 4))
            let height = Int(sqlite3_column_int64(statement, 5))
            let thumb = SessionDatabase.columnBlob(statement, 6)
            let createdAt = sqlite3_column_double(statement, 7)
            let favourite = sqlite3_column_int64(statement, 8) != 0
            let hash = SessionDatabase.columnText(statement, 9) ?? ""
            guard !hash.isEmpty else { continue }
            let record = ImageRecord(id: id, url: url, sourcePage: sourcePage, width: width, height: height, byteSize: byteSize, thumbData: thumb, createdAt: createdAt, favourite: favourite)
            result.append(HashedImage(hash: hash, record: record))
        }
        return result
    }

    func favouriteImages() -> [ImageRecord] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = "SELECT id, url, source_page, byte_size, width, height, thumb, created_at, favourite FROM images WHERE favourite = 1 ORDER BY id ASC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [ImageRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let url = SessionDatabase.columnText(statement, 1) ?? ""
            let source = SessionDatabase.columnText(statement, 2) ?? ""
            let byteSize = Int(sqlite3_column_int64(statement, 3))
            let width = Int(sqlite3_column_int64(statement, 4))
            let height = Int(sqlite3_column_int64(statement, 5))
            let thumb = SessionDatabase.columnBlob(statement, 6)
            let createdAt = sqlite3_column_double(statement, 7)
            let favourite = sqlite3_column_int64(statement, 8) != 0
            result.append(ImageRecord(id: id, url: url, sourcePage: source, width: width, height: height, byteSize: byteSize, thumbData: thumb, createdAt: createdAt, favourite: favourite))
        }
        return result
    }

    /// How many images in this session are starred as favourites.
    func favouriteCount() -> Int {
        guard let handle else { return 0 }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM images WHERE favourite = 1;", -1, &statement, nil) == SQLITE_OK, let statement else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    /// How many images in this session are waiting in its recently deleted list.
    func deletedCount() -> Int {
        guard let handle else { return 0 }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM deleted_images;", -1, &statement, nil) == SQLITE_OK, let statement else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    /// How much storage the images in this session's recently deleted list take up.
    func deletedStorageBytes() -> Int {
        scalar("SELECT COALESCE(SUM(byte_size), 0) FROM deleted_images;")
    }

    func setFavourite(ids: [Int64], value: Bool) {
        guard let handle, !ids.isEmpty else { return }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        var statement: OpaquePointer?
        let sql = "UPDATE images SET favourite = ? WHERE id IN (\(placeholders));"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, value ? 1 : 0)
        for (index, id) in ids.enumerated() {
            sqlite3_bind_int64(statement, Int32(index + 2), id)
        }
        sqlite3_step(statement)
    }

    func searchPages(query: String) -> [PageRecord] {
        guard let handle else { return [] }
        let pattern = "%\(SessionDatabase.likeEscaped(query))%"
        var statement: OpaquePointer?
        let sql = """
            SELECT p.url, p.depth, p.status, p.crawled_at, p.title,
                   (SELECT COUNT(*) FROM images i WHERE i.source_page = p.url) AS image_count
            FROM pages p
            WHERE p.url LIKE ? ESCAPE '\\' OR IFNULL(p.title, '') LIKE ? ESCAPE '\\'
            ORDER BY p.depth ASC, p.crawled_at ASC;
            """
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, pattern, -1, sqliteTransient)
        sqlite3_bind_text(statement, 2, pattern, -1, sqliteTransient)
        var result: [PageRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let url = SessionDatabase.columnText(statement, 0) ?? ""
            let depth = Int(sqlite3_column_int64(statement, 1))
            let status = Int(sqlite3_column_int64(statement, 2))
            let crawledAt = sqlite3_column_double(statement, 3)
            let title = SessionDatabase.columnText(statement, 4)
            let imageCount = Int(sqlite3_column_int64(statement, 5))
            result.append(PageRecord(url: url, depth: depth, status: status, imageCount: imageCount, crawledAt: crawledAt, title: title))
        }
        return result
    }

    private static func likeEscaped(_ value: String) -> String {
        var escaped = value.replacingOccurrences(of: "\\", with: "\\\\")
        escaped = escaped.replacingOccurrences(of: "%", with: "\\%")
        escaped = escaped.replacingOccurrences(of: "_", with: "\\_")
        return escaped
    }

    func images(sourcePage: String) -> [ImageRecord] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = "SELECT id, url, source_page, byte_size, width, height, thumb, created_at, favourite FROM images WHERE source_page = ? ORDER BY id ASC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, sourcePage, -1, sqliteTransient)
        var result: [ImageRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let url = SessionDatabase.columnText(statement, 1) ?? ""
            let source = SessionDatabase.columnText(statement, 2) ?? ""
            let byteSize = Int(sqlite3_column_int64(statement, 3))
            let width = Int(sqlite3_column_int64(statement, 4))
            let height = Int(sqlite3_column_int64(statement, 5))
            let thumb = SessionDatabase.columnBlob(statement, 6)
            let createdAt = sqlite3_column_double(statement, 7)
            let favourite = sqlite3_column_int64(statement, 8) != 0
            result.append(ImageRecord(id: id, url: url, sourcePage: source, width: width, height: height, byteSize: byteSize, thumbData: thumb, createdAt: createdAt, favourite: favourite))
        }
        return result
    }

    func imageData(id: Int64) -> Data? {
        guard let handle else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT data FROM image_data WHERE image_id = ?;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, id)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return SessionDatabase.columnBlob(statement, 0)
    }

    func imageCount() -> Int {
        scalar("SELECT COUNT(*) FROM images;")
    }

    func totalBytes() -> Int {
        scalar("SELECT COALESCE(SUM(byte_size), 0) FROM images;")
    }

    func pageCount() -> Int {
        scalar("SELECT COUNT(*) FROM pages;")
    }

    func coverThumb() -> Data? {
        guard let handle else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT thumb FROM images ORDER BY id ASC LIMIT 1;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return SessionDatabase.columnBlob(statement, 0)
    }

    // MARK: - Pages

    func pages() -> [PageRecord] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = """
            SELECT p.url, p.depth, p.status, p.crawled_at, p.title,
                   (SELECT COUNT(*) FROM images i WHERE i.source_page = p.url) AS image_count
            FROM pages p
            ORDER BY p.depth ASC, p.crawled_at ASC;
            """
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [PageRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let url = SessionDatabase.columnText(statement, 0) ?? ""
            let depth = Int(sqlite3_column_int64(statement, 1))
            let status = Int(sqlite3_column_int64(statement, 2))
            let crawledAt = sqlite3_column_double(statement, 3)
            let title = SessionDatabase.columnText(statement, 4)
            let imageCount = Int(sqlite3_column_int64(statement, 5))
            result.append(PageRecord(url: url, depth: depth, status: status, imageCount: imageCount, crawledAt: crawledAt, title: title))
        }
        return result
    }

    /// Pages recorded with an HTTP error or with no response at all.
    func failedPages() -> [PageRecord] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = """
            SELECT p.url, p.depth, p.status, p.crawled_at, p.title,
                   (SELECT COUNT(*) FROM images i WHERE i.source_page = p.url) AS image_count
            FROM pages p
            WHERE p.status = 0 OR p.status >= 400
            ORDER BY p.depth ASC, p.crawled_at ASC;
            """
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [PageRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let url = SessionDatabase.columnText(statement, 0) ?? ""
            let depth = Int(sqlite3_column_int64(statement, 1))
            let status = Int(sqlite3_column_int64(statement, 2))
            let crawledAt = sqlite3_column_double(statement, 3)
            let title = SessionDatabase.columnText(statement, 4)
            let imageCount = Int(sqlite3_column_int64(statement, 5))
            result.append(PageRecord(url: url, depth: depth, status: status, imageCount: imageCount, crawledAt: crawledAt, title: title))
        }
        return result
    }

    func deletePage(url: String) {
        guard let handle else { return }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "DELETE FROM pages WHERE url = ?;", -1, &statement, nil) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, url, -1, sqliteTransient)
        sqlite3_step(statement)
    }

    /// Removes every page recorded with an HTTP error or with no response at all,
    /// returning how many rows were removed. Their images stay in the session.
    func deleteFailedPages() -> Int {
        guard let handle else { return 0 }
        var statement: OpaquePointer?
        let sql = "DELETE FROM pages WHERE status = 0 OR status >= 400;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return 0 }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_DONE else { return 0 }
        return Int(sqlite3_changes(handle))
    }

    func recordPage(url: String, depth: Int, status: Int, imagesFound: Int, title: String? = nil) {
        guard let handle else { return }
        var statement: OpaquePointer?
        let sql = "INSERT OR REPLACE INTO pages(url, depth, status, images_found, crawled_at, title) VALUES(?, ?, ?, ?, ?, ?);"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, url, -1, sqliteTransient)
        sqlite3_bind_int64(statement, 2, Int64(depth))
        sqlite3_bind_int64(statement, 3, Int64(status))
        sqlite3_bind_int64(statement, 4, Int64(imagesFound))
        sqlite3_bind_double(statement, 5, Date().timeIntervalSince1970)
        if let title {
            sqlite3_bind_text(statement, 6, title, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(statement, 6)
        }
        sqlite3_step(statement)
    }

    // MARK: - Stats

    func stats() -> SessionStats {
        guard let handle else { return .empty }
        let imageCount = scalar("SELECT COUNT(*) FROM images;")
        let totalBytes = scalar("SELECT COALESCE(SUM(byte_size), 0) FROM images;")
        let pageCount = scalar("SELECT COUNT(*) FROM pages;")
        let duplicatesSkipped = Int(meta("duplicates_skipped") ?? "") ?? 0

        var status2xx = 0
        var status3xx = 0
        var status4xx = 0
        var status5xx = 0
        var statusNone = 0
        var statusStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT status, COUNT(*) FROM pages GROUP BY status;", -1, &statusStatement, nil) == SQLITE_OK,
           let statement = statusStatement {
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW {
                let status = Int(sqlite3_column_int64(statement, 0))
                let count = Int(sqlite3_column_int64(statement, 1))
                switch status {
                case 200..<300: status2xx += count
                case 300..<400: status3xx += count
                case 400..<500: status4xx += count
                case 500..<600: status5xx += count
                default: statusNone += count
                }
            }
        }

        var depthPages: [Int: Int] = [:]
        var depthImages: [Int: Int] = [:]
        var pageDepthStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT depth, COUNT(*) FROM pages GROUP BY depth;", -1, &pageDepthStatement, nil) == SQLITE_OK,
           let statement = pageDepthStatement {
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW {
                depthPages[Int(sqlite3_column_int64(statement, 0))] = Int(sqlite3_column_int64(statement, 1))
            }
        }
        var imageDepthStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT p.depth, COUNT(*) FROM images i JOIN pages p ON p.url = i.source_page GROUP BY p.depth;", -1, &imageDepthStatement, nil) == SQLITE_OK,
           let statement = imageDepthStatement {
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW {
                depthImages[Int(sqlite3_column_int64(statement, 0))] = Int(sqlite3_column_int64(statement, 1))
            }
        }
        let depths = Set(depthPages.keys).union(Set(depthImages.keys)).sorted()
        let depthRows = depths.map { depth in
            SessionStats.DepthRow(depth: depth, pageCount: depthPages[depth] ?? 0, imageCount: depthImages[depth] ?? 0)
        }

        let topHosts = hostCounts()
            .map { SessionStats.HostCount(host: $0.key, imageCount: $0.value) }
            .sorted { $0.imageCount != $1.imageCount ? $0.imageCount > $1.imageCount : $0.host < $1.host }
            .prefix(5)

        var formatTotals: [String: Int] = [:]
        var formatBytes: [String: Int] = [:]
        var formatStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT IFNULL(mime, ''), COUNT(*), IFNULL(SUM(IFNULL(byte_size, 0)), 0) FROM images GROUP BY mime;", -1, &formatStatement, nil) == SQLITE_OK,
           let statement = formatStatement {
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW {
                let label = SessionDatabase.formatLabel(forMime: SessionDatabase.columnText(statement, 0) ?? "")
                let count = Int(sqlite3_column_int64(statement, 1))
                let bytes = Int(sqlite3_column_int64(statement, 2))
                formatTotals[label, default: 0] += count
                formatBytes[label, default: 0] += bytes
            }
        }
        let formatCounts = formatTotals
            .map { SessionStats.FormatCount(format: $0.key, imageCount: $0.value, bytes: formatBytes[$0.key] ?? 0) }
            .sorted { $0.imageCount != $1.imageCount ? $0.imageCount > $1.imageCount : $0.format < $1.format }

        return SessionStats(
            imageCount: imageCount,
            totalBytes: totalBytes,
            pageCount: pageCount,
            duplicatesSkipped: duplicatesSkipped,
            status2xx: status2xx,
            status3xx: status3xx,
            status4xx: status4xx,
            status5xx: status5xx,
            statusNone: statusNone,
            depthRows: depthRows,
            topHosts: Array(topHosts),
            formatCounts: formatCounts
        )
    }

    /// Every image host in the session with how many images came from it.
    func hostCounts() -> [String: Int] {
        guard let handle else { return [:] }
        var counts: [String: Int] = [:]
        var hostsStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT url FROM images;", -1, &hostsStatement, nil) == SQLITE_OK,
           let statement = hostsStatement {
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let urlString = SessionDatabase.columnText(statement, 0),
                      let host = URL(string: urlString)?.host?.lowercased(),
                      !host.isEmpty else { continue }
                let normalized = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                counts[normalized, default: 0] += 1
            }
        }
        return counts
    }

    /// Every image host in the session with how many bytes its images take up.
    func hostStorageBytes() -> [String: Int] {
        guard let handle else { return [:] }
        var totals: [String: Int] = [:]
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT url, byte_size FROM images;", -1, &statement, nil) == SQLITE_OK,
           let statement {
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let urlString = SessionDatabase.columnText(statement, 0),
                      let host = URL(string: urlString)?.host?.lowercased(),
                      !host.isEmpty else { continue }
                let normalized = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                let bytes = Int(sqlite3_column_int64(statement, 1))
                totals[normalized, default: 0] += max(0, bytes)
            }
        }
        return totals
    }

    /// Every page host in the session with how many pages were crawled on it.
    func hostPageCounts() -> [String: Int] {
        guard let handle else { return [:] }
        var counts: [String: Int] = [:]
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT url FROM pages;", -1, &statement, nil) == SQLITE_OK,
           let statement {
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let urlString = SessionDatabase.columnText(statement, 0),
                      let host = URL(string: urlString)?.host?.lowercased(),
                      !host.isEmpty else { continue }
                let normalized = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                counts[normalized, default: 0] += 1
            }
        }
        return counts
    }

    // MARK: - Lifecycle

    /// The thumbnails of the most recently saved images, newest first.
    func latestThumbnails(limit: Int) -> [Data] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT thumb FROM images ORDER BY id DESC LIMIT ?;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int(statement, 1, Int32(limit))
        var result: [Data] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let thumb = SessionDatabase.columnBlob(statement, 0)
            if !thumb.isEmpty {
                result.append(thumb)
            }
        }
        return result
    }

    func close() {
        if let handle {
            sqlite3_close(handle)
            self.handle = nil
        }
    }

    /// Replaces the tags of every given image with the provided labels.
    func setTags(ids: [Int64], tags: [String]) {
        guard let handle, !ids.isEmpty else { return }
        let normalized = Array(Set(tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })).sorted()
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")

        var deleteStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "DELETE FROM image_tags WHERE image_id IN (\(placeholders));", -1, &deleteStatement, nil) == SQLITE_OK,
           let statement = deleteStatement {
            defer { sqlite3_finalize(statement) }
            for (index, id) in ids.enumerated() {
                sqlite3_bind_int64(statement, Int32(index + 1), id)
            }
            sqlite3_step(statement)
        }

        guard !normalized.isEmpty else { return }
        var insertStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "INSERT OR IGNORE INTO image_tags(image_id, tag) VALUES(?, ?);", -1, &insertStatement, nil) == SQLITE_OK,
           let statement = insertStatement {
            defer { sqlite3_finalize(statement) }
            for id in ids {
                for tag in normalized {
                    sqlite3_reset(statement)
                    sqlite3_clear_bindings(statement)
                    sqlite3_bind_int64(statement, 1, id)
                    sqlite3_bind_text(statement, 2, tag, -1, sqliteTransient)
                    sqlite3_step(statement)
                }
            }
        }
    }

    func tags(for imageID: Int64) -> [String] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT tag FROM image_tags WHERE image_id = ? ORDER BY tag ASC;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, imageID)
        var result: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let tag = SessionDatabase.columnText(statement, 0) {
                result.append(tag)
            }
        }
        return result
    }

    /// Every tagged image with its address and content hash, so its tags can be
    /// carried over to an image that is crawled again later.
    func taggedImageIdentities() -> [TaggedImageIdentity] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = "SELECT i.id, i.url, IFNULL(i.hash, ''), t.tag FROM images i JOIN image_tags t ON t.image_id = i.id ORDER BY i.id ASC, t.tag ASC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [TaggedImageIdentity] = []
        var currentID: Int64?
        var currentURL = ""
        var currentHash = ""
        var currentTags: [String] = []
        func flush() {
            guard currentID != nil, !currentTags.isEmpty else { return }
            result.append(TaggedImageIdentity(url: currentURL, hash: currentHash, tags: currentTags))
        }
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let url = SessionDatabase.columnText(statement, 1) ?? ""
            let hash = SessionDatabase.columnText(statement, 2) ?? ""
            let tag = SessionDatabase.columnText(statement, 3) ?? ""
            if currentID != id {
                flush()
                currentID = id
                currentURL = url
                currentHash = hash
                currentTags = []
            }
            if !tag.isEmpty {
                currentTags.append(tag)
            }
        }
        flush()
        return result
    }

    /// Every image's tags keyed by image id.
    func allImageTags() -> [Int64: [String]] {
        guard let handle else { return [:] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT image_id, tag FROM image_tags ORDER BY image_id ASC, tag ASC;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [:] }
        defer { sqlite3_finalize(statement) }
        var result: [Int64: [String]] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            let imageID = sqlite3_column_int64(statement, 0)
            if let tag = SessionDatabase.columnText(statement, 1) {
                result[imageID, default: []].append(tag)
            }
        }
        return result
    }

    func allTags() -> [String] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT DISTINCT tag FROM image_tags ORDER BY tag ASC;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let tag = SessionDatabase.columnText(statement, 0) {
                result.append(tag)
            }
        }
        return result
    }

    /// The display label of each image's format, keyed by image id.
    func imageFormats() -> [Int64: String] {
        guard let handle else { return [:] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT id, IFNULL(mime, '') FROM images ORDER BY id ASC;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [:] }
        defer { sqlite3_finalize(statement) }
        var result: [Int64: String] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            let imageID = sqlite3_column_int64(statement, 0)
            let mime = SessionDatabase.columnText(statement, 1) ?? ""
            result[imageID] = SessionDatabase.formatLabel(forMime: mime)
        }
        return result
    }

    private static func formatLabel(forMime raw: String) -> String {
        let mime = raw.lowercased()
        if mime.contains("jpeg") || mime.contains("jpg") {
            return "JPEG"
        } else if mime.contains("png") {
            return "PNG"
        } else if mime.contains("gif") {
            return "GIF"
        } else if mime.contains("webp") {
            return "WebP"
        }
        return "Other"
    }

    /// The metadata of every saved image, in id order, for building an export archive.
    func exportRecords() -> [ImageExportRecord] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = "SELECT id, url, IFNULL(source_page, ''), IFNULL(mime, ''), IFNULL(byte_size, 0), IFNULL(width, 0), IFNULL(height, 0), IFNULL(favourite, 0) FROM images ORDER BY id ASC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [ImageExportRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append(ImageExportRecord(
                id: sqlite3_column_int64(statement, 0),
                url: SessionDatabase.columnText(statement, 1) ?? "",
                sourcePage: SessionDatabase.columnText(statement, 2) ?? "",
                mime: SessionDatabase.columnText(statement, 3) ?? "",
                byteSize: Int(sqlite3_column_int64(statement, 4)),
                width: Int(sqlite3_column_int64(statement, 5)),
                height: Int(sqlite3_column_int64(statement, 6)),
                favourite: sqlite3_column_int64(statement, 7) != 0
            ))
        }
        return result
    }

    /// Every tag colour stored in the session's metadata, keyed by tag name.
    func tagColors() -> [String: String] {
        guard let handle else { return [:] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT key, value FROM meta WHERE key LIKE 'tag_color:%';", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [:] }
        defer { sqlite3_finalize(statement) }
        var result: [String: String] = [:]
        let prefix = "tag_color:"
        while sqlite3_step(statement) == SQLITE_ROW {
            let key = SessionDatabase.columnText(statement, 0) ?? ""
            let value = SessionDatabase.columnText(statement, 1) ?? ""
            guard key.hasPrefix(prefix), !value.isEmpty else { continue }
            let tag = String(key.dropFirst(prefix.count))
            guard !tag.isEmpty else { continue }
            result[tag] = value
        }
        return result
    }

    /// How many images in the session carry at least one tag.
    func taggedImageCount() -> Int {
        guard let handle else { return 0 }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT COUNT(DISTINCT image_id) FROM image_tags;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    /// Every tag in the session with how many images carry it.
    func tagCounts() -> [(tag: String, count: Int)] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT tag, COUNT(*) FROM image_tags GROUP BY tag ORDER BY tag ASC;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [(tag: String, count: Int)] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let tag = SessionDatabase.columnText(statement, 0) {
                result.append((tag: tag, count: Int(sqlite3_column_int64(statement, 1))))
            }
        }
        return result
    }

    /// Every tag in the session with how many bytes its images take up.
    func tagStorageBytes() -> [String: Int] {
        guard let handle else { return [:] }
        var statement: OpaquePointer?
        let sql = "SELECT it.tag, SUM(IFNULL(i.byte_size, 0)) FROM image_tags it JOIN images i ON i.id = it.image_id GROUP BY it.tag;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { return [:] }
        defer { sqlite3_finalize(statement) }
        var totals: [String: Int] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            if let tag = SessionDatabase.columnText(statement, 0) {
                totals[tag] = max(0, Int(sqlite3_column_int64(statement, 1)))
            }
        }
        return totals
    }

    /// Renames a tag on every image carrying it, merging into an existing tag of the new name.
    func renameTag(_ old: String, to new: String) -> Int {
        guard let handle else { return 0 }
        let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, trimmed != old else { return 0 }

        var deleteStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "DELETE FROM image_tags WHERE tag = ? AND image_id IN (SELECT image_id FROM image_tags WHERE tag = ?);", -1, &deleteStatement, nil) == SQLITE_OK,
           let statement = deleteStatement {
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_text(statement, 1, old, -1, sqliteTransient)
            sqlite3_bind_text(statement, 2, trimmed, -1, sqliteTransient)
            sqlite3_step(statement)
        }

        var updateStatement: OpaquePointer?
        var changed = 0
        if sqlite3_prepare_v2(handle, "UPDATE image_tags SET tag = ? WHERE tag = ?;", -1, &updateStatement, nil) == SQLITE_OK,
           let statement = updateStatement {
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_text(statement, 1, trimmed, -1, sqliteTransient)
            sqlite3_bind_text(statement, 2, old, -1, sqliteTransient)
            sqlite3_step(statement)
            changed = Int(sqlite3_changes(handle))
        }
        return changed
    }

    /// Removes a tag from every image carrying it.
    func deleteTag(_ tag: String) -> Int {
        guard let handle else { return 0 }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "DELETE FROM image_tags WHERE tag = ?;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return 0 }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, tag, -1, sqliteTransient)
        sqlite3_step(statement)
        return Int(sqlite3_changes(handle))
    }

    /// Removes one tag from the given images, returning how many images lost it.
    func removeTag(_ tag: String, from ids: [Int64]) -> Int {
        guard let handle, !ids.isEmpty else { return 0 }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "DELETE FROM image_tags WHERE tag = ? AND image_id IN (\(placeholders));", -1, &statement, nil) == SQLITE_OK,
              let statement else { return 0 }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, tag, -1, sqliteTransient)
        for (index, id) in ids.enumerated() {
            sqlite3_bind_int64(statement, Int32(index + 2), id)
        }
        sqlite3_step(statement)
        return Int(sqlite3_changes(handle))
    }

    /// Removes the given images, both their metadata rows and their stored bytes,
    /// keeping a copy of each (metadata, bytes and tags) for restoring later.
    func deleteImages(ids: [Int64]) -> Int {
        guard let handle, !ids.isEmpty else { return 0 }
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        var removed = 0

        for id in ids {
            SessionDatabase.archiveImage(id, handle: handle, tags: tags(for: id))
        }

        var imageStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "DELETE FROM images WHERE id IN (\(placeholders));", -1, &imageStatement, nil) == SQLITE_OK,
           let statement = imageStatement {
            defer { sqlite3_finalize(statement) }
            for (index, id) in ids.enumerated() {
                sqlite3_bind_int64(statement, Int32(index + 1), id)
            }
            if sqlite3_step(statement) == SQLITE_DONE {
                removed = Int(sqlite3_changes(handle))
            }
        }

        var dataStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "DELETE FROM image_data WHERE image_id IN (\(placeholders));", -1, &dataStatement, nil) == SQLITE_OK,
           let statement = dataStatement {
            defer { sqlite3_finalize(statement) }
            for (index, id) in ids.enumerated() {
                sqlite3_bind_int64(statement, Int32(index + 1), id)
            }
            sqlite3_step(statement)
        }

        var tagsStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "DELETE FROM image_tags WHERE image_id IN (\(placeholders));", -1, &tagsStatement, nil) == SQLITE_OK,
           let statement = tagsStatement {
            defer { sqlite3_finalize(statement) }
            for (index, id) in ids.enumerated() {
                sqlite3_bind_int64(statement, Int32(index + 1), id)
            }
            sqlite3_step(statement)
        }
        return removed
    }

    private static func archiveImage(_ id: Int64, handle: OpaquePointer, tags: [String]) {
        var selectStatement: OpaquePointer?
        let selectSQL = "SELECT i.url, IFNULL(i.source_page,''), IFNULL(i.mime,''), IFNULL(i.byte_size,0), IFNULL(i.width,0), IFNULL(i.height,0), i.thumb, i.hash, IFNULL(i.favourite,0), IFNULL(i.created_at,0), IFNULL(d.data, X'') FROM images i LEFT JOIN image_data d ON d.image_id = i.id WHERE i.id = ?;"
        guard sqlite3_prepare_v2(handle, selectSQL, -1, &selectStatement, nil) == SQLITE_OK, let select = selectStatement else { return }
        defer { sqlite3_finalize(select) }
        sqlite3_bind_int64(select, 1, id)
        guard sqlite3_step(select) == SQLITE_ROW else { return }
        let url = columnText(select, 0) ?? ""
        let sourcePage = columnText(select, 1) ?? ""
        let mime = columnText(select, 2) ?? ""
        let byteSize = sqlite3_column_int64(select, 3)
        let width = sqlite3_column_int64(select, 4)
        let height = sqlite3_column_int64(select, 5)
        let thumb = columnBlob(select, 6)
        let hash = columnText(select, 7)
        let favourite = sqlite3_column_int64(select, 8)
        let createdAt = sqlite3_column_double(select, 9)
        let data = columnBlob(select, 10)
        let tagsJSON = (try? JSONEncoder().encode(tags)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"

        var insertStatement: OpaquePointer?
        let insertSQL = "INSERT INTO deleted_images(url, source_page, mime, byte_size, width, height, thumb, hash, favourite, created_at, deleted_at, data, tags) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?);"
        guard sqlite3_prepare_v2(handle, insertSQL, -1, &insertStatement, nil) == SQLITE_OK, let insert = insertStatement else { return }
        defer { sqlite3_finalize(insert) }
        sqlite3_bind_text(insert, 1, url, -1, sqliteTransient)
        sqlite3_bind_text(insert, 2, sourcePage, -1, sqliteTransient)
        sqlite3_bind_text(insert, 3, mime, -1, sqliteTransient)
        sqlite3_bind_int64(insert, 4, byteSize)
        sqlite3_bind_int64(insert, 5, width)
        sqlite3_bind_int64(insert, 6, height)
        thumb.withUnsafeBytes { buffer in
            _ = sqlite3_bind_blob(insert, 7, buffer.baseAddress, Int32(thumb.count), sqliteTransient)
        }
        if let hash {
            sqlite3_bind_text(insert, 8, hash, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(insert, 8)
        }
        sqlite3_bind_int64(insert, 9, favourite)
        sqlite3_bind_double(insert, 10, createdAt)
        sqlite3_bind_double(insert, 11, Date().timeIntervalSince1970)
        data.withUnsafeBytes { buffer in
            _ = sqlite3_bind_blob(insert, 12, buffer.baseAddress, Int32(data.count), sqliteTransient)
        }
        sqlite3_bind_text(insert, 13, tagsJSON, -1, sqliteTransient)
        sqlite3_step(insert)
    }

    func deletedImages() -> [DeletedImageRecord] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = "SELECT id, url, width, height, byte_size, thumb, deleted_at, IFNULL(source_page, '') FROM deleted_images ORDER BY deleted_at DESC, id DESC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [DeletedImageRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let url = SessionDatabase.columnText(statement, 1) ?? ""
            let width = Int(sqlite3_column_int64(statement, 2))
            let height = Int(sqlite3_column_int64(statement, 3))
            let byteSize = Int(sqlite3_column_int64(statement, 4))
            let thumb = SessionDatabase.columnBlob(statement, 5)
            let deletedAt = sqlite3_column_double(statement, 6)
            let sourcePage = SessionDatabase.columnText(statement, 7) ?? ""
            result.append(DeletedImageRecord(id: id, url: url, sourcePage: sourcePage, width: width, height: height, byteSize: byteSize, thumbData: thumb, deletedAt: deletedAt))
        }
        return result
    }

    /// Puts a deleted image back into the gallery with its bytes, favourite flag and tags.
    @discardableResult
    func restoreDeletedImage(id: Int64) -> Bool {
        guard let handle else { return false }
        var selectStatement: OpaquePointer?
        let sql = "SELECT url, source_page, mime, byte_size, width, height, thumb, hash, favourite, created_at, data, tags FROM deleted_images WHERE id = ?;"
        guard sqlite3_prepare_v2(handle, sql, -1, &selectStatement, nil) == SQLITE_OK, let select = selectStatement else { return false }
        defer { sqlite3_finalize(select) }
        sqlite3_bind_int64(select, 1, id)
        guard sqlite3_step(select) == SQLITE_ROW else { return false }
        let url = SessionDatabase.columnText(select, 0) ?? ""
        let sourcePage = SessionDatabase.columnText(select, 1) ?? ""
        let mime = SessionDatabase.columnText(select, 2) ?? ""
        let byteSize = sqlite3_column_int64(select, 3)
        let width = sqlite3_column_int64(select, 4)
        let height = sqlite3_column_int64(select, 5)
        let thumb = SessionDatabase.columnBlob(select, 6)
        let hash = SessionDatabase.columnText(select, 7)
        let favourite = sqlite3_column_int64(select, 8)
        let createdAt = sqlite3_column_double(select, 9)
        let data = SessionDatabase.columnBlob(select, 10)
        let tagsJSON = SessionDatabase.columnText(select, 11) ?? "[]"

        var restored = false
        var insertStatement: OpaquePointer?
        let insertSQL = "INSERT OR IGNORE INTO images(url, source_page, mime, byte_size, width, height, thumb, hash, favourite, created_at) VALUES(?,?,?,?,?,?,?,?,?,?);"
        if sqlite3_prepare_v2(handle, insertSQL, -1, &insertStatement, nil) == SQLITE_OK, let insert = insertStatement {
            defer { sqlite3_finalize(insert) }
            sqlite3_bind_text(insert, 1, url, -1, sqliteTransient)
            sqlite3_bind_text(insert, 2, sourcePage, -1, sqliteTransient)
            sqlite3_bind_text(insert, 3, mime, -1, sqliteTransient)
            sqlite3_bind_int64(insert, 4, byteSize)
            sqlite3_bind_int64(insert, 5, width)
            sqlite3_bind_int64(insert, 6, height)
            thumb.withUnsafeBytes { buffer in
                _ = sqlite3_bind_blob(insert, 7, buffer.baseAddress, Int32(thumb.count), sqliteTransient)
            }
            if let hash {
                sqlite3_bind_text(insert, 8, hash, -1, sqliteTransient)
            } else {
                sqlite3_bind_null(insert, 8)
            }
            sqlite3_bind_int64(insert, 9, favourite)
            sqlite3_bind_double(insert, 10, createdAt)
            if sqlite3_step(insert) == SQLITE_DONE, sqlite3_changes(handle) > 0 {
                restored = true
                let newID = sqlite3_last_insert_rowid(handle)

                var dataStatement: OpaquePointer?
                if sqlite3_prepare_v2(handle, "INSERT OR REPLACE INTO image_data(image_id, data) VALUES(?, ?);", -1, &dataStatement, nil) == SQLITE_OK, let dataStmt = dataStatement {
                    defer { sqlite3_finalize(dataStmt) }
                    sqlite3_bind_int64(dataStmt, 1, newID)
                    data.withUnsafeBytes { buffer in
                        _ = sqlite3_bind_blob(dataStmt, 2, buffer.baseAddress, Int32(data.count), sqliteTransient)
                    }
                    sqlite3_step(dataStmt)
                }

                if let tagData = tagsJSON.data(using: .utf8),
                   let tags = try? JSONDecoder().decode([String].self, from: tagData),
                   !tags.isEmpty {
                    var tagStatement: OpaquePointer?
                    if sqlite3_prepare_v2(handle, "INSERT OR IGNORE INTO image_tags(image_id, tag) VALUES(?, ?);", -1, &tagStatement, nil) == SQLITE_OK, let tagStmt = tagStatement {
                        defer { sqlite3_finalize(tagStmt) }
                        for tag in tags {
                            sqlite3_reset(tagStmt)
                            sqlite3_clear_bindings(tagStmt)
                            sqlite3_bind_int64(tagStmt, 1, newID)
                            sqlite3_bind_text(tagStmt, 2, tag, -1, sqliteTransient)
                            sqlite3_step(tagStmt)
                        }
                    }
                }
            }
        }

        var deleteStatement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "DELETE FROM deleted_images WHERE id = ?;", -1, &deleteStatement, nil) == SQLITE_OK, let deleteStmt = deleteStatement {
            defer { sqlite3_finalize(deleteStmt) }
            sqlite3_bind_int64(deleteStmt, 1, id)
            sqlite3_step(deleteStmt)
        }
        return restored
    }

    func clearDeletedImages() {
        guard let handle else { return }
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(handle, "DELETE FROM deleted_images;", -1, &statement, nil) == SQLITE_OK, let stmt = statement {
            defer { sqlite3_finalize(stmt) }
            sqlite3_step(stmt)
        }
    }

    /// Removes every recently deleted image that was deleted before the given
    /// date for good, returning how many were removed.
    @discardableResult
    func clearDeletedImages(olderThan cutoff: Date) -> Int {
        guard let handle else { return 0 }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "DELETE FROM deleted_images WHERE deleted_at < ?;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return 0 }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, cutoff.timeIntervalSince1970)
        guard sqlite3_step(statement) == SQLITE_DONE else { return 0 }
        return Int(sqlite3_changes(handle))
    }

    /// The metadata of every deleted image, in id order, for building an export archive.
    func deletedExportRecords() -> [DeletedExportRecord] {
        guard let handle else { return [] }
        var statement: OpaquePointer?
        let sql = "SELECT id, url, IFNULL(source_page,''), IFNULL(mime,''), IFNULL(byte_size,0), IFNULL(width,0), IFNULL(height,0), IFNULL(deleted_at,0), IFNULL(favourite, 0) FROM deleted_images ORDER BY id;"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [DeletedExportRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let url = SessionDatabase.columnText(statement, 1) ?? ""
            let sourcePage = SessionDatabase.columnText(statement, 2) ?? ""
            let mime = SessionDatabase.columnText(statement, 3) ?? ""
            let byteSize = Int(sqlite3_column_int64(statement, 4))
            let width = Int(sqlite3_column_int64(statement, 5))
            let height = Int(sqlite3_column_int64(statement, 6))
            let deletedAt = sqlite3_column_double(statement, 7)
            let favourite = sqlite3_column_int64(statement, 8) != 0
            result.append(DeletedExportRecord(id: id, url: url, sourcePage: sourcePage, mime: mime, byteSize: byteSize, width: width, height: height, deletedAt: deletedAt, favourite: favourite))
        }
        return result
    }

    /// The tags of every deleted image, keyed by its id, for building an export archive.
    func deletedImageTags() -> [Int64: [String]] {
        guard let handle else { return [:] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT id, tags FROM deleted_images;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return [:] }
        defer { sqlite3_finalize(statement) }
        var result: [Int64: [String]] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = sqlite3_column_int64(statement, 0)
            let json = SessionDatabase.columnText(statement, 1) ?? "[]"
            if let data = json.data(using: .utf8),
               let tags = try? JSONDecoder().decode([String].self, from: data),
               !tags.isEmpty {
                result[id] = tags
            }
        }
        return result
    }

    /// Stores an image straight into the recently deleted list, used when an
    /// imported archive carries images that had been deleted before export.
    func insertDeletedImage(url: String, sourcePage: String, mime: String, byteSize: Int, width: Int, height: Int, thumb: Data, hash: String?, favourite: Bool, createdAt: Double, deletedAt: Double, data: Data, tags: [String]) {
        guard let handle else { return }
        let tagsJSON = (try? JSONEncoder().encode(tags)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        var statement: OpaquePointer?
        let sql = "INSERT INTO deleted_images(url, source_page, mime, byte_size, width, height, thumb, hash, favourite, created_at, deleted_at, data, tags) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?);"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, url, -1, sqliteTransient)
        sqlite3_bind_text(statement, 2, sourcePage, -1, sqliteTransient)
        sqlite3_bind_text(statement, 3, mime, -1, sqliteTransient)
        sqlite3_bind_int64(statement, 4, Int64(byteSize))
        sqlite3_bind_int64(statement, 5, Int64(width))
        sqlite3_bind_int64(statement, 6, Int64(height))
        thumb.withUnsafeBytes { buffer in
            _ = sqlite3_bind_blob(statement, 7, buffer.baseAddress, Int32(thumb.count), sqliteTransient)
        }
        if let hash {
            sqlite3_bind_text(statement, 8, hash, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(statement, 8)
        }
        sqlite3_bind_int64(statement, 9, favourite ? 1 : 0)
        sqlite3_bind_double(statement, 10, createdAt)
        sqlite3_bind_double(statement, 11, deletedAt)
        data.withUnsafeBytes { buffer in
            _ = sqlite3_bind_blob(statement, 12, buffer.baseAddress, Int32(data.count), sqliteTransient)
        }
        sqlite3_bind_text(statement, 13, tagsJSON, -1, sqliteTransient)
        sqlite3_step(statement)
    }

    /// The stored bytes of a deleted image, kept for exporting it.
    func deletedImageData(id: Int64) -> Data? {
        guard let handle else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT data FROM deleted_images WHERE id = ?;", -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, id)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return SessionDatabase.columnBlob(statement, 0)
    }

    /// Removes one deleted image for good, so it can no longer be restored.
    @discardableResult
    func removeDeletedImage(id: Int64) -> Bool {
        guard let handle else { return false }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "DELETE FROM deleted_images WHERE id = ?;", -1, &statement, nil) == SQLITE_OK, let stmt = statement else { return false }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        sqlite3_step(stmt)
        return sqlite3_changes(handle) > 0
    }

    /// Records the URLs (and hashes) a session already holds in a fresh database,
    /// without storing any bytes, so a crawl into it skips everything stored.
    func seedExistingImages(_ entries: [(url: String, hash: String?)]) {
        guard let handle, !entries.isEmpty else { return }
        try? SessionDatabase.run(handle, "BEGIN TRANSACTION;")
        var statement: OpaquePointer?
        let sql = "INSERT OR IGNORE INTO images(url, source_page, mime, byte_size, width, height, hash, created_at) VALUES(?, '', '', 0, 0, 0, ?, ?);"
        if sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement {
            defer { sqlite3_finalize(statement) }
            let now = Date().timeIntervalSince1970
            for entry in entries {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                sqlite3_bind_text(statement, 1, entry.url, -1, sqliteTransient)
                if let hash = entry.hash, !hash.isEmpty {
                    sqlite3_bind_text(statement, 2, hash, -1, sqliteTransient)
                } else {
                    sqlite3_bind_null(statement, 2)
                }
                sqlite3_bind_double(statement, 3, now)
                sqlite3_step(statement)
            }
        }
        try? SessionDatabase.run(handle, "COMMIT;")
    }

    func hasImage(url: String) -> Bool {
        guard let handle else { return false }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT 1 FROM images WHERE url = ? LIMIT 1;", -1, &statement, nil) == SQLITE_OK, let statement else { return false }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, url, -1, sqliteTransient)
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private func hashExists(_ hash: String) -> Bool {
        guard let handle else { return false }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT 1 FROM images WHERE hash = ? LIMIT 1;", -1, &statement, nil) == SQLITE_OK, let statement else { return false }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, hash, -1, sqliteTransient)
        return sqlite3_step(statement) == SQLITE_ROW
    }

    // MARK: - Helpers

    private func scalar(_ sql: String) -> Int {
        guard let handle else { return 0 }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return 0 }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(statement, 0))
    }

    private static func columnText(_ statement: OpaquePointer?, _ index: Int32) -> String? {
        guard let text = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: text)
    }

    private static func columnBlob(_ statement: OpaquePointer?, _ index: Int32) -> Data {
        let count = Int(sqlite3_column_bytes(statement, index))
        guard count > 0, let pointer = sqlite3_column_blob(statement, index) else { return Data() }
        return Data(bytes: pointer, count: count)
    }
}
