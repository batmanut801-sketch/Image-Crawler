//
//  TrimThresholdStore.swift
//  Image Crawler
//
//  Keeps the minimum width, height and file size last confirmed in the
//  Trim small images sheet so the next trim starts from those values.
//

import Foundation

struct TrimThresholds: Codable, Equatable {
    var minWidth: Int
    var minHeight: Int
    var minSizeKB: Int

    static let defaults = TrimThresholds(minWidth: 300, minHeight: 300, minSizeKB: 50)
}

enum TrimThresholdStore {
    private static let storageKey = "imagecrawler.trimThresholds.v1"

    static var current: TrimThresholds {
        load() ?? .defaults
    }

    static func load() -> TrimThresholds? {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(TrimThresholds.self, from: data) else {
            return nil
        }
        return TrimThresholds(
            minWidth: min(8000, max(0, decoded.minWidth)),
            minHeight: min(8000, max(0, decoded.minHeight)),
            minSizeKB: min(20000, max(0, decoded.minSizeKB))
        )
    }

    static func save(_ thresholds: TrimThresholds) {
        let clamped = TrimThresholds(
            minWidth: min(8000, max(0, thresholds.minWidth)),
            minHeight: min(8000, max(0, thresholds.minHeight)),
            minSizeKB: min(20000, max(0, thresholds.minSizeKB))
        )
        if let data = try? JSONEncoder().encode(clamped) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
