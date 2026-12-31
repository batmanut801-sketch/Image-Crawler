//
//  CrawlSettings.swift
//  Image Crawler
//

import Foundation
import Combine

struct CrawlSettings: Codable, Equatable {
    var maxDepth: Int = 2
    var maxPages: Int = 120
    var maxPagesPerHost: Int = 0
    var maxImages: Int = 400
    var maxImagesPerPage: Int = 0
    var concurrency: Int = 6
    var requestTimeout: Double = 15
    var sameHostOnly: Bool = true
    var stayInsideStartFolder: Bool = false
    var ignoreQueryStrings: Bool = false
    var includeTermsText: String = ""
    var excludeTermsText: String = ""
    var allowCrossHostImages: Bool = true
    var skipDuplicateImages: Bool = true
    var skipHostsText: String = ""
    var allowedImageHostsText: String = ""
    var allowJPEG: Bool = true
    var allowPNG: Bool = true
    var allowGIF: Bool = true
    var allowWebP: Bool = true
    var minImageBytes: Int = 2048
    var minImageSide: Int = 0
    var minImageWidth: Int = 0
    var minImageHeight: Int = 0
    var timeLimitMinutes: Int = 0
    var dataLimitMegabytes: Int = 0
    var respectRobotsTxt: Bool = true
    var hostDelayMilliseconds: Int = 0
    var fillAgeGate: Bool = false
    var ageGateMonth: Int = 1
    var ageGateDay: Int = 25
    var ageGateYear: Int = 1976
    var openStartPageFirst: Bool = false
    var userAgent: String = CrawlSettings.defaultUserAgent

    static let defaultUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = CrawlSettings()
        maxDepth = try container.decodeIfPresent(Int.self, forKey: .maxDepth) ?? defaults.maxDepth
        maxPages = try container.decodeIfPresent(Int.self, forKey: .maxPages) ?? defaults.maxPages
        maxPagesPerHost = try container.decodeIfPresent(Int.self, forKey: .maxPagesPerHost) ?? defaults.maxPagesPerHost
        maxImages = try container.decodeIfPresent(Int.self, forKey: .maxImages) ?? defaults.maxImages
        maxImagesPerPage = try container.decodeIfPresent(Int.self, forKey: .maxImagesPerPage) ?? defaults.maxImagesPerPage
        concurrency = try container.decodeIfPresent(Int.self, forKey: .concurrency) ?? defaults.concurrency
        requestTimeout = try container.decodeIfPresent(Double.self, forKey: .requestTimeout) ?? defaults.requestTimeout
        sameHostOnly = try container.decodeIfPresent(Bool.self, forKey: .sameHostOnly) ?? defaults.sameHostOnly
        stayInsideStartFolder = try container.decodeIfPresent(Bool.self, forKey: .stayInsideStartFolder) ?? defaults.stayInsideStartFolder
        ignoreQueryStrings = try container.decodeIfPresent(Bool.self, forKey: .ignoreQueryStrings) ?? defaults.ignoreQueryStrings
        includeTermsText = try container.decodeIfPresent(String.self, forKey: .includeTermsText) ?? defaults.includeTermsText
        excludeTermsText = try container.decodeIfPresent(String.self, forKey: .excludeTermsText) ?? defaults.excludeTermsText
        allowCrossHostImages = try container.decodeIfPresent(Bool.self, forKey: .allowCrossHostImages) ?? defaults.allowCrossHostImages
        skipDuplicateImages = try container.decodeIfPresent(Bool.self, forKey: .skipDuplicateImages) ?? defaults.skipDuplicateImages
        skipHostsText = try container.decodeIfPresent(String.self, forKey: .skipHostsText) ?? defaults.skipHostsText
        allowedImageHostsText = try container.decodeIfPresent(String.self, forKey: .allowedImageHostsText) ?? defaults.allowedImageHostsText
        allowJPEG = try container.decodeIfPresent(Bool.self, forKey: .allowJPEG) ?? defaults.allowJPEG
        allowPNG = try container.decodeIfPresent(Bool.self, forKey: .allowPNG) ?? defaults.allowPNG
        allowGIF = try container.decodeIfPresent(Bool.self, forKey: .allowGIF) ?? defaults.allowGIF
        allowWebP = try container.decodeIfPresent(Bool.self, forKey: .allowWebP) ?? defaults.allowWebP
        minImageBytes = try container.decodeIfPresent(Int.self, forKey: .minImageBytes) ?? defaults.minImageBytes
        minImageSide = try container.decodeIfPresent(Int.self, forKey: .minImageSide) ?? defaults.minImageSide
        minImageWidth = try container.decodeIfPresent(Int.self, forKey: .minImageWidth) ?? defaults.minImageWidth
        minImageHeight = try container.decodeIfPresent(Int.self, forKey: .minImageHeight) ?? defaults.minImageHeight
        respectRobotsTxt = try container.decodeIfPresent(Bool.self, forKey: .respectRobotsTxt) ?? defaults.respectRobotsTxt
        timeLimitMinutes = try container.decodeIfPresent(Int.self, forKey: .timeLimitMinutes) ?? defaults.timeLimitMinutes
        dataLimitMegabytes = try container.decodeIfPresent(Int.self, forKey: .dataLimitMegabytes) ?? defaults.dataLimitMegabytes
        hostDelayMilliseconds = try container.decodeIfPresent(Int.self, forKey: .hostDelayMilliseconds) ?? defaults.hostDelayMilliseconds
        fillAgeGate = try container.decodeIfPresent(Bool.self, forKey: .fillAgeGate) ?? defaults.fillAgeGate
        ageGateMonth = try container.decodeIfPresent(Int.self, forKey: .ageGateMonth) ?? defaults.ageGateMonth
        ageGateDay = try container.decodeIfPresent(Int.self, forKey: .ageGateDay) ?? defaults.ageGateDay
        ageGateYear = try container.decodeIfPresent(Int.self, forKey: .ageGateYear) ?? defaults.ageGateYear
        openStartPageFirst = try container.decodeIfPresent(Bool.self, forKey: .openStartPageFirst) ?? defaults.openStartPageFirst
        userAgent = try container.decodeIfPresent(String.self, forKey: .userAgent) ?? defaults.userAgent
    }

    var includeTerms: [String] { CrawlSettings.terms(from: includeTermsText) }
    var excludeTerms: [String] { CrawlSettings.terms(from: excludeTermsText) }
    var skipHosts: [String] { CrawlSettings.terms(from: skipHostsText) }
    var allowedImageHosts: [String] { CrawlSettings.terms(from: allowedImageHostsText) }

    func allowsImageFormat(_ format: ImageFormat) -> Bool {
        switch format {
        case .jpeg: return allowJPEG
        case .png: return allowPNG
        case .gif: return allowGIF
        case .webp: return allowWebP
        case .other: return true
        }
    }

    var hostDelay: TimeInterval {
        TimeInterval(max(0, hostDelayMilliseconds)) / 1000
    }

    /// A crawl is stopped once this many seconds have passed; 0 means no limit.
    var timeLimit: TimeInterval {
        TimeInterval(max(0, timeLimitMinutes)) * 60
    }

    /// A crawl is stopped once this many bytes of images have been saved; 0 means no limit.
    var dataLimitBytes: Int64 {
        Int64(max(0, dataLimitMegabytes)) * 1024 * 1024
    }

    static func terms(from text: String) -> [String] {
        text.split(whereSeparator: { ",\n;".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    var summary: String {
        let base = "Depth \(maxDepth) · \(concurrency) threads · \(maxPages) pages"
        return timeLimitMinutes > 0 ? base + " · \(timeLimitMinutes) min" : base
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
