//
//  CrawlPreset.swift
//  Image Crawler
//

import Foundation
import Combine

struct CrawlPreset: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var settings: CrawlSettings
}

final class PresetStore: ObservableObject {
    static let shared = PresetStore()

    @Published private(set) var presets: [CrawlPreset] = []

    private static let storageKey = "imagecrawler.presets.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: PresetStore.storageKey),
           let decoded = try? JSONDecoder().decode([CrawlPreset].self, from: data) {
            presets = decoded
        }
    }

    func add(name: String, settings: CrawlSettings) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        presets.append(CrawlPreset(id: UUID(), name: trimmed, settings: settings))
        persist()
    }

    func delete(at offsets: IndexSet) {
        let ids = Set(offsets.map { presets[$0].id })
        presets.removeAll { ids.contains($0.id) }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: PresetStore.storageKey)
        }
    }
}
