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
    /// The start addresses saved with the preset, when it came from a session.
    var addresses: [String]? = nil
}

/// The file shared for one preset, so another device can import it.
struct PresetTransferFile: Codable {
    static let formatIdentifier = "image-crawler-preset"
    static let currentVersion = 1

    let format: String
    let version: Int
    let name: String
    let settings: CrawlSettings
    let addresses: [String]?
}

final class PresetStore: ObservableObject {
    static let shared = PresetStore()

    @Published private(set) var presets: [CrawlPreset] = []
    @Published private(set) var defaultPresetID: UUID?
    @Published private(set) var pinnedIDs: Set<UUID> = []

    private static let storageKey = "imagecrawler.presets.v1"
    private static let defaultKey = "imagecrawler.defaultPreset.v1"
    private static let pinnedKey = "imagecrawler.presets.pinned.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: PresetStore.storageKey),
           let decoded = try? JSONDecoder().decode([CrawlPreset].self, from: data) {
            presets = decoded
        }
        if let value = UserDefaults.standard.string(forKey: PresetStore.defaultKey),
           let id = UUID(uuidString: value),
           presets.contains(where: { $0.id == id }) {
            defaultPresetID = id
        }
        let knownIDs = Set(presets.map { $0.id })
        let savedPinned = UserDefaults.standard.stringArray(forKey: PresetStore.pinnedKey) ?? []
        pinnedIDs = Set(savedPinned.compactMap { UUID(uuidString: $0) }.filter { knownIDs.contains($0) })
    }

    func isPinned(_ id: UUID) -> Bool {
        pinnedIDs.contains(id)
    }

    /// Pins or unpins a preset, so pinned presets sit above the rest.
    func setPinned(_ id: UUID, pinned: Bool) {
        guard presets.contains(where: { $0.id == id }) else { return }
        if pinned {
            guard pinnedIDs.insert(id).inserted else { return }
        } else {
            guard pinnedIDs.remove(id) != nil else { return }
        }
        persistPinned()
    }

    private func persistPinned() {
        UserDefaults.standard.set(pinnedIDs.map { $0.uuidString }.sorted(), forKey: PresetStore.pinnedKey)
    }

    func add(name: String, settings: CrawlSettings, addresses: [String] = []) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let cleanedAddresses = addresses
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        presets.append(CrawlPreset(
            id: UUID(),
            name: trimmed,
            settings: settings,
            addresses: cleanedAddresses.isEmpty ? nil : cleanedAddresses
        ))
        persist()
    }

    func rename(id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[index].name = trimmed
        persist()
    }

    func delete(at offsets: IndexSet) {
        let ids = Set(offsets.map { presets[$0].id })
        presets.removeAll { ids.contains($0.id) }
        if let defaultPresetID, ids.contains(defaultPresetID) {
            setDefault(nil)
        }
        let pinnedBefore = pinnedIDs
        pinnedIDs.subtract(ids)
        if pinnedIDs != pinnedBefore {
            persistPinned()
        }
        persist()
    }

    func setDefault(_ id: UUID?) {
        if let id, presets.contains(where: { $0.id == id }) {
            defaultPresetID = id
            UserDefaults.standard.set(id.uuidString, forKey: PresetStore.defaultKey)
        } else {
            defaultPresetID = nil
            UserDefaults.standard.removeObject(forKey: PresetStore.defaultKey)
        }
    }

    func defaultPreset() -> CrawlPreset? {
        guard let defaultPresetID else { return nil }
        return presets.first { $0.id == defaultPresetID }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: PresetStore.storageKey)
        }
    }
}
