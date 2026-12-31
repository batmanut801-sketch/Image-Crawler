//
//  Robots.swift
//  Image Crawler
//
//  robots.txt rules per origin (including the Crawl-delay directive), plus a
//  per-host pacer that spaces requests out.
//

import Foundation

struct RobotsRules: Sendable {
    struct Rule: Sendable {
        let allow: Bool
        let path: String
    }

    var rules: [Rule] = []
    var crawlDelay: TimeInterval? = nil

    static let allowAll = RobotsRules()

    /// Longest matching rule wins and Allow wins a tie. No matching rule allows the path.
    func allows(path: String) -> Bool {
        let target = path.isEmpty ? "/" : path
        var best: Rule?
        for rule in rules {
            guard RobotsRules.matches(pattern: rule.path, path: target) else { continue }
            if let current = best {
                let longer = rule.path.count > current.path.count
                let tieForAllow = rule.path.count == current.path.count && rule.allow && !current.allow
                if longer || tieForAllow {
                    best = rule
                }
            } else {
                best = rule
            }
        }
        return best?.allow ?? true
    }

    /// Parses a robots.txt file, keeping the groups that apply to this user agent
    /// (or the "*" group when nothing names it), along with their Crawl-delay.
    static func parse(_ text: String, userAgent: String) -> RobotsRules {
        var groups: [(agents: [String], rules: [Rule], crawlDelay: TimeInterval?)] = []
        var agents: [String] = []
        var rules: [Rule] = []
        var crawlDelay: TimeInterval?
        var hasDirectives = false

        func flush() {
            if !agents.isEmpty {
                groups.append((agents: agents, rules: rules, crawlDelay: crawlDelay))
            }
            agents = []
            rules = []
            crawlDelay = nil
            hasDirectives = false
        }

        for rawLine in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            var line = String(rawLine)
            if let hashIndex = line.firstIndex(of: "#") {
                line = String(line[line.startIndex..<hashIndex])
            }
            line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let key = String(line[line.startIndex..<colonIndex]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: colonIndex)...]).trimmingCharacters(in: .whitespaces)

            switch key {
            case "user-agent":
                if hasDirectives { flush() }
                if !value.isEmpty { agents.append(value.lowercased()) }
            case "allow", "disallow":
                hasDirectives = true
                if !value.isEmpty {
                    rules.append(Rule(allow: key == "allow", path: value))
                }
            case "crawl-delay":
                hasDirectives = true
                if let seconds = Double(value), seconds >= 0 {
                    crawlDelay = max(crawlDelay ?? 0, seconds)
                }
            default:
                continue
            }
        }
        flush()

        let agentToken = userAgent.lowercased()
        let specificGroups = groups.filter { group in
            group.agents.contains { agent in
                agent != "*" && !agent.isEmpty && agentToken.contains(agent)
            }
        }
        let wildcardGroups = groups.filter { $0.agents.contains("*") }
        let chosen = specificGroups.isEmpty ? wildcardGroups : specificGroups
        let chosenRules = chosen.flatMap { $0.rules }
        let delay = chosen.compactMap { $0.crawlDelay }.max()
        let usableDelay = (delay ?? 0) > 0 ? delay : nil
        return RobotsRules(rules: chosenRules, crawlDelay: usableDelay)
    }

    private static func matches(pattern: String, path: String) -> Bool {
        if pattern.isEmpty { return false }
        if !pattern.contains("*") && !pattern.hasSuffix("$") {
            return path.hasPrefix(pattern)
        }
        var regex = "^"
        let characters = Array(pattern)
        for (index, character) in characters.enumerated() {
            switch character {
            case "*":
                regex += ".*"
            case "$" where index == characters.count - 1:
                regex += "$"
            case "\\", ".", "+", "?", "(", ")", "[", "]", "{", "}", "^", "|", "$":
                regex += "\\\(character)"
            default:
                regex += String(character)
            }
        }
        return path.range(of: regex, options: .regularExpression) != nil
    }
}

struct RobotsPolicy: Sendable {
    let allowed: Bool
    let crawlDelay: TimeInterval?
}

/// Fetches and remembers the robots.txt rules of every origin the crawl touches.
actor RobotsCache {
    private var cache: [String: RobotsRules] = [:]

    func policy(for url: URL, session: URLSession, userAgent: String) async -> RobotsPolicy {
        guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else {
            return RobotsPolicy(allowed: true, crawlDelay: nil)
        }
        let port = url.port.map { ":\($0)" } ?? ""
        let origin = "\(scheme)://\(host)\(port)"
        let rules = await rules(forOrigin: origin, session: session, userAgent: userAgent)
        return RobotsPolicy(allowed: rules.allows(path: url.path), crawlDelay: rules.crawlDelay)
    }

    private func rules(forOrigin origin: String, session: URLSession, userAgent: String) async -> RobotsRules {
        if let cached = cache[origin] {
            return cached
        }
        let fetched = await fetchRules(origin: origin, session: session, userAgent: userAgent)
        cache[origin] = fetched
        return fetched
    }

    private func fetchRules(origin: String, session: URLSession, userAgent: String) async -> RobotsRules {
        guard let robotsURL = URL(string: origin + "/robots.txt") else { return .allowAll }
        var request = URLRequest(url: robotsURL)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count <= 512_000 else {
                return .allowAll
            }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            return RobotsRules.parse(text, userAgent: userAgent)
        } catch {
            return .allowAll
        }
    }
}

/// Hands out request start times so two requests to the same host are never
/// closer together than the delay given.
actor HostPacer {
    private var nextAvailable: [String: Date] = [:]

    func waitTurn(host: String, minimumInterval: TimeInterval) async {
        guard minimumInterval > 0, !host.isEmpty else { return }
        let now = Date()
        let scheduled: Date
        if let next = nextAvailable[host], next > now {
            scheduled = next
            nextAvailable[host] = next.addingTimeInterval(minimumInterval)
        } else {
            scheduled = now
            nextAvailable[host] = now.addingTimeInterval(minimumInterval)
        }
        let wait = scheduled.timeIntervalSince(now)
        if wait > 0 {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }
}
