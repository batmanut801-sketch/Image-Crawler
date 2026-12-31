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
}

struct SessionSummary: Identifiable, Hashable {
    let id: String
    let name: String
    let startURL: String
    let createdAt: Date
    let imageCount: Int
    let pageCount: Int
    let coverThumb: Data?

    var host: String {
        URL(string: startURL)?.host ?? startURL
    }
}
