//
//  HTMLParser.swift
//  Image Crawler
//
//  A small, forgiving tag scanner. It pulls out links, image addresses
//  (including lazy-load and srcset attributes) and background images.
//

import Foundation

struct ParsedPage: Sendable {
    var title: String?
    var links: [URL] = []
    var imageURLs: [URL] = []
}

enum HTMLParser {
    private static let tagRegex = try! NSRegularExpression(pattern: #"<([a-zA-Z][a-zA-Z0-9]*)\b([^>]*)>"#, options: [])
    private static let attrRegex = try! NSRegularExpression(pattern: #"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#, options: [])
    private static let cssURLRegex = try! NSRegularExpression(pattern: #"url\(\s*['"]?([^'")\s]+)['"]?\s*\)"#, options: [.caseInsensitive])
    private static let titleRegex = try! NSRegularExpression(pattern: #"<title[^>]*>([\s\S]*?)</title>"#, options: [.caseInsensitive])

    static func parse(html: String, baseURL: URL) -> ParsedPage {
        var page = ParsedPage()
        var seenLinks = Set<String>()
        var seenImages = Set<String>()

        func addLink(_ raw: String) {
            guard let url = resolve(raw, base: baseURL) else { return }
            if seenLinks.insert(url.absoluteString).inserted {
                page.links.append(url)
            }
        }

        func addImage(_ raw: String) {
            guard let url = resolve(raw, base: baseURL) else { return }
            if seenImages.insert(url.absoluteString).inserted {
                page.imageURLs.append(url)
            }
        }

        let text = html as NSString
        if let match = titleRegex.firstMatch(in: html, options: [], range: NSRange(location: 0, length: text.length)),
           match.numberOfRanges >= 2 {
            page.title = cleanTitle(text.substring(with: match.range(at: 1)))
        }
        let matches = tagRegex.matches(in: html, options: [], range: NSRange(location: 0, length: text.length))
        for match in matches where match.numberOfRanges >= 3 {
            let tag = text.substring(with: match.range(at: 1)).lowercased()
            let attributes = attributes(from: text.substring(with: match.range(at: 2)))

            switch tag {
            case "a":
                if let href = attributes["href"] {
                    addLink(href)
                }
            case "img":
                for key in ["src", "data-src", "data-original", "data-lazy-src", "data-lazy", "data-url", "data-image", "data-full-src"] {
                    if let value = attributes[key] {
                        addImage(value)
                    }
                }
                for key in ["srcset", "data-srcset"] {
                    if let value = attributes[key] {
                        srcsetURLs(value).forEach(addImage)
                    }
                }
            case "source":
                if let value = attributes["src"] {
                    addImage(value)
                }
                if let value = attributes["srcset"] {
                    srcsetURLs(value).forEach(addImage)
                }
            case "video":
                if let value = attributes["poster"] {
                    addImage(value)
                }
            case "meta":
                let key = (attributes["property"] ?? attributes["name"] ?? attributes["itemprop"] ?? "").lowercased()
                if ["og:image", "og:image:url", "og:image:secure_url", "twitter:image", "twitter:image:src", "image"].contains(key),
                   let content = attributes["content"] {
                    addImage(content)
                }
            default:
                break
            }

            // Any inline background image, on any tag.
            if let style = attributes["style"] {
                cssURLs(in: style).forEach(addImage)
            }
        }
        return page
    }

    // MARK: - Attribute handling

    private static func attributes(from source: String) -> [String: String] {
        var result: [String: String] = [:]
        let text = source as NSString
        let matches = attrRegex.matches(in: source, options: [], range: NSRange(location: 0, length: text.length))
        for match in matches {
            let key = text.substring(with: match.range(at: 1)).lowercased()
            var value: String?
            if match.range(at: 2).location != NSNotFound {
                value = text.substring(with: match.range(at: 2))
            } else if match.range(at: 3).location != NSNotFound {
                value = text.substring(with: match.range(at: 3))
            } else if match.range(at: 4).location != NSNotFound {
                value = text.substring(with: match.range(at: 4))
            }
            if let value, result[key] == nil {
                result[key] = decodeEntities(value)
            }
        }
        return result
    }

    private static func srcsetURLs(_ value: String) -> [String] {
        var result: [String] = []
        for piece in value.split(separator: ",") {
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let candidate = trimmed.split(separator: " ").first.map(String.init) ?? trimmed
            if !candidate.isEmpty {
                result.append(candidate)
            }
        }
        return result
    }

    private static func cssURLs(in css: String) -> [String] {
        let text = css as NSString
        let matches = cssURLRegex.matches(in: css, options: [], range: NSRange(location: 0, length: text.length))
        return matches.map { text.substring(with: $0.range(at: 1)) }
    }

    private static func cleanTitle(_ raw: String) -> String? {
        var value = decodeEntities(raw)
        value = value.replacingOccurrences(of: "\n", with: " ")
        value = value.replacingOccurrences(of: "\r", with: " ")
        value = value.replacingOccurrences(of: "\t", with: " ")
        value = value.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        if value.count > 300 {
            value = String(value.prefix(300))
        }
        return value
    }

    private static func decodeEntities(_ value: String) -> String {
        var result = value
        result = result.replacingOccurrences(of: "&amp;", with: "&")
        result = result.replacingOccurrences(of: "&#038;", with: "&")
        result = result.replacingOccurrences(of: "&#38;", with: "&")
        result = result.replacingOccurrences(of: "&quot;", with: "\"")
        result = result.replacingOccurrences(of: "&#39;", with: "'")
        result = result.replacingOccurrences(of: "&lt;", with: "<")
        result = result.replacingOccurrences(of: "&gt;", with: ">")
        return result
    }

    // MARK: - URL resolution

    static func resolve(_ raw: String, base: URL) -> URL? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !cleaned.hasPrefix("#"), !cleaned.hasPrefix("javascript:"), !cleaned.hasPrefix("mailto:"), !cleaned.hasPrefix("data:") else {
            return nil
        }
        guard let url = URL(string: cleaned, relativeTo: base)?.absoluteURL else { return nil }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        return components?.url ?? url
    }
}
