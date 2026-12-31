//
//  AntiBot.swift
//  Image Crawler
//
//  Clears bot checks automatically: when a response is a challenge page
//  (Cloudflare and the like), a hidden web view runs the challenge script,
//  its clearance cookies are copied into the shared cookie store, and the
//  request is tried again without asking the user anything.
//

import Foundation
import WebKit
import UIKit

enum AntiBot {
    private static let challengeMarkers: [String] = [
        "just a moment",
        "checking your browser",
        "cf-browser-verification",
        "cf_chl_opt",
        "cf-chl-",
        "__cf_chl",
        "attention required! | cloudflare",
        "enable javascript and cookies to continue",
        "verify you are human",
        "verifying your connection",
        "verifying connection",
        "aws-waf-token",
        "ddos-guard",
        "px-captcha",
        "captcha-delivery.com",
        "incapsula incident id"
    ]

    private static let suspiciousStatuses: Set<Int> = [403, 429, 503, 520, 521, 522, 524]

    /// True when a response is a bot check rather than the page itself.
    static func isChallenge(status: Int, data: Data, mime: String) -> Bool {
        let loweredMime = mime.lowercased()
        guard loweredMime.isEmpty || loweredMime.contains("html") || loweredMime.contains("xml") else { return false }
        guard data.count <= 2_000_000 else { return false }
        let text = HTMLParser.decodeText(data).lowercased()
        if isChallengeText(text) { return true }
        if suspiciousStatuses.contains(status), text.contains("captcha") { return true }
        return false
    }

    private static func isChallengeText(_ text: String) -> Bool {
        let lowered = text.lowercased()
        for marker in challengeMarkers where lowered.contains(marker) {
            return true
        }
        return false
    }

    /// Copies clearance cookies the hidden browser kept from earlier runs into
    /// the shared cookie store, so a crawl starts out cleared.
    static func prepare() async {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        for cookie in cookies where isClearanceCookie(cookie) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    private static func isClearanceCookie(_ cookie: HTTPCookie) -> Bool {
        let name = cookie.name.lowercased()
        return name == "cf_clearance"
            || name == "__cf_bm"
            || name == "_cfuvid"
            || name.contains("clearance")
            || name.hasPrefix("incap_")
    }

    /// Loads the page in a hidden web view so the challenge script can run,
    /// then copies the cookies it set into the shared cookie store.
    /// Returns true when the check looks cleared or cookies were received.
    static func solve(url: URL, settings: CrawlSettings) async -> Bool {
        await ChallengeRunner.shared.solve(url: url, userAgent: settings.userAgent, timeout: settings.requestTimeout)
    }

    /// Copies every cookie the in-app browser holds for these hosts into the
    /// shared cookie store, together with the cookies the page set through
    /// JavaScript, so a crawl sends what a visit to the page handed out.
    @discardableResult
    static func importCookies(forHosts hosts: [String], documentCookie: String = "") async -> Int {
        let lowered = hosts.map { $0.lowercased() }.filter { !$0.isEmpty }
        guard !lowered.isEmpty else { return 0 }
        HTTPCookieStorage.shared.cookieAcceptPolicy = .always
        var imported = 0
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        for cookie in cookies where lowered.contains(where: { AntiBotCookie.matches(cookie, host: $0) }) {
            HTTPCookieStorage.shared.setCookie(cookie)
            imported += 1
        }
        for pair in AntiBotCookie.pairs(in: documentCookie) {
            for host in lowered {
                guard let cookie = AntiBotCookie.cookie(name: pair.name, value: pair.value, host: host) else { continue }
                HTTPCookieStorage.shared.setCookie(cookie)
                imported += 1
            }
        }
        return imported
    }
}

@MainActor
private final class ChallengeRunner {
    static let shared = ChallengeRunner()

    func solve(url: URL, userAgent: String, timeout: TimeInterval) async -> Bool {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let view = WKWebView(frame: frame, configuration: configuration)
        view.customUserAgent = userAgent
        view.alpha = 0.01
        // Keep the hidden challenge browser invisible to eyes, touch and VoiceOver.
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        window?.addSubview(view)
        defer {
            view.stopLoading()
            if window != nil {
                view.removeFromSuperview()
            }
        }

        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.timeoutInterval = max(timeout, 10)
        view.load(request)

        let store = configuration.websiteDataStore.httpCookieStore
        let host = url.host ?? ""
        let deadline = Date().addingTimeInterval(max(8, min(timeout * 2, 25)))
        var cleared = false
        while Date() < deadline, !Task.isCancelled {
            let cookies = await store.allCookies()
            if cookies.contains(where: { AntiBotCookie.isClearance($0, host: host) }) {
                cleared = true
                // Let the page finish the redirect its script starts.
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                break
            }
            let text = (try? await view.evaluateJavaScript("document.body ? document.body.innerText.slice(0, 4000) : ''") as? String) ?? ""
            if !text.isEmpty, !AntiBotCookie.looksLikeChallenge(text) {
                cleared = true
                break
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        let finalCookies = await store.allCookies()
        var imported = false
        for cookie in finalCookies where AntiBotCookie.matches(cookie, host: host) {
            HTTPCookieStorage.shared.setCookie(cookie)
            imported = true
        }
        return cleared || imported
    }
}

private enum AntiBotCookie {
    static func matches(_ cookie: HTTPCookie, host: String) -> Bool {
        let name = host.lowercased()
        guard !name.isEmpty else { return true }
        let domain = cookie.domain.lowercased().hasPrefix(".") ? String(cookie.domain.lowercased().dropFirst()) : cookie.domain.lowercased()
        guard !domain.isEmpty else { return false }
        return name == domain || name.hasSuffix("." + domain)
    }

    /// The name and value of every cookie in a document.cookie string.
    static func pairs(in header: String) -> [(name: String, value: String)] {
        header.split(separator: ";").compactMap { part in
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let equals = trimmed.firstIndex(of: "=") else { return nil }
            let name = trimmed[..<equals].trimmingCharacters(in: .whitespaces)
            let value = trimmed[trimmed.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            return (name: name, value: value)
        }
    }

    /// A host-only cookie for this host, sent to it and nothing else.
    static func cookie(name: String, value: String, host: String) -> HTTPCookie? {
        HTTPCookie(properties: [
            .name: name,
            .value: value,
            .domain: host,
            .path: "/"
        ])
    }

    static func isClearance(_ cookie: HTTPCookie, host: String) -> Bool {
        guard matches(cookie, host: host) else { return false }
        let name = cookie.name.lowercased()
        return name == "cf_clearance" || name.contains("clearance") || name == "__cf_bm"
    }

    static func looksLikeChallenge(_ text: String) -> Bool {
        let lowered = text.lowercased()
        let markers = [
            "just a moment",
            "checking your browser",
            "verify you are human",
            "enable javascript and cookies to continue",
            "attention required",
            "verifying your connection"
        ]
        for marker in markers where lowered.contains(marker) {
            return true
        }
        return false
    }
}
