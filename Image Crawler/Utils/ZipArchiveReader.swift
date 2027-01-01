//
//  ZipArchiveReader.swift
//  Image Crawler
//
//  Reads a .zip archive where it lies: the central directory lists every
//  entry, and each one is inflated with Compression when its bytes are asked
//  for, so a large archive is never unpacked to disk or held whole in memory.
//

import Foundation
import Compression

enum ZipArchiveError: Error, LocalizedError {
    case notArchive
    case unreadable
    case corrupt
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .notArchive:
            return "This file is not a ZIP archive."
        case .unreadable:
            return "The file could not be opened."
        case .corrupt:
            return "This ZIP archive is damaged and cannot be read."
        case .unsupported(let message):
            return message
        }
    }
}

final class ZipArchiveReader {
    struct Entry {
        let path: String
        let method: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    private let data: Data
    private var entries: [String: Entry] = [:]
    private(set) var paths: [String] = []

    init(url: URL) throws {
        let fileData: Data
        do {
            fileData = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw ZipArchiveError.unreadable
        }
        self.data = fileData
        try loadCentralDirectory()
    }

    func contains(_ path: String) -> Bool {
        entries[path] != nil
    }

    /// The uncompressed size of one entry, or nil when the archive has no such entry.
    func size(forPath path: String) -> Int? {
        entries[path]?.uncompressedSize
    }

    /// The bytes of one entry, or nil when the archive has no such entry.
    func data(forPath path: String) throws -> Data? {
        guard let entry = entries[path] else { return nil }
        return try read(entry)
    }

    // MARK: - Central directory

    private func loadCentralDirectory() throws {
        let count = data.count
        guard count >= 22 else { throw ZipArchiveError.notArchive }
        let searchStart = count - min(count, 22 + 65_535)
        var endOffset: Int?
        var cursor = count - 22
        while cursor >= searchStart {
            if try uint32(at: cursor) == 0x06054b50 {
                endOffset = cursor
                break
            }
            cursor -= 1
        }
        guard let eocd = endOffset else { throw ZipArchiveError.notArchive }

        let entryCount = Int(try uint16(at: eocd + 10))
        let directorySize = Int(try uint32(at: eocd + 12))
        let directoryOffset = Int(try uint32(at: eocd + 16))
        if entryCount == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF {
            throw ZipArchiveError.unsupported("This ZIP archive is too large to import.")
        }
        guard directoryOffset >= 0, directorySize >= 0, directoryOffset + directorySize <= count else {
            throw ZipArchiveError.corrupt
        }

        var position = directoryOffset
        let end = directoryOffset + directorySize
        for _ in 0..<entryCount {
            guard position + 46 <= end, try uint32(at: position) == 0x02014b50 else {
                throw ZipArchiveError.corrupt
            }
            let method = try uint16(at: position + 10)
            let compressedSize = Int(try uint32(at: position + 20))
            let uncompressedSize = Int(try uint32(at: position + 24))
            let nameLength = Int(try uint16(at: position + 28))
            let extraLength = Int(try uint16(at: position + 30))
            let commentLength = Int(try uint16(at: position + 32))
            let localOffset = Int(try uint32(at: position + 42))
            let nameStart = position + 46
            guard nameStart + nameLength <= end else { throw ZipArchiveError.corrupt }

            let nameData = data.subdata(in: nameStart..<(nameStart + nameLength))
            let rawName = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1)
                ?? ""
            let path = ZipArchiveReader.normalizedPath(rawName)
            position = nameStart + nameLength + extraLength + commentLength

            guard !path.isEmpty, !path.hasSuffix("/") else { continue }
            entries[path] = Entry(
                path: path,
                method: method,
                compressedSize: compressedSize,
                uncompressedSize: uncompressedSize,
                localHeaderOffset: localOffset
            )
            paths.append(path)
        }
    }

    private static func normalizedPath(_ raw: String) -> String {
        var path = raw.replacingOccurrences(of: "\\", with: "/")
        while path.hasPrefix("./") {
            path.removeFirst(2)
        }
        while path.hasPrefix("/") {
            path.removeFirst(1)
        }
        return path
    }

    // MARK: - Entry bytes

    private func read(_ entry: Entry) throws -> Data {
        let total = data.count
        let header = entry.localHeaderOffset
        guard header >= 0, header + 30 <= total, try uint32(at: header) == 0x04034b50 else {
            throw ZipArchiveError.corrupt
        }
        let nameLength = Int(try uint16(at: header + 26))
        let extraLength = Int(try uint16(at: header + 28))
        let start = header + 30 + nameLength + extraLength
        guard entry.compressedSize >= 0, start >= 0, start + entry.compressedSize <= total else {
            throw ZipArchiveError.corrupt
        }
        let range = start..<(start + entry.compressedSize)
        switch entry.method {
        case 0:
            return data.subdata(in: range)
        case 8:
            return try inflate(range: range, expectedSize: entry.uncompressedSize)
        default:
            throw ZipArchiveError.unsupported("This archive uses a compression method that cannot be read.")
        }
    }

    private func inflate(range: Range<Int>, expectedSize: Int) throws -> Data {
        guard !range.isEmpty else { return Data() }
        let streamPointer = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPointer.deallocate() }
        guard compression_stream_init(streamPointer, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw ZipArchiveError.corrupt
        }
        defer { compression_stream_destroy(streamPointer) }

        let chunkSize = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { buffer.deallocate() }

        var output = Data()
        if expectedSize > 0 {
            output.reserveCapacity(expectedSize)
        }

        try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else {
                throw ZipArchiveError.corrupt
            }
            streamPointer.pointee.src_ptr = base.advanced(by: range.lowerBound)
            streamPointer.pointee.src_size = range.count
            while true {
                streamPointer.pointee.dst_ptr = buffer
                streamPointer.pointee.dst_size = chunkSize
                let status = compression_stream_process(streamPointer, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - streamPointer.pointee.dst_size
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
                switch status {
                case COMPRESSION_STATUS_END:
                    return
                case COMPRESSION_STATUS_OK:
                    if streamPointer.pointee.src_size == 0 && produced == 0 {
                        throw ZipArchiveError.corrupt
                    }
                default:
                    throw ZipArchiveError.corrupt
                }
            }
        }
        return output
    }

    // MARK: - Bytes

    private func byte(at offset: Int) throws -> UInt8 {
        guard offset >= 0, offset + 1 <= data.count else { throw ZipArchiveError.corrupt }
        return data[data.startIndex + offset]
    }

    private func uint16(at offset: Int) throws -> UInt16 {
        let low = UInt16(try byte(at: offset))
        let high = UInt16(try byte(at: offset + 1))
        return low | (high << 8)
    }

    private func uint32(at offset: Int) throws -> UInt32 {
        let b0 = UInt32(try byte(at: offset))
        let b1 = UInt32(try byte(at: offset + 1))
        let b2 = UInt32(try byte(at: offset + 2))
        let b3 = UInt32(try byte(at: offset + 3))
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}
