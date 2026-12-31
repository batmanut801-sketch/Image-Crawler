//
//  CrawlSettings.swift
//  Image Crawler
//

import Foundation
import Combine

struct CrawlSettings: Codable, Equatable {
    var maxDepth: Int = 2
    var maxPages: Int = 120
    var maxImages: Int = 400
    var concurrency: Int = 6
    var requestTimeout: Double = 15
    var sameHostOnly: Bool = true
    var stayInsideStartFolder: Bool = false
    var includeTermsText: String = ""
    var excludeTermsText: String = ""
    var allowCrossHostImages: Bool = true
    var minImageBytes: Int = 2048
    var minImageSide: Int = 0
    var userAgent: String = CrawlSettings.defaultUserAgent

    static let defaultUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    var includeTerms: [String] { CrawlSettings.terms(from: includeTermsText) }
    var excludeTerms: [String] { CrawlSettings.terms(from: excludeTermsText) }

    static func terms(from text: String) -> [String] {
        text.split(whereSeparator: { ",\n;".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    var summary: String {
        "Depth \(maxDepth) · \(concurrency) threads · \(maxPages) pages"
    }
}

final class SettingsStore: ObservableObject {
    @Published var settings: CrawlSettings {
        didSet { save() }
    }

    private static let storageKey = "imagecrawler.settings.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: SettingsStore.storageKey),
           let decoded = try? JSONDecoder().decode(CrawlSettings.self, from: data) {
            settings = decoded
        } else {
            settings = CrawlSettings()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: SettingsStore.storageKey)
    }

    func resetToDefaults() {
        settings = CrawlSettings()
    }
}
