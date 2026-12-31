//
//  HTMLParser.swift
//  Image Crawler
//
//  A small, forgiving tag scanner. It pulls out links, image addresses
//  (including lazy-load and srcset attributes) and background images.
//

import Foundation

struct FormOption: Sendable {
    let value: String
    let label: String
}

struct FormField: Sendable {
    let name: String
    let type: String
    let value: String
    let options: [FormOption]
    /// Lowercased name, id, placeholder and autocomplete hints joined, used to spot date-of-birth fields.
    let hint: String
}

struct ParsedForm: Sendable {
    let action: String?
    let method: String
    let fields: [FormField]
    let submitName: String?
    let submitValue: String?
}

struct ParsedPage: Sendable {
    var title: String?
    var links: [URL] = []
    var imageURLs: [URL] = []
    var forms: [ParsedForm] = []
}

enum HTMLParser {
    private static let tagRegex = try! NSRegularExpression(pattern: #"<([a-zA-Z][a-zA-Z0-9]*)\b([^>]*)>"#, options: [])
    private static let attrRegex = try! NSRegularExpression(pattern: #"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#, options: [])
    private static let cssURLRegex = try! NSRegularExpression(pattern: #"url\(\s*['"]?([^'")\s]+)['"]?\s*\)"#, options: [.caseInsensitive])
    private static let titleRegex = try! NSRegularExpression(pattern: #"<title[^>]*>([\s\S]*?)</title>"#, options: [.caseInsensitive])
    private static let formRegex = try! NSRegularExpression(pattern: #"<form\b([^>]*)>([\s\S]*?)</form\s*>"#, options: [.caseInsensitive])
    private static let selectRegex = try! NSRegularExpression(pattern: #"<select\b([^>]*)>([\s\S]*?)</select\s*>"#, options: [.caseInsensitive])
    private static let optionRegex = try! NSRegularExpression(pattern: #"<option\b([^>]*)>([^<]*)"#, options: [.caseInsensitive])

    static func decodeText(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        if let text = String(data: data, encoding: .isoLatin1) {
            return text
        }
        return ""
    }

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
        page.forms = parseForms(in: html)
        return page
    }

    // MARK: - Form handling

    private static func parseForms(in html: String) -> [ParsedForm] {
        var forms: [ParsedForm] = []
        let text = html as NSString
        let matches = formRegex.matches(in: html, options: [], range: NSRange(location: 0, length: text.length))
        for match in matches.prefix(20) where match.numberOfRanges >= 3 {
            let formAttrs = attributes(from: text.substring(with: match.range(at: 1)))
            let action = formAttrs["action"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let method = (formAttrs["method"] ?? "get").lowercased() == "post" ? "post" : "get"
            let body = text.substring(with: match.range(at: 2))
            var fields: [FormField] = []
            var submitName: String?
            var submitValue: String?

            // Pull out selects first, then drop their blocks before scanning inputs.
            let bodyText = body as NSString
            var stripped = body
            let selectMatches = selectRegex.matches(in: body, options: [], range: NSRange(location: 0, length: bodyText.length))
            for selectMatch in selectMatches where selectMatch.numberOfRanges >= 3 {
                let rawAttrs = bodyText.substring(with: selectMatch.range(at: 1))
                let attrs = attributes(from: rawAttrs)
                guard let name = attrs["name"]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
                let inner = bodyText.substring(with: selectMatch.range(at: 2))
                let innerText = inner as NSString
                var options: [FormOption] = []
                for optionMatch in optionRegex.matches(in: inner, options: [], range: NSRange(location: 0, length: innerText.length)) where optionMatch.numberOfRanges >= 3 {
                    let optionAttrs = attributes(from: innerText.substring(with: optionMatch.range(at: 1)))
                    let label = cleanTitle(innerText.substring(with: optionMatch.range(at: 2))) ?? ""
                    let value = (optionAttrs["value"] ?? label).trimmingCharacters(in: .whitespacesAndNewlines)
                    options.append(FormOption(value: value, label: label))
                }
                if fields.count < 60 {
                    fields.append(FormField(name: name, type: "select", value: options.first?.value ?? "", options: options, hint: hintText(name: name, attributes: attrs)))
                }
                stripped = stripped.replacingOccurrences(of: bodyText.substring(with: selectMatch.range(at: 0)), with: "")
            }

            let strippedText = stripped as NSString
            let tagMatches = tagRegex.matches(in: stripped, options: [], range: NSRange(location: 0, length: strippedText.length))
            for tagMatch in tagMatches where tagMatch.numberOfRanges >= 3 {
                if fields.count >= 60 { break }
                let tag = strippedText.substring(with: tagMatch.range(at: 1)).lowercased()
                let rawAttrs = strippedText.substring(with: tagMatch.range(at: 2))
                let attrs = attributes(from: rawAttrs)
                guard let name = attrs["name"]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
                switch tag {
                case "input":
                    let type = (attrs["type"] ?? "text").lowercased()
                    if type == "submit" || type == "image" {
                        if submitName == nil {
                            submitName = name
                            submitValue = attrs["value"] ?? "Submit"
                        }
                        continue
                    }
                    if ["button", "reset", "file"].contains(type) { continue }
                    if (type == "checkbox" || type == "radio") && !containsBooleanAttribute("checked", in: rawAttrs) { continue }
                    let value = (type == "checkbox" || type == "radio") ? (attrs["value"] ?? "on") : (attrs["value"] ?? "")
                    fields.append(FormField(name: name, type: type, value: value, options: [], hint: hintText(name: name, attributes: attrs)))
                case "button":
                    let type = (attrs["type"] ?? "submit").lowercased()
                    if (type == "submit" || type.isEmpty), submitName == nil {
                        submitName = name
                        submitValue = attrs["value"] ?? "Submit"
                    }
                case "textarea":
                    fields.append(FormField(name: name, type: "textarea", value: "", options: [], hint: hintText(name: name, attributes: attrs)))
                default:
                    break
                }
            }
            forms.append(ParsedForm(action: action, method: method, fields: fields, submitName: submitName, submitValue: submitValue))
        }
        return forms
    }

    private static func hintText(name: String, attributes: [String: String]) -> String {
        let parts = [
            name,
            attributes["id"] ?? "",
            attributes["placeholder"] ?? "",
            attributes["aria-label"] ?? "",
            attributes["autocomplete"] ?? "",
            attributes["title"] ?? ""
        ]
        return parts.joined(separator: " ").lowercased()
    }

    private static func containsBooleanAttribute(_ name: String, in raw: String) -> Bool {
        raw.lowercased().range(of: "\\b" + name + "\\b", options: .regularExpression) != nil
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
