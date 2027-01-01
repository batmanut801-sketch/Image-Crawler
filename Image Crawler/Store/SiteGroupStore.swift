//
//  SiteGroupStore.swift
//  Image Crawler
//
//  Built-in and custom groups of site addresses that can be added to the
//  start addresses of a new crawl.
//

import Foundation
import Combine

struct SiteGroup: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var sites: [String]
    var isBuiltIn: Bool
}

@MainActor
final class SiteGroupStore: ObservableObject {
    static let shared = SiteGroupStore()

    @Published private(set) var customGroups: [SiteGroup] = []
    @Published private(set) var pinnedIDs: Set<String> = []

    private static let storageKey = "imagecrawler.siteGroups.v1"
    private static let pinnedKey = "imagecrawler.siteGroups.pinned.v1"

    nonisolated static let builtInGroups: [SiteGroup] = [
        SiteGroup(
            id: "builtin.news",
            name: "News sites",
            sites: [
                "https://www.bbc.com/news",
                "https://www.cnn.com",
                "https://www.reuters.com",
                "https://apnews.com",
                "https://www.npr.org",
                "https://www.theguardian.com/international",
                "https://www.aljazeera.com"
            ],
            isBuiltIn: true
        ),
        SiteGroup(
            id: "builtin.social",
            name: "Social sites",
            sites: [
                "https://www.facebook.com",
                "https://www.instagram.com",
                "https://www.x.com",
                "https://www.reddit.com",
                "https://www.tiktok.com",
                "https://www.linkedin.com",
                "https://www.pinterest.com",
                "https://www.threads.net"
            ],
            isBuiltIn: true
        ),
        SiteGroup(
            id: "builtin.video",
            name: "Video sites",
            sites: [
                "https://www.youtube.com",
                "https://vimeo.com",
                "https://www.dailymotion.com",
                "https://www.twitch.tv",
                "https://www.tiktok.com",
                "https://rumble.com"
            ],
            isBuiltIn: true
        ),
        SiteGroup(
            id: "builtin.newspapers",
            name: "Newspaper sites",
            sites: [
                "https://www.nytimes.com",
                "https://www.washingtonpost.com",
                "https://www.wsj.com",
                "https://www.latimes.com",
                "https://www.usatoday.com",
                "https://www.thetimes.com",
                "https://www.dailymail.co.uk",
                "https://www.nydailynews.com",
                "https://www.chicagotribune.com",
                "https://www.bostonglobe.com"
            ],
            isBuiltIn: true
        ),
        SiteGroup(
            id: "builtin.software",
            name: "Software sites",
            sites: [
                "https://github.com",
                "https://sourceforge.net",
                "https://www.filehippo.com",
                "https://www.softonic.com",
                "https://download.cnet.com",
                "https://www.majorgeeks.com",
                "https://alternativeto.net",
                "https://www.producthunt.com",
                "https://www.g2.com",
                "https://www.techspot.com"
            ],
            isBuiltIn: true
        ),
        SiteGroup(
            id: "builtin.ios",
            name: "iOS software sites",
            sites: [
                "https://apps.apple.com",
                "https://www.apple.com/app-store/",
                "https://9to5mac.com",
                "https://www.macrumors.com",
                "https://www.imore.com",
                "https://www.cultofmac.com",
                "https://www.idownloadblog.com",
                "https://appadvice.com",
                "https://toucharcade.com",
                "https://www.macstories.net"
            ],
            isBuiltIn: true
        ),
        SiteGroup(
            id: "builtin.4chan",
            name: "4chan boards",
            sites: [
                "https://www.4chan.org",
                "https://boards.4chan.org/a/",
                "https://boards.4chan.org/b/",
                "https://boards.4chan.org/c/",
                "https://boards.4chan.org/g/",
                "https://boards.4chan.org/k/",
                "https://boards.4chan.org/m/",
                "https://boards.4chan.org/o/",
                "https://boards.4chan.org/p/",
                "https://boards.4chan.org/pol/",
                "https://boards.4chan.org/s/",
                "https://boards.4chan.org/sci/",
                "https://boards.4chan.org/tg/",
                "https://boards.4chan.org/tv/",
                "https://boards.4chan.org/v/",
                "https://boards.4chan.org/vg/",
                "https://boards.4chan.org/vip/",
                "https://boards.4chan.org/vm/",
                "https://boards.4chan.org/vp/",
                "https://boards.4chan.org/vr/",
                "https://boards.4chan.org/w/",
                "https://boards.4chan.org/wg/",
                "https://boards.4chan.org/wsr/",
                "https://boards.4chan.org/x/",
                "https://boards.4chan.org/h/",
                "https://boards.4chan.org/hm/",
                "https://boards.4chan.org/diy/",
                "https://boards.4chan.org/fit/",
                "https://boards.4chan.org/int/",
                "https://boards.4chan.org/lit/",
                "https://boards.4chan.org/mu/",
                "https://boards.4chan.org/out/",
                "https://boards.4chan.org/po/",
                "https://boards.4chan.org/qst/",
                "https://boards.4chan.org/r9k/",
                "https://boards.4chan.org/trv/",
                "https://boards.4chan.org/wall/",
                "https://boards.4chan.org/wsg/"
            ],
            isBuiltIn: true
        )
    ]

    var groups: [SiteGroup] {
        let pinned = customGroups.filter { pinnedIDs.contains($0.id) }
        let rest = customGroups.filter { !pinnedIDs.contains($0.id) }
        return SiteGroupStore.builtInGroups + pinned + rest
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: SiteGroupStore.storageKey),
           let decoded = try? JSONDecoder().decode([SiteGroup].self, from: data) {
            customGroups = decoded.filter { !$0.isBuiltIn }
        }
        let customIDs = Set(customGroups.map { $0.id })
        let savedPinned = UserDefaults.standard.stringArray(forKey: SiteGroupStore.pinnedKey) ?? []
        pinnedIDs = Set(savedPinned.filter { customIDs.contains($0) })
    }

    func isPinned(_ id: String) -> Bool {
        pinnedIDs.contains(id)
    }

    /// Pins or unpins a custom group, so pinned groups sit above the rest.
    func setPinned(_ id: String, pinned: Bool) {
        guard customGroups.contains(where: { $0.id == id }) else { return }
        if pinned {
            guard pinnedIDs.insert(id).inserted else { return }
        } else {
            guard pinnedIDs.remove(id) != nil else { return }
        }
        UserDefaults.standard.set(Array(pinnedIDs).sorted(), forKey: SiteGroupStore.pinnedKey)
    }

    @discardableResult
    func addGroup(name: String, sites: [String]) -> SiteGroup? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedSites = SiteGroupStore.normalizedSites(sites)
        guard !trimmedName.isEmpty, !cleanedSites.isEmpty else { return nil }
        let group = SiteGroup(
            id: UUID().uuidString,
            name: trimmedName,
            sites: cleanedSites,
            isBuiltIn: false
        )
        customGroups.append(group)
        save()
        return group
    }

    func deleteGroup(id: String) {
        guard customGroups.contains(where: { $0.id == id }) else { return }
        customGroups.removeAll { $0.id == id }
        if pinnedIDs.remove(id) != nil {
            UserDefaults.standard.set(Array(pinnedIDs).sorted(), forKey: SiteGroupStore.pinnedKey)
        }
        save()
    }

    @discardableResult
    func updateGroup(id: String, name: String, sites: [String]) -> SiteGroup? {
        guard let index = customGroups.firstIndex(where: { $0.id == id }) else { return nil }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedSites = SiteGroupStore.normalizedSites(sites)
        guard !trimmedName.isEmpty, !cleanedSites.isEmpty else { return nil }
        customGroups[index].name = trimmedName
        customGroups[index].sites = cleanedSites
        save()
        return customGroups[index]
    }

    func deleteGroup(_ group: SiteGroup) {
        guard !group.isBuiltIn else { return }
        deleteGroup(id: group.id)
    }

    /// Trims each line, keeps only http and https addresses and drops repeats.
    nonisolated static func normalizedSites(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for line in raw {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
            guard let url = URL(string: candidate),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = url.host,
                  !host.isEmpty else { continue }
            let normalized = url.absoluteString
            if seen.insert(normalized).inserted {
                result.append(normalized)
            }
        }
        return result
    }

    private func save() {
        if let data = try? JSONEncoder().encode(customGroups) {
            UserDefaults.standard.set(data, forKey: SiteGroupStore.storageKey)
        }
    }
}
