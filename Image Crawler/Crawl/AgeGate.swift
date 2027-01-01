//
//  AgeGate.swift
//  Image Crawler
//
//  Fills a site's date-of-birth age check with the date from the crawl
//  settings and follows the form, so pages behind the check can be crawled.
//

import Foundation

enum AgeGate {
    private enum Kind {
        case month
        case day
        case year
        case single
    }

    private static let monthNames = [
        "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december"
    ]

    private static let submitTypes: Set<String> = ["hidden", "submit", "button", "image", "reset", "file"]

    /// Controls whose values are not sent with the form, left out when submitting.
    private static let skippedOnSubmit: Set<String> = ["submit", "button", "image", "reset", "file"]

    /// Finds a date-of-birth form on the page, or nil when the page has none.
    /// Pass nil for pageText when the page is already known to be an age check.
    static func dobForm(in forms: [ParsedForm], pageText: String?) -> ParsedForm? {
        if let pageText {
            let lowered = pageText.lowercased()
            let keywords = [
                "age", "18", "21", "born", "birth", "dob", "date of birth", "birthday", "bday",
                "old enough", "years old", "legal drinking", "verify", "must be",
                "gebur", "naissance", "cumple", "nascita"
            ]
            let mentionsAge = keywords.contains { lowered.contains($0) }
            guard mentionsAge else { return nil }
        }
        for form in forms {
            let fields = form.fields.filter { !submitTypes.contains($0.type) }
            guard !fields.isEmpty else { continue }
            let classified = fields.compactMap { field -> (FormField, Kind)? in
                guard let kind = kind(of: field) else { return nil }
                return (field, kind)
            }
            guard !classified.isEmpty else { continue }
            let months = classified.filter { $0.1 == .month }
            let days = classified.filter { $0.1 == .day }
            let years = classified.filter { $0.1 == .year }
            let singles = classified.filter { $0.1 == .single }
            let hasFullTrio = !months.isEmpty && !days.isEmpty && !years.isEmpty
            let hasMonthDay = !months.isEmpty && !days.isEmpty
            let hasYearDay = !years.isEmpty && !days.isEmpty
            if hasFullTrio || hasMonthDay || hasYearDay {
                return form
            }
            // A month and year picked with names about birth, without a day field.
            if !months.isEmpty && !years.isEmpty {
                let mentionsBirth = fields.contains { field in
                    field.hint.contains("dob") || field.hint.contains("birth") || field.hint.contains("bday")
                }
                if mentionsBirth {
                    return form
                }
            }
            if classified.count == 1, let single = singles.first, looksLikeDateOfBirth(single.0) {
                return form
            }
            // A lone field simply named birthday or bday is a whole date too.
            if classified.count == 1, let day = days.first, looksLikeDateOfBirth(day.0) {
                return form
            }
        }
        return nil
    }

    /// Result of sending the age check: the page the site answered with.
    struct Resolution {
        let page: ParsedPage
        let stillGated: Bool
    }

    /// Chooses the fields to submit for one form, keeping the hidden fields as they are.
    static func fieldsToSubmit(_ form: ParsedForm, settings: CrawlSettings) -> [(String, String)] {
        let month = max(1, min(12, settings.ageGateMonth))
        let day = max(1, min(31, settings.ageGateDay))
        let year = max(1900, settings.ageGateYear)
        var values: [(String, String)] = []
        for field in form.fields where !skippedOnSubmit.contains(field.type) {
            // Hidden fields go along unchanged, whatever their names look like.
            if field.type == "hidden" {
                values.append((field.name, field.value))
                continue
            }
            switch kind(of: field) {
            case .month:
                values.append((field.name, dateValue(field, zeroPadded: String(format: "%02d", month), plain: "\(month)", monthIndex: month)))
            case .day:
                values.append((field.name, dateValue(field, zeroPadded: String(format: "%02d", day), plain: "\(day)", monthIndex: nil)))
            case .year:
                values.append((field.name, dateValue(field, zeroPadded: "\(year)", plain: "\(year)", monthIndex: nil)))
            case .single:
                let value = field.type == "date"
                    ? String(format: "%04d-%02d-%02d", year, month, day)
                    : String(format: "%02d/%02d/%04d", month, day, year)
                values.append((field.name, value))
            case .none:
                values.append((field.name, field.value))
            }
        }
        if let submitName = form.submitName, !submitName.isEmpty {
            values.append((submitName, form.submitValue ?? "Submit"))
        }
        return values
    }

    /// Sends the date of birth to the form's action.
    static func submit(
        _ form: ParsedForm,
        pageURL: URL,
        settings: CrawlSettings,
        session: URLSession
    ) async -> Resolution? {
        let pairs = fieldsToSubmit(form, settings: settings)
        let encoded = pairs.map { "\(percentEncode($0.0))=\(percentEncode($0.1))" }.joined(separator: "&")
        let target = actionURL(for: form, pageURL: pageURL)
        guard var components = URLComponents(url: target, resolvingAgainstBaseURL: false) else { return nil }
        var request: URLRequest
        if form.method == "post" {
            request = URLRequest(url: target)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(encoded.utf8)
        } else {
            components.percentEncodedQuery = encoded
            guard let url = components.url else { return nil }
            request = URLRequest(url: url)
            request.httpMethod = "GET"
        }
        request.setValue(settings.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
        request.timeoutInterval = settings.requestTimeout

        var submitted: ParsedPage?
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                submitted = HTMLParser.parse(html: HTMLParser.decodeText(data), baseURL: http.url ?? target)
            }
        } catch {
            submitted = nil
        }

        // Ask for the original page again now that the site has had the answer.
        if let followUp = await fetchPage(pageURL, settings: settings, session: session) {
            let stillGated = dobForm(in: followUp.page.forms, pageText: nil) != nil
            if !stillGated { return Resolution(page: followUp.page, stillGated: false) }
            if let submitted {
                let submittedGated = dobForm(in: submitted.forms, pageText: nil) != nil
                if !submittedGated { return Resolution(page: submitted, stillGated: false) }
            }
            return Resolution(page: followUp.page, stillGated: true)
        }
        if let submitted {
            return Resolution(page: submitted, stillGated: dobForm(in: submitted.forms, pageText: nil) != nil)
        }
        return nil
    }

    private struct FetchedPage {
        let page: ParsedPage
        let text: String
    }

    private static func fetchPage(_ url: URL, settings: CrawlSettings, session: URLSession) async -> FetchedPage? {
        var request = URLRequest(url: url)
        request.setValue(settings.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
        request.timeoutInterval = settings.requestTimeout
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            let text = HTMLParser.decodeText(data)
            let page = HTMLParser.parse(html: text, baseURL: http.url ?? url)
            return FetchedPage(page: page, text: text)
        } catch {
            return nil
        }
    }

    // MARK: - Field matching

    private static func kind(of field: FormField) -> Kind? {
        if field.type == "date" { return .single }
        let hint = field.hint
        if hint.contains("bday-month") { return .month }
        if hint.contains("bday-day") { return .day }
        if hint.contains("bday-year") { return .year }
        let tokens = hint.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        for token in tokens {
            if token.contains("month") || token == "mm" || token == "mon" { return .month }
        }
        for token in tokens {
            if token.contains("year") || token == "yyyy" || token == "yy" || token == "yr" { return .year }
        }
        for token in tokens {
            if token == "day" || token == "dd" { return .day }
        }
        for token in tokens {
            if token.hasSuffix("day") && token != "birthday" && token != "bday" { return .day }
        }
        for token in tokens {
            if token == "dob" || token == "birth" || token == "birthdate" || token == "birthday"
                || token == "date" || token == "bday" || token == "bdate" {
                return .single
            }
        }
        if hint.contains("date of birth") || hint.contains("dateofbirth") {
            return .single
        }
        return nil
    }

    private static func looksLikeDateOfBirth(_ field: FormField) -> Bool {
        let hint = field.hint
        return hint.contains("dob") || hint.contains("birth") || field.type == "date" || hint.contains("bday")
    }

    private static func dateValue(_ field: FormField, zeroPadded: String, plain: String, monthIndex: Int?) -> String {
        guard field.type == "select", !field.options.isEmpty else {
            return zeroPadded
        }
        let options = field.options.filter { !$0.value.isEmpty }
        if let exact = options.first(where: { $0.value == zeroPadded }) { return exact.value }
        if let plainMatch = options.first(where: { $0.value == plain }) { return plainMatch.value }
        if let monthIndex {
            let padded = String(format: "%02d", monthIndex)
            if let paddedMatch = options.first(where: { $0.value == padded }) { return paddedMatch.value }
            let name = monthNames[monthIndex - 1]
            let prefix = String(name.prefix(3))
            if let named = options.first(where: { $0.label.lowercased().hasPrefix(prefix) || $0.value.lowercased().hasPrefix(prefix) }) {
                return named.value
            }
        }
        if let labelMatch = options.first(where: { $0.label == zeroPadded || $0.label == plain }) {
            return labelMatch.value
        }
        if let numeric = options.first(where: { Int($0.value) == Int(plain) }) {
            return numeric.value
        }
        return options.first?.value ?? zeroPadded
    }

    private static func actionURL(for form: ParsedForm, pageURL: URL) -> URL {
        guard let raw = form.action?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return pageURL }
        guard let url = URL(string: raw, relativeTo: pageURL)?.absoluteURL,
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return pageURL
        }
        return url
    }

    private static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
