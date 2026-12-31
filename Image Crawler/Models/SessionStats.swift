//
//  SessionStats.swift
//  Image Crawler
//

import Foundation

struct SessionStats: Sendable {
    struct DepthRow: Identifiable, Hashable {
        let depth: Int
        let pageCount: Int
        let imageCount: Int

        var id: Int { depth }
    }

    struct HostCount: Identifiable, Hashable {
        let host: String
        let imageCount: Int

        var id: String { host }
    }

    struct FormatCount: Identifiable, Hashable {
        let format: String
        let imageCount: Int
        let bytes: Int

        var id: String { format }
    }

    var imageCount: Int
    var totalBytes: Int
    var pageCount: Int
    var duplicatesSkipped: Int
    var status2xx: Int
    var status3xx: Int
    var status4xx: Int
    var status5xx: Int
    var statusNone: Int
    var depthRows: [DepthRow]
    var topHosts: [HostCount]
    var formatCounts: [FormatCount]

    static let empty = SessionStats(
        imageCount: 0,
        totalBytes: 0,
        pageCount: 0,
        duplicatesSkipped: 0,
        status2xx: 0,
        status3xx: 0,
        status4xx: 0,
        status5xx: 0,
        statusNone: 0,
        depthRows: [],
        topHosts: [],
        formatCounts: []
    )
}
