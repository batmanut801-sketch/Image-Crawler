//
//  ImageRecord.swift
//  Image Crawler
//

import Foundation

struct ImageRecord: Identifiable, Hashable {
    let id: Int64
    let url: String
    let sourcePage: String
    let width: Int
    let height: Int
    let byteSize: Int
    let thumbData: Data
    let createdAt: Double
    var favourite: Bool = false
}

struct DeletedImageRecord: Identifiable, Hashable {
    let id: Int64
    let url: String
    let sourcePage: String
    let width: Int
    let height: Int
    let byteSize: Int
    let thumbData: Data
    let deletedAt: Double
}

struct PageRecord: Identifiable, Hashable {
    let url: String
    let depth: Int
    let status: Int
    let imageCount: Int
    let crawledAt: Double
    let title: String?

    var id: String { url }

    var hasTitle: Bool {
        !(title ?? "").isEmpty
    }

    var displayTitle: String {
        if hasTitle, let title {
            return title
        }
        return url
    }

    var host: String {
        URL(string: url)?.host ?? url
    }
}

struct SessionSummary: Identifiable, Hashable {
    let id: String
    let name: String
    let startURL: String
    let createdAt: Date
    let imageCount: Int
    let pageCount: Int
    let coverThumb: Data?
    var pinned: Bool = false
    var storageBytes: Int = 0
    var hasNote: Bool = false
    var noteText: String = ""
    var favouriteCount: Int = 0
    var deletedCount: Int = 0
    var deletedBytes: Int = 0
    var locked: Bool = false
    var durationSeconds: Double? = nil

    var host: String {
        URL(string: startURL)?.host ?? startURL
    }

    var durationText: String? {
        guard let durationSeconds, durationSeconds >= 0 else { return nil }
        return SessionSummary.formatDuration(durationSeconds)
    }

    static func formatDuration(_ seconds: Double) -> String {
        guard seconds > 0 else { return "0s" }
        let total = Int(seconds.rounded())
        guard total > 0 else { return "< 1s" }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours)h") }
        if minutes > 0 { parts.append("\(minutes)m") }
        parts.append("\(secs)s")
        return parts.joined(separator: " ")
    }
}
