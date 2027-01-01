//
//  TagColorStore.swift
//  Image Crawler
//
//  Keeps the colour chosen for each tag. A tag's colour is written into every
//  session that carries the tag, so it follows the tag across sessions.
//

import SwiftUI

enum TagColor: String, CaseIterable, Identifiable {
    case red
    case orange
    case yellow
    case green
    case teal
    case blue
    case purple
    case pink

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        }
    }

    var label: String {
        rawValue.capitalized
    }
}

@MainActor
final class TagColorStore: ObservableObject {
    static let shared = TagColorStore()

    private static let keyPrefix = "tag_color:"

    @Published private(set) var colors: [String: TagColor] = [:]
    private var loaded = false
    private var isLoading = false

    private init() {}

    /// The colour chosen for a tag, if it has one.
    func color(for tag: String) -> TagColor? {
        colors[tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    /// Reads the colours saved in every session the first time one is needed.
    func loadIfNeeded() async {
        guard !loaded, !isLoading else { return }
        isLoading = true
        let found = await TagColorStore.readAllColors()
        colors = found
        loaded = true
        isLoading = false
    }

    /// Stores the colour for a tag in the given sessions; nil clears it so the
    /// tag falls back to the current accent colour.
    func setColor(_ color: TagColor?, for tag: String, sessionIDs: [String]) async {
        let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        let value = color?.rawValue ?? ""
        let key = TagColorStore.keyPrefix + normalized
        for sessionID in sessionIDs {
            let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            await database.setMeta(key, value)
            await database.close()
        }
        if let color {
            colors[normalized] = color
        } else {
            colors.removeValue(forKey: normalized)
        }
    }

    private nonisolated static func readAllColors() async -> [String: TagColor] {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: SessionStore.rootDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return [:]
        }
        var found: [String: TagColor] = [:]
        for entry in entries.sorted(by: { $0.path < $1.path }) {
            let databaseURL = entry.appendingPathComponent(SessionStore.databaseFileName)
            guard fileManager.fileExists(atPath: databaseURL.path),
                  let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let stored = await database.tagColors()
            await database.close()
            for (tag, value) in stored {
                guard !tag.isEmpty, found[tag] == nil, let color = TagColor(rawValue: value) else { continue }
                found[tag] = color
            }
        }
        return found
    }
}
