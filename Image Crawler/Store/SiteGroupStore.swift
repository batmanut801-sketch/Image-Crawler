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

    private static let storageKey = "imagecrawler.siteGroups.v1"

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
        )
    ]

    var groups: [SiteGroup] {
        SiteGroupStore.builtInGroups + customGroups
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: SiteGroupStore.storageKey),
           let decoded = try? JSONDecoder().decode([SiteGroup].self, from: data) {
            customGroups = decoded.filter { !$0.isBuiltIn }
        }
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
        save()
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
