//
//  SitemapImporter.swift
//  Image Crawler
//
//  Reads a sitemap.xml (or a sitemap index) and returns its page addresses.
//

import Foundation
import Compression

struct SitemapImportResult: Sendable {
    let pageURLs: [URL]
    let sitemapCount: Int
}

enum SitemapImportError: Error, LocalizedError {
    case invalidAddress
    case unreadable(String)
    case noURLs

    var errorDescription: String? {
        switch self {
        case .invalidAddress:
            return "Enter a valid http or https sitemap address."
        case .unreadable(let message):
            return message
        case .noURLs:
            return "The sitemap holds no usable page addresses."
        }
    }
}

enum SitemapImporter {
    private static let maxSitemaps = 30
    private static let maxPageURLs = 5000
    private static let maxBytes = 10 * 1024 * 1024

    /// Downloads the sitemap at the address, follows any sitemap index files it
    /// points at, and returns every page URL found.
    static func importPageURLs(from address: String, userAgent: String) async throws -> SitemapImportResult {
        guard let start = normalizedAddress(address) else {
            throw SitemapImportError.invalidAddress
        }
        var pending: [(url: URL, depth: Int)] = [(start, 0)]
        var visited = Set<String>()
        var pageURLs: [URL] = []
        var seenPages = Set<String>()
        var sitemapCount = 0

        while !pending.isEmpty {
            let next = pending.removeFirst()
            guard visited.insert(next.url.absoluteString).inserted else { continue }
            guard sitemapCount < maxSitemaps else { break }
            sitemapCount += 1

            let data: Data
            do {
                data = try await fetch(next.url, userAgent: userAgent)
            } catch let error as SitemapImportError {
                if sitemapCount == 1 { throw error }
                continue
            }

            guard let parsed = parse(data) else {
                if sitemapCount == 1 {
                    throw SitemapImportError.unreadable("The file at that address is not a readable sitemap.xml.")
                }
                continue
            }

            if parsed.isIndex {
                guard next.depth < 2 else { continue }
                for location in parsed.locations {
                    guard pending.count < maxSitemaps else { break }
                    if let child = resolve(location, base: next.url) {
                        pending.append((child, next.depth + 1))
                    }
                }
            } else {
                for location in parsed.locations {
                    guard let url = resolve(location, base: next.url) else { continue }
                    if seenPages.insert(url.absoluteString).inserted {
                        pageURLs.append(url)
                        if pageURLs.count >= maxPageURLs { break }
                    }
                }
            }
        }

        guard !pageURLs.isEmpty else { throw SitemapImportError.noURLs }
        return SitemapImportResult(pageURLs: pageURLs, sitemapCount: sitemapCount)
    }

    // MARK: - Network

    private static func fetch(_ url: URL, userAgent: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/xml, text/xml, */*;q=0.8", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw SitemapImportError.unreadable("The sitemap could not be downloaded: \(error.localizedDescription)")
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SitemapImportError.unreadable("The sitemap could not be downloaded (HTTP \(http.statusCode)).")
        }
        if let inflated = gunzipped(data) {
            guard inflated.count <= maxBytes else {
                throw SitemapImportError.unreadable("The sitemap is too large to import.")
            }
            return inflated
        }
        guard data.count <= maxBytes else {
            throw SitemapImportError.unreadable("The sitemap is too large to import.")
        }
        return data
    }

    // MARK: - Parsing

    private struct ParsedSitemap {
        let isIndex: Bool
        let locations: [String]
    }

    private static func parse(_ data: Data) -> ParsedSitemap? {
        let delegate = SitemapParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        let finished = parser.parse()
        guard finished, delegate.isSitemap else { return nil }
        return ParsedSitemap(isIndex: delegate.isIndex, locations: delegate.locations)
    }

    private final class SitemapParserDelegate: NSObject, XMLParserDelegate {
        var isIndex = false
        var isSitemap = false
        var locations: [String] = []
        private var depth = 0
        private var capturingLoc = false
        private var buffer = ""

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            depth += 1
            if depth == 1 {
                switch elementName.lowercased() {
                case "sitemapindex":
                    isIndex = true
                    isSitemap = true
                case "urlset":
                    isIndex = false
                    isSitemap = true
                default:
                    isSitemap = false
                    parser.abortParsing()
                    return
                }
            }
            if elementName.lowercased() == "loc" {
                capturingLoc = true
                buffer = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard capturingLoc else { return }
            buffer += string
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            depth -= 1
            guard elementName.lowercased() == "loc", capturingLoc else { return }
            capturingLoc = false
            let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                locations.append(value)
            }
            buffer = ""
        }
    }

    // MARK: - Addresses

    private static func normalizedAddress(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    private static func resolve(_ location: String, base: URL) -> URL? {
        let trimmed = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let url: URL?
        if let absolute = URL(string: trimmed), absolute.scheme != nil {
            url = absolute
        } else {
            url = URL(string: trimmed, relativeTo: base)?.absoluteURL
        }
        guard let url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    // MARK: - Gzip

    /// Inflates a gzip file (a .xml.gz sitemap) into its XML bytes.
    private static func gunzipped(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 0x08 else { return nil }
        let flags = bytes[3]
        var offset = 10
        if flags & 0x04 != 0 {
            guard offset + 2 <= bytes.count else { return nil }
            let extraLength = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            offset += 2 + extraLength
        }
        if flags & 0x08 != 0 {
            while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x10 != 0 {
            while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x02 != 0 { offset += 2 }
        guard offset < bytes.count else { return nil }
        let payload = Data(bytes[offset...])
        return inflate(payload)
    }

    private static func inflate(_ payload: Data) -> Data? {
        let streamPointer = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPointer.deallocate() }
        guard compression_stream_init(streamPointer, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            return nil
        }
        defer { compression_stream_destroy(streamPointer) }

        let chunkSize = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { buffer.deallocate() }

        var output = Data()
        var failed = false
        payload.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else {
                failed = true
                return
            }
            streamPointer.pointee.src_ptr = base
            streamPointer.pointee.src_size = payload.count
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
                        failed = true
                        return
                    }
                default:
                    failed = true
                    return
                }
            }
        }
        return failed ? nil : output
    }
}
