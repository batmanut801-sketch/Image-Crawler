//
//  TagCarryOver.swift
//  Image Crawler
//
//  Remembers the tags images were given before, so an image that is crawled
//  again is tagged the same way without tagging it by hand.
//

import Foundation

struct TagCarryOver: Sendable {
    private let tagsByURL: [String: [String]]
    private let tagsByHash: [String: [String]]

    var isEmpty: Bool {
        tagsByURL.isEmpty && tagsByHash.isEmpty
    }

    init(identities: [TaggedImageIdentity]) {
        var byURL: [String: Set<String>] = [:]
        var byHash: [String: Set<String>] = [:]
        for identity in identities {
            guard !identity.tags.isEmpty else { continue }
            if !identity.url.isEmpty {
                byURL[identity.url, default: []].formUnion(identity.tags)
            }
            if !identity.hash.isEmpty {
                byHash[identity.hash, default: []].formUnion(identity.tags)
            }
        }
        tagsByURL = byURL.mapValues { $0.sorted() }
        tagsByHash = byHash.mapValues { $0.sorted() }
    }

    /// The tags an image with this address or content hash carried before.
    func tags(url: String, hash: String?) -> [String] {
        if let known = tagsByURL[url], !known.isEmpty {
            return known
        }
        if let hash, let known = tagsByHash[hash], !known.isEmpty {
            return known
        }
        return []
    }

    /// Collects the tags of every tagged image in every saved session.
    static func load() async -> TagCarryOver {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: SessionStore.rootDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return TagCarryOver(identities: [])
        }
        var identities: [TaggedImageIdentity] = []
        for entry in entries {
            let databaseURL = entry.appendingPathComponent(SessionStore.databaseFileName)
            guard fileManager.fileExists(atPath: databaseURL.path),
                  let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            identities.append(contentsOf: await database.taggedImageIdentities())
            await database.close()
        }
        return TagCarryOver(identities: identities)
    }
}
