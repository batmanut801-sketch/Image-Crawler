//
//  ImageLinkChecker.swift
//  Image Crawler
//
//  Asks the network whether an image address still responds, so a session's
//  broken image links can be listed.
//

import Foundation

enum ImageLinkChecker {
    /// The records whose addresses can be checked over the network.
    static func checkableRecords(_ records: [ImageRecord]) -> [ImageRecord] {
        records.filter { record in
            guard let scheme = URL(string: record.url)?.scheme?.lowercased() else { return false }
            return scheme == "http" || scheme == "https"
        }
    }

    /// Returns nil when the address still responds, or a short reason when it fails.
    static func check(urlString: String, session: URLSession) async -> String? {
        guard let url = URL(string: urlString) else { return "Invalid address" }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        request.setValue(CrawlSettings.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.6", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return "No response" }
            if (200..<400).contains(http.statusCode) { return nil }
            return "HTTP \(http.statusCode)"
        } catch {
            return error.localizedDescription
        }
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: configuration)
    }
}
