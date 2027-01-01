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

    var host: String {
        URL(string: startURL)?.host ?? startURL
    }
}
