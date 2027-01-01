//
//  StarredTagStore.swift
//  Image Crawler
//
//  Keeps the tags the user starred so they are listed first in the tag
//  suggestions while typing.
//

import Foundation
import Combine

@MainActor
final class StarredTagStore: ObservableObject {
    static let shared = StarredTagStore()

    @Published private(set) var tags: Set<String> = []

    private static let storageKey = "imagecrawler.starredTags.v1"

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: StarredTagStore.storageKey) ?? []
        tags = Set(saved)
    }

    func isStarred(_ tag: String) -> Bool {
        tags.contains(normalized(tag))
    }

    func setStarred(_ starred: Bool, for tag: String) {
        let name = normalized(tag)
        guard !name.isEmpty else { return }
        var updated = tags
        if starred {
            updated.insert(name)
        } else {
            updated.remove(name)
        }
        guard updated != tags else { return }
        tags = updated
        UserDefaults.standard.set(Array(updated).sorted(), forKey: StarredTagStore.storageKey)
    }

    func toggle(_ tag: String) {
        setStarred(!isStarred(tag), for: tag)
    }

    /// Puts the starred tags first, keeping the given order inside each group.
    func starredFirst(_ list: [String]) -> [String] {
        let starred = list.filter { isStarred($0) }
        let rest = list.filter { !isStarred($0) }
        return starred + rest
    }

    private func normalized(_ tag: String) -> String {
        tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
