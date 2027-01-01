//
//  PersonTagExtractor.swift
//  Image Crawler
//
//  Pulls a person's details, handles, email addresses and external profile or
//  image links out of a page rendered by a social networking site, so the
//  images linked from that page can be tagged with them.
//

import Foundation

enum PersonTagExtractor {
    private static let metaRegex = try! NSRegularExpression(pattern: #"<meta\b([^>]*)>"#, options: [.caseInsensitive])
    private static let attrRegex = try! NSRegularExpression(pattern: #"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#, options: [])
    private static let jsonLDRegex = try! NSRegularExpression(pattern: #"<script\b[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>([\s\S]*?)</script\s*>"#, options: [.caseInsensitive])
    private static let h1Regex = try! NSRegularExpression(pattern: #"<h1\b[^>]*>([\s\S]*?)</h1\s*>"#, options: [.caseInsensitive])
    private static let tagStartRegex = try! NSRegularExpression(pattern: #"<([a-zA-Z][a-zA-Z0-9]*)\b([^>]*)>"#, options: [])
    private static let scriptStyleRegex = try! NSRegularExpression(pattern: #"<(script|style)\b[^>]*>[\s\S]*?</\1\s*>"#, options: [.caseInsensitive])
    private static let blockBreakRegex = try! NSRegularExpression(pattern: #"</?(?:br|p|div|li|tr|h[1-6]|section|article|table|ul|ol|dl|dt|dd)\b[^>]*>"#, options: [.caseInsensitive])
    private static let tagRegex = try! NSRegularExpression(pattern: #"<[^>]+>"#, options: [])
    private static let emailRegex = try! NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, options: [])
    private static let mailtoRegex = try! NSRegularExpression(pattern: #"mailto:([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})"#, options: [.caseInsensitive])
    private static let handleRegex = try! NSRegularExpression(pattern: #"(?:^|[\s(\[,;:])@([A-Za-z0-9._]{2,32})"#, options: [])
    private static let yearRegex = try! NSRegularExpression(pattern: #"\b(19[0-9]{2}|20[0-9]{2})\b"#, options: [])
    private static let ageRegex = try! NSRegularExpression(pattern: #"\b(?:age|aged)\s*[:\-–]?\s*(\d{1,3})\b|\b(\d{1,3})\s+years?\s+old\b"#, options: [.caseInsensitive])
    private static let birthRegex = try! NSRegularExpression(pattern: #"(?:born|birth\s*year|year\s+of\s+birth|birthday|date\s+of\s+birth|\bdob\b)[^\n]{0,30}"#, options: [.caseInsensitive])
    private static let nameRegex = try! NSRegularExpression(pattern: #"\b(?:first\s+name|given\s+name)\s*[:\-–]\s*([A-Za-z][A-Za-z'.-]{0,30})"#, options: [.caseInsensitive])
    private static let familyNameRegex = try! NSRegularExpression(pattern: #"\b(?:last\s+name|family\s+name|surname)\s*[:\-–]\s*([A-Za-z][A-Za-z'.-]{0,30})"#, options: [.caseInsensitive])
    private static let fullNameRegex = try! NSRegularExpression(pattern: #"\b(?:full\s+name)\s*[:\-–]\s*([^\n]{2,70})"#, options: [.caseInsensitive])
    private static let stateRegex = try! NSRegularExpression(pattern: #"\b(?:state|province|region)\s*[:\-–]\s*([A-Za-z][^\n]{1,45})"#, options: [.caseInsensitive])
    private static let countyRegex = try! NSRegularExpression(pattern: #"\bcounty\s*[:\-–]\s*([A-Za-z][^\n]{1,45})"#, options: [.caseInsensitive])
    private static let countyNameRegex = try! NSRegularExpression(pattern: #"\b([A-Z][A-Za-z.'-]+(?:\s+[A-Z][A-Za-z.'-]+){0,2}\s+County)\b"#, options: [])
    private static let zipRegex = try! NSRegularExpression(pattern: #"\b(?:zip|zip\s*code|postal\s*code|postcode)\s*[:\-–]\s*([A-Za-z0-9][A-Za-z0-9 -]{2,12})"#, options: [.caseInsensitive])
    private static let nicknameRegex = try! NSRegularExpression(pattern: #"\b(?:nickname|nick\s*name|username|user\s*name|handle|screen\s*name|alias)\s*[:\-–]\s*@?([A-Za-z0-9._-]{2,40})"#, options: [.caseInsensitive])
    private static let phoneLabelRegex = try! NSRegularExpression(pattern: #"\b(?:phone|tel|telephone|mobile|cell|whatsapp|contact\s*number|call)\b[^\n\d+(]{0,15}(\(?\+?\d[\d\s().-]{6,}\d)"#, options: [.caseInsensitive])
    private static let phoneUSRegex = try! NSRegularExpression(pattern: #"(?:\+?1[\s.-]?)?(?:\(\d{3}\)|\d{3})[\s.-]?\d{3}[\s.-]?\d{4}\b"#, options: [])
    private static let phoneIntlRegex = try! NSRegularExpression(pattern: #"\+\d[\d\s().-]{7,}\d"#, options: [])
    private static let tellHrefRegex = try! NSRegularExpression(pattern: #"tel:([+\d().\s-]{7,})"#, options: [.caseInsensitive])
    private static let isoDateRegex = try! NSRegularExpression(pattern: #"\b\d{4}-\d{1,2}-\d{1,2}\b"#, options: [])
    private static let slashDateRegex = try! NSRegularExpression(pattern: #"\b\d{1,2}/\d{1,2}/\d{2,4}\b"#, options: [])
    private static let monthDayYearRegex = try! NSRegularExpression(pattern: #"\b(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t|tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?\s+\d{1,2}(?:st|nd|rd|th)?,?\s+\d{4}\b"#, options: [.caseInsensitive])
    private static let dayMonthYearRegex = try! NSRegularExpression(pattern: #"\b\d{1,2}(?:st|nd|rd|th)?\s+(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t|tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?,?\s+\d{4}\b"#, options: [.caseInsensitive])
    private static let monthYearRegex = try! NSRegularExpression(pattern: #"\b(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t|tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?\s+\d{4}\b"#, options: [.caseInsensitive])
    private static let datetimeAttrRegex = try! NSRegularExpression(pattern: #"datetime\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive])
    private static let clippingRegex = try! NSRegularExpression(pattern: #"\b(?:obituary|obituaries|clipping|clippings|newspaper|newspapers|press|archive|announcement|announcements|memorial|birth\s+announcement|wedding|engagement|graduation)\b"#, options: [.caseInsensitive])

    private static let stopWords: Set<String> = [
        "user", "users", "profile", "profiles", "member", "members", "people",
        "home", "index", "about", "contact", "login", "signin", "signup", "page",
        "account", "settings", "search", "photo", "photos", "image", "images",
        "facebook", "instagram", "twitter", "tiktok", "linkedin", "youtube", "snapchat"
    ]

    private struct Collector {
        var personSignal = false
        var personTags = Set<String>()
        var contactTags = Set<String>()
        var linkTags = Set<String>()
        var dateTags = Set<String>()
        var nameCandidates: [String] = []

        mutating func addGiven(_ raw: String) {
            guard let name = PersonTagExtractor.nameToken(raw) else { return }
            personTags.insert(name)
            personSignal = true
        }

        mutating func addFamily(_ raw: String) {
            guard let name = PersonTagExtractor.nameToken(raw) else { return }
            personTags.insert(name)
            personSignal = true
        }

        mutating func addFullName(_ raw: String) {
            guard let tokens = PersonTagExtractor.nameTokens(from: raw) else { return }
            if let firstToken = PersonTagExtractor.nameToken(tokens[0]) { personTags.insert(firstToken) }
            if let lastToken = PersonTagExtractor.nameToken(tokens[tokens.count - 1]) { personTags.insert(lastToken) }
            let combined = tokens.map { $0.lowercased() }.joined(separator: " ")
            if combined.count <= 80 {
                personTags.insert(combined)
            }
            personSignal = true
        }

        mutating func addNameCandidate(_ raw: String) {
            let cleaned = PersonTagExtractor.plainFragment(raw)
            if !cleaned.isEmpty {
                nameCandidates.append(cleaned)
            }
        }

        mutating func addAge(_ raw: String) {
            let digits = raw.filter { $0.isNumber }
            guard let value = Int(digits), value >= 1, value <= 120 else { return }
            personTags.insert("\(value)")
            personSignal = true
        }

        mutating func addYear(from raw: String) {
            guard let match = PersonTagExtractor.firstCapture(PersonTagExtractor.yearRegex, in: raw, group: 1) else { return }
            guard let value = Int(match) else { return }
            let currentYear = Calendar.current.component(.year, from: Date()) + 1
            guard value >= 1900, value <= currentYear else { return }
            personTags.insert("\(value)")
            personSignal = true
        }

        mutating func addPlace(_ raw: String, isSignal: Bool = true) {
            let cleaned = PersonTagExtractor.placeValue(raw)
            guard cleaned.count >= 2, cleaned.count <= 50,
                  cleaned.rangeOfCharacter(from: .letters) != nil else { return }
            personTags.insert(cleaned)
            if isSignal {
                personSignal = true
            }
        }

        mutating func addZip(_ raw: String) {
            let cleaned = PersonTagExtractor.placeValue(raw)
            guard cleaned.count >= 3, cleaned.count <= 12,
                  cleaned.rangeOfCharacter(from: .decimalDigits) != nil else { return }
            personTags.insert(cleaned)
            personSignal = true
        }

        mutating func addEmail(_ raw: String) {
            let value = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:()[]<>\"'")).lowercased()
            guard value.count >= 5, value.count <= 100, value.contains("@"), value.contains(".") else { return }
            contactTags.insert(value)
        }

        mutating func addPhone(_ raw: String) {
            let digits = raw.filter { $0.isNumber }
            guard digits.count >= 7, digits.count <= 15 else { return }
            personTags.insert(digits)
            let formatted = raw
                .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
                .joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " .,;:[]\"'"))
                .lowercased()
            if formatted.count >= 7, formatted.count <= 30, formatted != digits,
               formatted.filter({ $0 == "(" }).count == formatted.filter({ $0 == ")" }).count {
                personTags.insert(formatted)
            }
            personSignal = true
        }

        mutating func recordDate(_ raw: String) {
            let cleaned = raw
                .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
                .joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " .,;:!?\"'()[]{}"))
                .lowercased()
            guard cleaned.count >= 4, cleaned.count <= 40 else { return }
            if dateTags.count < 12 || dateTags.contains(cleaned) {
                dateTags.insert(cleaned)
            }
            if let match = PersonTagExtractor.firstCapture(PersonTagExtractor.yearRegex, in: cleaned, group: 1),
               let year = Int(match) {
                let upper = Calendar.current.component(.year, from: Date()) + 1
                if year >= 1900, year <= upper {
                    personTags.insert("\(year)")
                }
            }
        }

        mutating func addHandle(_ raw: String) {
            var value = raw.trimmingCharacters(in: CharacterSet(charactersIn: " @.,;:()[]\"'"))
            if value.lowercased().hasPrefix("@") {
                value.removeFirst()
            }
            value = value.lowercased()
            guard value.count >= 2, value.count <= 40,
                  value.range(of: #"^[a-z0-9._-]+$"#, options: .regularExpression) != nil else { return }
            guard !PersonTagExtractor.stopWords.contains(value) else { return }
            guard value.rangeOfCharacter(from: .letters) != nil || value.rangeOfCharacter(from: .decimalDigits) != nil else { return }
            contactTags.insert(value)
        }

        mutating func addLinkTag(_ raw: String) {
            let value = PersonTagExtractor.normalizedLink(raw)
            guard value.count >= 3, value.count <= 200 else { return }
            linkTags.insert(value)
        }

        mutating func scanDates(_ raw: String) {
            for date in PersonTagExtractor.dateMatches(in: raw) {
                recordDate(date)
            }
        }

        func finished() -> [String] {
            guard personSignal else { return [] }
            let combined = personTags.union(contactTags).union(linkTags).union(dateTags)
            return combined.filter { tag in
                !tag.isEmpty && tag.count <= 200 && !PersonTagExtractor.stopWords.contains(tag)
            }.sorted()
        }
    }

    static func tags(fromHTML html: String, pageURL: URL, links: [URL], images: [URL]) -> [String] {
        var collector = Collector()

        // JSON-LD structured data, usually a Person object on a profile page.
        for raw in captures(jsonLDRegex, in: html, group: 1) {
            guard let data = raw.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) else { continue }
            scanJSON(json, into: &collector)
        }

        // Meta tags: Open Graph, profile fields and contact hints.
        for rawAttrs in captures(metaRegex, in: html, group: 1) {
            let attrs = attributes(from: rawAttrs)
            let key = (attrs["property"] ?? attrs["name"] ?? attrs["itemprop"] ?? "").lowercased()
            let content = attrs["content"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !key.isEmpty, !content.isEmpty else { continue }
            switch key {
            case "profile:first_name", "givenname":
                collector.addGiven(content)
            case "profile:last_name", "familyname":
                collector.addFamily(content)
            case "profile:username", "twitter:creator", "author":
                collector.addHandle(content)
                if key == "profile:username" || key == "author" {
                    collector.personSignal = true
                }
            case "og:type":
                if content.lowercased().contains("profile") {
                    collector.personSignal = true
                }
            case "og:title", "twitter:title", "name":
                collector.addNameCandidate(content)
            case "email":
                collector.addEmail(content)
            case "og:description", "description":
                scanText(content, into: &collector)
            default:
                if key.contains("phone") || key.contains("tel") {
                    collector.addPhone(content)
                }
                if key.contains("date") || key.contains("time") || key.contains("birth") {
                    collector.scanDates(content)
                    if key.contains("birth") {
                        collector.addYear(from: content)
                        collector.personSignal = true
                    }
                }
            }
        }

        // Microdata itemprops such as itemprop="name" or "birthDate".
        let nsHTML = html as NSString
        for match in tagStartRegex.matches(in: html, options: [], range: NSRange(location: 0, length: nsHTML.length)) where match.numberOfRanges >= 3 {
            let tag = nsHTML.substring(with: match.range(at: 1)).lowercased()
            let attrs = attributes(from: nsHTML.substring(with: match.range(at: 2)))
            if let itemtype = attrs["itemtype"], itemtype.lowercased().contains("person") {
                collector.personSignal = true
            }
            guard let rawProp = attrs["itemprop"] else { continue }
            let props = rawProp.lowercased().split(separator: " ").map(String.init)
            var value = attrs["content"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if value.isEmpty, tag == "a", let href = attrs["href"] {
                value = href
            }
            if value.isEmpty {
                let afterTag = match.range.location + match.range.length
                if afterTag < nsHTML.length {
                    let rest = nsHTML.substring(from: afterTag)
                    if let end = rest.firstIndex(of: "<") {
                        value = String(rest[..<end])
                    } else {
                        value = rest
                    }
                    value = plainFragment(value)
                }
            }
            guard !value.isEmpty else { continue }
            for prop in props {
                switch prop {
                case "name":
                    collector.addNameCandidate(value)
                case "givenname":
                    collector.addGiven(value)
                case "familyname":
                    collector.addFamily(value)
                case "birthdate":
                    collector.scanDates(value)
                    collector.addYear(from: value)
                    collector.personSignal = true
                case "telephone", "phone":
                    collector.addPhone(value)
                case "age":
                    collector.addAge(value)
                case "addressregion":
                    collector.addPlace(value)
                case "addresslocality", "postalcode", "address":
                    collector.addPlace(value)
                case "county":
                    collector.addPlace(value)
                case "email":
                    collector.addEmail(value)
                case "nickname", "alternatename", "additionalname":
                    collector.addHandle(value)
                case "url", "sameas":
                    if value.lowercased().hasPrefix("http") {
                        collector.addLinkTag(value)
                    }
                default:
                    break
                }
            }
        }

        let text = plainText(from: html)
        scanText(text, into: &collector)

        // Email addresses and @handles anywhere in the page.
        for email in captures(emailRegex, in: text, group: 0) {
            collector.addEmail(email)
        }
        for email in captures(mailtoRegex, in: html, group: 1) {
            collector.addEmail(email)
        }
        for handle in captures(handleRegex, in: text, group: 1) {
            collector.addHandle(handle)
        }
        for phone in captures(phoneLabelRegex, in: text, group: 1) {
            collector.addPhone(phone)
        }
        for raw in captures(tellHrefRegex, in: html, group: 1) {
            collector.addPhone(raw)
        }
        for phone in captures(phoneUSRegex, in: text, group: 0) {
            collector.addPhone(phone)
        }
        for phone in captures(phoneIntlRegex, in: text, group: 0) {
            collector.addPhone(phone)
        }

        // Dates, years and birth dates.
        collector.scanDates(text)
        for raw in captures(datetimeAttrRegex, in: html, group: 1) {
            collector.scanDates(raw)
        }

        // The page's heading and share titles often hold the person's full name.
        for raw in captures(h1Regex, in: html, group: 1) {
            collector.addNameCandidate(raw)
        }

        // A newspaper clipping or announcement page often shows the date and a
        // person's name without any profile markup.
        if !collector.personSignal, !collector.dateTags.isEmpty, hasClippingWord(in: text) {
            for candidate in collector.nameCandidates where isLikelyPersonName(candidate) {
                collector.addFullName(candidate)
                break
            }
        }

        if collector.personSignal {
            for candidate in collector.nameCandidates {
                collector.addFullName(candidate)
            }
            if let slug = handleSlug(from: pageURL) {
                collector.addHandle(slug)
            }
            let pageHost = normalizedHost(pageURL)
            var seenLinks = Set<String>()
            var added = 0
            for url in links + images {
                guard added < 20 else { break }
                let host = normalizedHost(url)
                guard !host.isEmpty, host != pageHost else { continue }
                let absolute = url.absoluteString
                guard seenLinks.insert(absolute).inserted else { continue }
                added += 1
                collector.addLinkTag(host)
                collector.addLinkTag(absolute)
                if let slug = handleSlug(from: url) {
                    collector.addHandle(slug)
                }
            }
        }
        return collector.finished()
    }

    // MARK: - Structured data

    private static func scanJSON(_ value: Any, into collector: inout Collector) {
        if let array = value as? [Any] {
            for item in array {
                scanJSON(item, into: &collector)
            }
            return
        }
        guard let dictionary = value as? [String: Any] else { return }
        let typeValue: String
        if let type = dictionary["@type"] as? String {
            typeValue = type.lowercased()
        } else if let types = dictionary["@type"] as? [Any] {
            typeValue = types.compactMap { $0 as? String }.joined(separator: " ").lowercased()
        } else {
            typeValue = ""
        }
        if typeValue.contains("person") {
            collector.personSignal = true
        }
        let isPerson = typeValue.contains("person") || dictionary["givenName"] != nil || dictionary["familyName"] != nil || dictionary["birthDate"] != nil
        if isPerson, let raw = dictionary["givenName"] as? String {
            collector.addGiven(raw)
        }
        if isPerson, let raw = dictionary["familyName"] as? String {
            collector.addFamily(raw)
        }
        if isPerson, let raw = (dictionary["name"] as? String) ?? (dictionary["fullName"] as? String) {
            collector.nameCandidates.append(raw)
        }
        if let raw = dictionary["alternateName"] as? String {
            collector.addHandle(raw)
        }
        if let raw = dictionary["nickname"] as? String {
            collector.addHandle(raw)
        }
        if let raw = dictionary["birthDate"] as? String {
            collector.scanDates(raw)
            collector.addYear(from: raw)
            collector.personSignal = true
        }
        if let raw = dictionary["age"] as? String {
            collector.addAge(raw)
        } else if let raw = dictionary["age"] as? Int {
            collector.addAge("\(raw)")
        }
        if let raw = dictionary["email"] as? String {
            collector.addEmail(raw)
        }
        if let address = dictionary["address"] as? [String: Any] {
            if let raw = address["addressRegion"] as? String {
                collector.addPlace(raw)
            }
            if let raw = address["addressLocality"] as? String {
                collector.addPlace(raw)
            }
            if let raw = address["postalCode"] as? String {
                collector.addZip(raw)
            }
        } else if let address = dictionary["address"] as? String {
            collector.addPlace(address)
        }
        if let raw = dictionary["postalCode"] as? String {
            collector.addZip(raw)
        }
        if let sameAs = dictionary["sameAs"] as? [String] {
            for link in sameAs {
                collector.addLinkTag(link)
            }
        } else if let sameAs = dictionary["sameAs"] as? String {
            collector.addLinkTag(sameAs)
        }
        if let urlString = dictionary["url"] as? String {
            collector.addLinkTag(urlString)
        }
        for (key, child) in dictionary where key != "@context" {
            if let nested = child as? [String: Any] {
                scanJSON(nested, into: &collector)
            } else if let list = child as? [Any] {
                scanJSON(list, into: &collector)
            }
        }
    }

    // MARK: - Free text

    private static func scanText(_ text: String, into collector: inout Collector) {
        for match in nameRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            if match.numberOfRanges >= 2 {
                collector.addGiven((text as NSString).substring(with: match.range(at: 1)))
            }
        }
        for match in familyNameRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            if match.numberOfRanges >= 2 {
                collector.addFamily((text as NSString).substring(with: match.range(at: 1)))
            }
        }
        for match in fullNameRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            if match.numberOfRanges >= 2 {
                collector.addFullName((text as NSString).substring(with: match.range(at: 1)))
            }
        }
        for match in ageRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            if match.range(at: 1).location != NSNotFound {
                collector.addAge((text as NSString).substring(with: match.range(at: 1)))
            } else if match.numberOfRanges >= 3, match.range(at: 2).location != NSNotFound {
                collector.addAge((text as NSString).substring(with: match.range(at: 2)))
            }
        }
        for match in birthRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            let found = (text as NSString).substring(with: match.range(at: 0))
            collector.scanDates(found)
            collector.addYear(from: found)
            collector.personSignal = true
        }
        for match in stateRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            if match.numberOfRanges >= 2 {
                collector.addPlace((text as NSString).substring(with: match.range(at: 1)))
            }
        }
        for match in countyRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            if match.numberOfRanges >= 2 {
                collector.addPlace((text as NSString).substring(with: match.range(at: 1)))
            }
        }
        for match in countyNameRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            if match.numberOfRanges >= 2 {
                collector.addPlace((text as NSString).substring(with: match.range(at: 1)), isSignal: false)
            }
        }
        for match in zipRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            if match.numberOfRanges >= 2 {
                collector.addZip((text as NSString).substring(with: match.range(at: 1)))
            }
        }
        for match in nicknameRegex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
            if match.numberOfRanges >= 2 {
                collector.addHandle((text as NSString).substring(with: match.range(at: 1)))
                collector.personSignal = true
            }
        }
    }

    // MARK: - Helpers

    private static func dateMatches(in text: String) -> [String] {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        var results: [String] = []
        for regex in [isoDateRegex, slashDateRegex, monthDayYearRegex, dayMonthYearRegex, monthYearRegex] {
            for match in regex.matches(in: text, options: [], range: range) {
                let value = ns.substring(with: match.range(at: 0))
                if !results.contains(value) {
                    results.append(value)
                }
            }
        }
        return results
    }

    private static func hasClippingWord(in text: String) -> Bool {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        return clippingRegex.firstMatch(in: text, options: [], range: range) != nil
    }

    private static func isLikelyPersonName(_ raw: String) -> Bool {
        nameTokens(from: raw) != nil
    }

    private static func nameTokens(from raw: String) -> [String]? {
        let pieces = raw.components(separatedBy: CharacterSet(charactersIn: "|•·\n"))
        var candidates: [String] = []
        for piece in pieces {
            candidates.append(piece)
            for separator in [":", " - ", " – ", " — "] {
                if let range = piece.range(of: separator) {
                    let after = String(piece[range.upperBound...])
                    let before = String(piece[..<range.lowerBound])
                    candidates.append(after)
                    candidates.append(before)
                }
            }
        }
        for candidate in candidates {
            let tokens = candidate
                .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," })
                .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: " \"'()[]")) }
                .filter { !$0.isEmpty }
            guard tokens.count >= 2, tokens.count <= 4 else { continue }
            let valid = tokens.allSatisfy { token in
                let lower = token.lowercased()
                guard !stopWords.contains(lower) else { return false }
                return token.range(of: #"^[A-Za-z][A-Za-z'.-]*$"#, options: .regularExpression) != nil
            }
            if valid {
                return tokens
            }
        }
        return nil
    }

    private static func nameToken(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:!?\"'()[]{}"))
            .lowercased()
        guard value.count >= 2, value.count <= 40 else { return nil }
        guard value.range(of: #"^[a-z][a-z'.-]*$"#, options: .regularExpression) != nil else { return nil }
        guard !stopWords.contains(value) else { return nil }
        return value
    }

    private static func placeValue(_ raw: String) -> String {
        var value = raw
        if let newline = value.firstIndex(where: { $0 == "\n" || $0 == "\r" }) {
            value = String(value[..<newline])
        }
        for separator in ["|", "·", "•", ",", ";", "  "] {
            if let range = value.range(of: separator) {
                value = String(value[..<range.lowerBound])
            }
        }
        let lower = value.lowercased()
        for keyword in [" first name", " last name", " full name", " age", " born", " birth", " state", " zip", " postal", " nickname", " username", " email", " phone"] {
            if let range = lower.range(of: keyword) {
                let cut = lower.distance(from: lower.startIndex, to: range.lowerBound)
                if cut > 0, cut < value.count {
                    value = String(value.prefix(cut))
                }
            }
        }
        value = value.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,;:!?\"'()[]{}"))
            .lowercased()
        return value
    }

    private static func normalizedLink(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hash = value.firstIndex(of: "#") {
            value = String(value[..<hash])
        }
        while value.hasSuffix("/") {
            value.removeLast()
        }
        return value
    }

    private static func normalizedHost(_ url: URL) -> String {
        guard let host = url.host?.lowercased() else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static func handleSlug(from url: URL) -> String? {
        let components = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let last = components.last else { return nil }
        var slug = last
        if let dot = slug.lastIndex(of: ".") {
            let ext = String(slug[slug.index(after: dot)...]).lowercased()
            let assetExtensions: Set<String> = [
                "jpg", "jpeg", "png", "gif", "webp", "svg", "bmp", "avif", "tif", "tiff",
                "mp3", "mp4", "m4a", "m4v", "mov", "avi", "mkv", "wav", "ogg", "pdf", "zip", "css", "js", "json", "xml"
            ]
            if assetExtensions.contains(ext) {
                return nil
            }
            if ["php", "html", "htm", "aspx", "jsp", "asp"].contains(ext) {
                slug = String(slug[..<dot])
            }
        }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard slug.count >= 2, slug.count <= 40 else { return nil }
        guard slug.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else { return nil }
        return slug
    }

    private static func plainText(from html: String) -> String {
        var text = html
        text = replace(scriptStyleRegex, in: text, with: " ")
        text = replace(blockBreakRegex, in: text, with: "\n")
        text = replace(tagRegex, in: text, with: " ")
        text = decodeEntities(text)
        let lines = text.components(separatedBy: .newlines).map { line in
            line.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func plainFragment(_ raw: String) -> String {
        let text = replace(tagRegex, in: raw, with: " ")
        let decoded = decodeEntities(text)
        return decoded.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" }).joined(separator: " ")
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, with replacement: String) -> String {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
    }

    private static func captures(_ regex: NSRegularExpression, in text: String, group: Int) -> [String] {
        let ns = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        var result: [String] = []
        for match in matches where match.numberOfRanges > group && match.range(at: group).location != NSNotFound {
            result.append(ns.substring(with: match.range(at: group)))
        }
        return result
    }

    private static func firstCapture(_ regex: NSRegularExpression, in text: String, group: Int) -> String? {
        captures(regex, in: text, group: group).first
    }

    private static func attributes(from source: String) -> [String: String] {
        var result: [String: String] = [:]
        let ns = source as NSString
        for match in attrRegex.matches(in: source, options: [], range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: match.range(at: 1)).lowercased()
            var value: String?
            if match.range(at: 2).location != NSNotFound {
                value = ns.substring(with: match.range(at: 2))
            } else if match.range(at: 3).location != NSNotFound {
                value = ns.substring(with: match.range(at: 3))
            } else if match.range(at: 4).location != NSNotFound {
                value = ns.substring(with: match.range(at: 4))
            }
            if let value, result[key] == nil {
                result[key] = decodeEntities(value)
            }
        }
        return result
    }

    private static func decodeEntities(_ value: String) -> String {
        var result = value
        result = result.replacingOccurrences(of: "&amp;", with: "&")
        result = result.replacingOccurrences(of: "&#038;", with: "&")
        result = result.replacingOccurrences(of: "&#38;", with: "&")
        result = result.replacingOccurrences(of: "&quot;", with: "\"")
        result = result.replacingOccurrences(of: "&#39;", with: "'")
        result = result.replacingOccurrences(of: "&apos;", with: "'")
        result = result.replacingOccurrences(of: "&lt;", with: "<")
        result = result.replacingOccurrences(of: "&gt;", with: ">")
        result = result.replacingOccurrences(of: "&nbsp;", with: " ")
        return result
    }
}
