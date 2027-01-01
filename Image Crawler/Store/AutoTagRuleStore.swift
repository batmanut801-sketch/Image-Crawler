//
//  AutoTagRuleStore.swift
//  Image Crawler
//
//  Rules that give images labels automatically: an image that fits a rule's
//  condition — its host, format or width — gets the rule's labels, both as it
//  is crawled and when the rules are applied to an existing session.
//

import Foundation
import Combine

enum AutoTagConditionType: String, Codable, CaseIterable, Identifiable {
    case host
    case format
    case minWidth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .host: return "Host"
        case .format: return "Format"
        case .minWidth: return "Min width"
        }
    }
}

struct AutoTagRule: Codable, Identifiable, Equatable, Hashable {
    var id: UUID = UUID()
    var isEnabled: Bool = true
    var condition: AutoTagConditionType
    var value: String
    var tags: [String]
}

@MainActor
final class AutoTagRuleStore: ObservableObject {
    static let shared = AutoTagRuleStore()

    @Published private(set) var rules: [AutoTagRule] = []

    private static let storageKey = "imagecrawler.autoTagRules.v1"

    private init() {
        rules = AutoTagRuleStore.loadRules()
    }

    var enabledRules: [AutoTagRule] {
        rules.filter { $0.isEnabled }
    }

    func add(_ rule: AutoTagRule) {
        rules.append(rule)
        save()
    }

    func delete(_ rule: AutoTagRule) {
        rules.removeAll { $0.id == rule.id }
        save()
    }

    func update(_ rule: AutoTagRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index] = rule
        save()
    }

    func delete(_ rulesToDelete: [AutoTagRule]) {
        let ids = Set(rulesToDelete.map { $0.id })
        rules.removeAll { ids.contains($0.id) }
        save()
    }

    func setEnabled(_ enabled: Bool, for rule: AutoTagRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index].isEnabled = enabled
        save()
    }

    /// Turns every rule on or off and says how many rules changed.
    @discardableResult
    func setAllEnabled(_ enabled: Bool) -> Int {
        let changed = rules.filter { $0.isEnabled != enabled }.count
        guard changed > 0 else { return 0 }
        for index in rules.indices where rules[index].isEnabled != enabled {
            rules[index].isEnabled = enabled
        }
        save()
        return changed
    }

    /// The switched-on rules, read straight from storage so a crawl can use
    /// them off the main actor.
    nonisolated static func enabledRulesSnapshot() -> [AutoTagRule] {
        loadRules().filter { $0.isEnabled }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: AutoTagRuleStore.storageKey)
        }
    }

    private nonisolated static func loadRules() -> [AutoTagRule] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([AutoTagRule].self, from: data) else {
            return []
        }
        return decoded
    }
}

enum AutoTagMatcher {
    /// The rule's condition in plain words.
    static func summary(for rule: AutoTagRule) -> String {
        switch rule.condition {
        case .host:
            return "Every image from \(rule.value)"
        case .format:
            return "Every \(rule.value) image"
        case .minWidth:
            let width = Int(rule.value) ?? 0
            return "Every image at least \(width) px wide"
        }
    }

    /// Reads a condition line written by `summary(for:)` back into its condition and value.
    static func condition(fromSummary line: String) -> (condition: AutoTagConditionType, value: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let hostPrefix = "Every image from "
        if trimmed.hasPrefix(hostPrefix) {
            let value = String(trimmed.dropFirst(hostPrefix.count)).trimmingCharacters(in: .whitespaces)
            return validValue(for: .host, value: value) ? (.host, value) : nil
        }
        let widthPrefix = "Every image at least "
        let widthSuffix = " px wide"
        if trimmed.hasPrefix(widthPrefix), trimmed.hasSuffix(widthSuffix) {
            let value = String(trimmed.dropFirst(widthPrefix.count).dropLast(widthSuffix.count))
                .trimmingCharacters(in: .whitespaces)
            return validValue(for: .minWidth, value: value) ? (.minWidth, value) : nil
        }
        let formatPrefix = "Every "
        let formatSuffix = " image"
        if trimmed.hasPrefix(formatPrefix), trimmed.hasSuffix(formatSuffix) {
            let value = String(trimmed.dropFirst(formatPrefix.count).dropLast(formatSuffix.count))
                .trimmingCharacters(in: .whitespaces)
            return validValue(for: .format, value: value) ? (.format, value) : nil
        }
        return nil
    }

    static func validValue(for condition: AutoTagConditionType, value: String) -> Bool {
        switch condition {
        case .host:
            return !normalizedHostInput(value).isEmpty
        case .format:
            return GalleryImageFormat(rawValue: value) != nil
        case .minWidth:
            return (Int(value) ?? 0) > 0
        }
    }

    static func matches(_ rule: AutoTagRule, url: String, width: Int, formatLabel: String?) -> Bool {
        switch rule.condition {
        case .host:
            let wanted = normalizedHostInput(rule.value)
            guard !wanted.isEmpty, let host = normalizedHost(of: url) else { return false }
            return host == wanted || host.hasSuffix("." + wanted)
        case .format:
            return GalleryImageFormat.detect(label: formatLabel, url: url)?.rawValue == rule.value
        case .minWidth:
            guard let minimum = Int(rule.value), minimum > 0 else { return false }
            return width >= minimum
        }
    }

    /// The labels the switched-on rules give an image.
    static func tags(for url: String, width: Int, formatLabel: String?, rules: [AutoTagRule]) -> [String] {
        var result = Set<String>()
        for rule in rules where rule.isEnabled {
            if matches(rule, url: url, width: width, formatLabel: formatLabel) {
                result.formUnion(rule.tags)
            }
        }
        return result.sorted()
    }

    static func tags(for record: ImageRecord, formatLabel: String?, rules: [AutoTagRule]) -> [String] {
        tags(for: record.url, width: record.width, formatLabel: formatLabel, rules: rules)
    }

    private static func normalizedHostInput(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.contains("://"), let host = URL(string: value)?.host?.lowercased() {
            value = host
        }
        if value.hasPrefix("www.") {
            value = String(value.dropFirst(4))
        }
        return value
    }

    private static func normalizedHost(of urlString: String) -> String? {
        guard let raw = URL(string: urlString)?.host?.lowercased(), !raw.isEmpty else { return nil }
        return raw.hasPrefix("www.") ? String(raw.dropFirst(4)) : raw
    }
}
