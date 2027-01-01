//
//  CrawlEngine.swift
//  Image Crawler
//
//  A parallel breadth-first crawler built on structured concurrency. One task
//  group holds every page fetch and image download; a shared limiter keeps the
//  number of in-flight requests at the configured number of threads.
//

import Foundation

struct CrawlProgress: Sendable {
    var pagesCrawled: Int
    var pagesQueued: Int
    var imagesQueued: Int
    var currentDepth: Int
    var blockedByRobots: Int
    var robotsCrawlDelay: TimeInterval?
    var bytesSaved: Int = 0
}

struct CrawlSummary: Sendable {
    var pagesCrawled: Int
    var imagesSaved: Int
    var cancelled: Bool
    var lastError: String?
    var stoppedByTimeLimit: Bool = false
    var stoppedByDataLimit: Bool = false
}

enum CrawlEvent: Sendable {
    case progress(CrawlProgress)
    case page(url: String, depth: Int, error: String?)
    case image(ImageRecord)
    case finished(CrawlSummary)
}

/// A FIFO counting semaphore for async code.
actor AsyncLimiter {
    private let limit: Int
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.limit = max(1, limit)
    }

    func acquire() async {
        if active < limit {
            active += 1
        } else {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                waiters.append(continuation)
            }
        }
    }

    func release() {
        if waiters.isEmpty {
            active = max(0, active - 1)
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }
}

/// Holds every request while the crawl is paused, then lets them go on where they stopped.
actor CrawlGate {
    private var paused = false

    func pause() {
        paused = true
    }

    func resume() {
        paused = false
    }

    var isPaused: Bool {
        paused
    }

    func waitIfPaused() async {
        while paused {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
    }
}

enum CrawlEngine {
    private struct PageResult: Sendable {
        let url: URL
        let depth: Int
        let status: Int
        let links: [URL]
        let images: [URL]
        let errorDescription: String?
        var blocked: Bool = false
        var title: String? = nil
        var crawlDelay: TimeInterval? = nil
        var personTags: [String] = []
    }

    private struct ImageResult: Sendable {
        let url: String
        let record: ImageRecord?
        let errorDescription: String?
        var blocked: Bool = false
        var duplicateSkipped: Bool = false
        var crawlDelay: TimeInterval? = nil
    }

    private enum WorkResult: Sendable {
        case page(PageResult)
        case image(ImageResult)
    }

    private static let skippedLinkExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "svg", "ico", "bmp", "avif", "tif", "tiff",
        "pdf", "zip", "rar", "7z", "gz", "tar",
        "mp3", "mp4", "m4a", "m4v", "mov", "avi", "mkv", "wav", "ogg", "flac",
        "css", "js", "json", "xml", "rss", "atom",
        "woff", "woff2", "ttf", "otf", "eot",
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "csv", "exe", "dmg", "apk", "ics", "vcf"
    ]

    private static let skippedImageExtensions: Set<String> = [
        "html", "htm", "css", "js", "json", "xml", "pdf", "zip", "mp4", "mp3", "mov", "doc", "docx"
    ]

    // MARK: - Entry point

    static func run(
        startURLs: [URL],
        startDepths: [String: Int] = [:],
        settings: CrawlSettings,
        database: SessionDatabase,
        gate: CrawlGate? = nil,
        onEvent: @escaping @Sendable (CrawlEvent) async -> Void
    ) async {
        let limiter = AsyncLimiter(limit: max(1, min(settings.concurrency, 32)))
        let robots = RobotsCache()
        let pacer = HostPacer()
        let session = makeSession(timeout: settings.requestTimeout)
        defer { session.finishTasksAndInvalidate() }
        await AntiBot.prepare()
        // Tags given to images before are applied to the same image when it is crawled again.
        let carriedTags = await TagCarryOver.load()
        // Rules the user set up tag matching images as they are saved.
        let autoTagRules = AutoTagRuleStore.enabledRulesSnapshot()

        var seenStartKeys = Set<String>()
        var starts: [(url: URL, depth: Int)] = []
        for url in startURLs {
            if seenStartKeys.insert(pageKey(for: url, settings: settings)).inserted {
                starts.append((url: url, depth: max(0, startDepths[url.absoluteString] ?? 0)))
            }
        }
        guard !starts.isEmpty else {
            await onEvent(.finished(CrawlSummary(pagesCrawled: 0, imagesSaved: 0, cancelled: false, lastError: "No start address.")))
            return
        }

        let startURLList = starts.map { $0.url }
        let allowedHosts = Set(startURLList.map { normalizedHost(of: $0) })
        let pathScopes = startURLList.map { scopePrefix(for: $0) }

        var seenPages = Set(startURLList.map { pageKey(for: $0, settings: settings) })
        var seenImages = Set<String>()
        var pagesQueued = starts.count
        var pagesQueuedByHost: [String: Int] = [:]
        for start in starts {
            pagesQueuedByHost[normalizedHost(of: start.url), default: 0] += 1
        }
        var pagesCrawled = 0
        var imagesQueued = 0
        var imagesSaved = 0
        var duplicatesSkipped = Int((await database.meta("duplicates_skipped")) ?? "") ?? 0
        var currentDepth = 0
        var blockedByRobots = 0
        var robotsDelaySeen: TimeInterval?
        var lastError: String?
        let deadline: Date? = settings.timeLimit > 0 ? Date().addingTimeInterval(settings.timeLimit) : nil
        let dataLimitBytes = settings.dataLimitBytes
        var bytesSaved = 0
        var stoppedByTimeLimit = false
        var stoppedByDataLimit = false
        func pastDeadline() -> Bool {
            guard let deadline else { return false }
            return Date() >= deadline
        }
        func dataLimitReached() -> Bool {
            dataLimitBytes > 0 && Int64(bytesSaved) >= dataLimitBytes
        }
        func stoppedQueueing() -> Bool {
            stoppedByTimeLimit || stoppedByDataLimit
        }

        await onEvent(.progress(CrawlProgress(pagesCrawled: 0, pagesQueued: starts.count, imagesQueued: 0, currentDepth: 0, blockedByRobots: 0, robotsCrawlDelay: nil, bytesSaved: 0)))

        await withTaskGroup(of: WorkResult.self) { group in
            for start in starts {
                group.addTask {
                    let result = await fetchPage(url: start.url, depth: start.depth, settings: settings, session: session, limiter: limiter, robots: robots, pacer: pacer, allowedHosts: allowedHosts, pathScopes: pathScopes, deadline: deadline, gate: gate)
                    return .page(result)
                }
            }

            while let work = await group.next() {
                if pastDeadline() && !stoppedByTimeLimit {
                    stoppedByTimeLimit = true
                    group.cancelAll()
                }
                if dataLimitReached() && !stoppedByDataLimit {
                    stoppedByDataLimit = true
                    group.cancelAll()
                }
                switch work {
                case .page(let page):
                    pagesCrawled += 1
                    currentDepth = max(currentDepth, page.depth)
                    if page.blocked {
                        blockedByRobots += 1
                    }
                    if let delay = page.crawlDelay {
                        robotsDelaySeen = max(robotsDelaySeen ?? 0, delay)
                    }
                    await database.recordPage(url: page.url.absoluteString, depth: page.depth, status: page.status, imagesFound: page.images.count, title: page.title)
                    if let error = page.errorDescription, !page.blocked {
                        lastError = "\(page.url.absoluteString) — \(error)"
                    }
                    await onEvent(.page(url: page.url.absoluteString, depth: page.depth, error: page.errorDescription))

                    if page.depth < settings.maxDepth && !stoppedQueueing() {
                        for link in page.links {
                            if Task.isCancelled || stoppedQueueing() || pagesQueued >= settings.maxPages { break }
                            let host = normalizedHost(of: link)
                            if settings.maxPagesPerHost > 0, pagesQueuedByHost[host, default: 0] >= settings.maxPagesPerHost {
                                continue
                            }
                            if seenPages.insert(pageKey(for: link, settings: settings)).inserted {
                                pagesQueued += 1
                                pagesQueuedByHost[host, default: 0] += 1
                                let nextDepth = page.depth + 1
                                group.addTask {
                                    let result = await fetchPage(url: link, depth: nextDepth, settings: settings, session: session, limiter: limiter, robots: robots, pacer: pacer, allowedHosts: allowedHosts, pathScopes: pathScopes, deadline: deadline, gate: gate)
                                    return .page(result)
                                }
                            }
                        }
                    }

                    var imagesFromPage = 0
                    for imageURL in page.images {
                        if Task.isCancelled || stoppedQueueing() || imagesQueued >= settings.maxImages { break }
                        if settings.maxImagesPerPage > 0 && imagesFromPage >= settings.maxImagesPerPage { break }
                        if seenImages.insert(imageURL.absoluteString).inserted {
                            imagesQueued += 1
                            imagesFromPage += 1
                            let sourcePage = page.url.absoluteString
                            let pageTags = page.personTags
                            group.addTask {
                                let result = await downloadImage(url: imageURL, sourcePage: sourcePage, settings: settings, session: session, limiter: limiter, robots: robots, pacer: pacer, database: database, deadline: deadline, carriedTags: carriedTags, autoTagRules: autoTagRules, pageTags: pageTags, gate: gate)
                                return .image(result)
                            }
                        }
                    }

                    await onEvent(.progress(CrawlProgress(pagesCrawled: pagesCrawled, pagesQueued: pagesQueued, imagesQueued: imagesQueued, currentDepth: currentDepth, blockedByRobots: blockedByRobots, robotsCrawlDelay: robotsDelaySeen, bytesSaved: bytesSaved)))

                case .image(let image):
                    if image.blocked {
                        blockedByRobots += 1
                    }
                    if image.duplicateSkipped {
                        duplicatesSkipped += 1
                    }
                    if let delay = image.crawlDelay {
                        robotsDelaySeen = max(robotsDelaySeen ?? 0, delay)
                    }
                    if let record = image.record {
                        imagesSaved += 1
                        bytesSaved += record.byteSize
                        await onEvent(.image(record))
                    }
                    await onEvent(.progress(CrawlProgress(pagesCrawled: pagesCrawled, pagesQueued: pagesQueued, imagesQueued: imagesQueued, currentDepth: currentDepth, blockedByRobots: blockedByRobots, robotsCrawlDelay: robotsDelaySeen, bytesSaved: bytesSaved)))
                }
            }
        }

        await database.setMeta("finished_at", String(Date().timeIntervalSince1970))
        await database.setMeta("image_count", String(imagesSaved))
        await database.setMeta("duplicates_skipped", String(duplicatesSkipped))
        await onEvent(.finished(CrawlSummary(pagesCrawled: pagesCrawled, imagesSaved: imagesSaved, cancelled: Task.isCancelled || stoppedByTimeLimit || stoppedByDataLimit, lastError: lastError, stoppedByTimeLimit: stoppedByTimeLimit, stoppedByDataLimit: stoppedByDataLimit)))
    }

    // MARK: - Pages

    private static func fetchPage(
        url: URL,
        depth: Int,
        settings: CrawlSettings,
        session: URLSession,
        limiter: AsyncLimiter,
        robots: RobotsCache,
        pacer: HostPacer,
        allowedHosts: Set<String>,
        pathScopes: [String],
        deadline: Date?,
        gate: CrawlGate?
    ) async -> PageResult {
        await gate?.waitIfPaused()
        if let deadline, Date() >= deadline {
            return PageResult(url: url, depth: depth, status: 0, links: [], images: [], errorDescription: nil)
        }
        await limiter.acquire()
        await gate?.waitIfPaused()
        if Task.isCancelled {
            await limiter.release()
            return PageResult(url: url, depth: depth, status: 0, links: [], images: [], errorDescription: nil)
        }
        let host = url.host ?? ""
        var crawlDelay: TimeInterval?
        var effectiveDelay = settings.hostDelay
        if settings.respectRobotsTxt {
            let policy = await robots.policy(for: url, session: session, userAgent: settings.userAgent)
            crawlDelay = policy.crawlDelay
            if effectiveDelay <= 0, let declared = policy.crawlDelay {
                effectiveDelay = declared
            }
            if !policy.allowed {
                await limiter.release()
                return PageResult(url: url, depth: depth, status: 0, links: [], images: [], errorDescription: "Blocked by robots.txt", blocked: true, crawlDelay: crawlDelay)
            }
        }
        await pacer.waitTurn(host: host, minimumInterval: effectiveDelay)
        await gate?.waitIfPaused()
        if let deadline, Date() >= deadline {
            await limiter.release()
            return PageResult(url: url, depth: depth, status: 0, links: [], images: [], errorDescription: nil)
        }
        var result = await fetchPageBody(url: url, depth: depth, settings: settings, session: session, allowedHosts: allowedHosts, pathScopes: pathScopes)
        result.crawlDelay = crawlDelay
        await limiter.release()
        return result
    }

    private static func fetchPageBody(
        url: URL,
        depth: Int,
        settings: CrawlSettings,
        session: URLSession,
        allowedHosts: Set<String>,
        pathScopes: [String]
    ) async -> PageResult {
        if Task.isCancelled {
            return PageResult(url: url, depth: depth, status: 0, links: [], images: [], errorDescription: nil)
        }
        var attempt = 0
        while true {
            var request = URLRequest(url: url)
            request.setValue(settings.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
            request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
            request.timeoutInterval = settings.requestTimeout

            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    return PageResult(url: url, depth: depth, status: 0, links: [], images: [], errorDescription: "No response")
                }
                let mime = (http.mimeType ?? "").lowercased()
                if attempt < 2, !Task.isCancelled, AntiBot.isChallenge(status: http.statusCode, data: data, mime: mime) {
                    let solved = await AntiBot.solve(url: http.url ?? url, settings: settings)
                    attempt += 1
                    if !solved {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                    }
                    continue
                }
                guard (200..<300).contains(http.statusCode) else {
                    return PageResult(url: url, depth: depth, status: http.statusCode, links: [], images: [], errorDescription: "HTTP \(http.statusCode)")
                }
                let finalURL = http.url ?? url
                if !mime.isEmpty && !mime.contains("html") && !mime.contains("xml") {
                    return PageResult(url: finalURL, depth: depth, status: http.statusCode, links: [], images: [], errorDescription: nil)
                }
                guard data.count <= 8_000_000 else {
                    return PageResult(url: finalURL, depth: depth, status: http.statusCode, links: [], images: [], errorDescription: "Page too large")
                }
                let html = decodeText(data)
                let parsed = HTMLParser.parse(html: html, baseURL: finalURL)
                var working = parsed
                if settings.fillAgeGate, let gate = AgeGate.dobForm(in: parsed.forms, pageText: html) {
                    if let solved = await AgeGate.submit(gate, pageURL: finalURL, settings: settings, session: session) {
                        working = solved.page
                    }
                }
                let links = working.links.filter { acceptLink($0, settings: settings, allowedHosts: allowedHosts, pathScopes: pathScopes) }
                let images = working.imageURLs.filter { acceptImage($0, settings: settings, allowedHosts: allowedHosts) }
                let personTags = PersonTagExtractor.tags(fromHTML: html, pageURL: finalURL, links: working.links, images: working.imageURLs)
                return PageResult(url: finalURL, depth: depth, status: http.statusCode, links: links, images: images, errorDescription: nil, title: working.title ?? parsed.title, personTags: personTags)
            } catch {
                if Task.isCancelled {
                    return PageResult(url: url, depth: depth, status: 0, links: [], images: [], errorDescription: nil)
                }
                return PageResult(url: url, depth: depth, status: 0, links: [], images: [], errorDescription: error.localizedDescription)
            }
        }
    }

    // MARK: - Images

    private static func downloadImage(
        url: URL,
        sourcePage: String,
        settings: CrawlSettings,
        session: URLSession,
        limiter: AsyncLimiter,
        robots: RobotsCache,
        pacer: HostPacer,
        database: SessionDatabase,
        deadline: Date?,
        carriedTags: TagCarryOver,
        autoTagRules: [AutoTagRule],
        pageTags: [String],
        gate: CrawlGate?
    ) async -> ImageResult {
        // A continued session already holds this image: leave it untouched.
        await gate?.waitIfPaused()
        if await database.hasImage(url: url.absoluteString) {
            return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
        }
        if let deadline, Date() >= deadline {
            return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
        }
        await limiter.acquire()
        await gate?.waitIfPaused()
        if Task.isCancelled {
            await limiter.release()
            return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
        }
        let host = url.host ?? ""
        var crawlDelay: TimeInterval?
        var effectiveDelay = settings.hostDelay
        if settings.respectRobotsTxt {
            let policy = await robots.policy(for: url, session: session, userAgent: settings.userAgent)
            crawlDelay = policy.crawlDelay
            if effectiveDelay <= 0, let declared = policy.crawlDelay {
                effectiveDelay = declared
            }
            if !policy.allowed {
                await limiter.release()
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: "Blocked by robots.txt", blocked: true, crawlDelay: crawlDelay)
            }
        }
        await pacer.waitTurn(host: host, minimumInterval: effectiveDelay)
        await gate?.waitIfPaused()
        if let deadline, Date() >= deadline {
            await limiter.release()
            return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
        }
        var result = await downloadImageBody(url: url, sourcePage: sourcePage, settings: settings, session: session, database: database, carriedTags: carriedTags, autoTagRules: autoTagRules, pageTags: pageTags)
        result.crawlDelay = crawlDelay
        await limiter.release()
        return result
    }

    private static func downloadImageBody(
        url: URL,
        sourcePage: String,
        settings: CrawlSettings,
        session: URLSession,
        database: SessionDatabase,
        carriedTags: TagCarryOver,
        autoTagRules: [AutoTagRule],
        pageTags: [String]
    ) async -> ImageResult {
        if Task.isCancelled {
            return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
        }
        var request = URLRequest(url: url)
        request.setValue(settings.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.6", forHTTPHeaderField: "Accept")
        request.timeoutInterval = settings.requestTimeout

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: "No response")
            }
            guard (200..<300).contains(http.statusCode) else {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: "HTTP \(http.statusCode)")
            }
            guard data.count <= 30_000_000 else {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: "Image too large")
            }
            guard data.count >= max(settings.minImageBytes, 0) else {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
            }
            guard let info = ImageDecoding.inspect(data: data) else {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: "Not an image")
            }
            if !settings.allowsImageFormat(ImageDecoding.format(of: data)) {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
            }
            if settings.minImageSide > 0 && (info.width < settings.minImageSide || info.height < settings.minImageSide) {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
            }
            if settings.minImageWidth > 0 && info.width < settings.minImageWidth {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
            }
            if settings.minImageHeight > 0 && info.height < settings.minImageHeight {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
            }
            let thumb = ImageDecoding.thumbnailData(from: data, maxPixel: 360) ?? (data.count < 300_000 ? data : Data())
            let headerMime = (http.mimeType ?? "").lowercased()
            let mime = headerMime.isEmpty ? (info.typeIdentifier ?? "image") : headerMime
            let hash = ImageDecoding.contentHash(of: data)
            let outcome = await database.insertImage(url: url.absoluteString, sourcePage: sourcePage, mime: mime, byteSize: data.count, width: info.width, height: info.height, hash: hash, skipDuplicates: settings.skipDuplicateImages, data: data, thumb: thumb)
            switch outcome {
            case .inserted(let imageID):
                var appliedTags = Set<String>()
                if !carriedTags.isEmpty {
                    appliedTags.formUnion(carriedTags.tags(url: url.absoluteString, hash: hash))
                }
                if !autoTagRules.isEmpty {
                    let formatLabel = CrawlEngine.formatLabel(for: ImageDecoding.format(of: data))
                    appliedTags.formUnion(AutoTagMatcher.tags(for: url.absoluteString, width: info.width, formatLabel: formatLabel, rules: autoTagRules))
                }
                if !pageTags.isEmpty {
                    appliedTags.formUnion(pageTags)
                }
                if !appliedTags.isEmpty {
                    await database.setTags(ids: [imageID], tags: Array(appliedTags))
                }
                let record = ImageRecord(id: imageID, url: url.absoluteString, sourcePage: sourcePage, width: info.width, height: info.height, byteSize: data.count, thumbData: thumb, createdAt: Date().timeIntervalSince1970)
                return ImageResult(url: url.absoluteString, record: record, errorDescription: nil)
            case .duplicateHash:
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil, duplicateSkipped: true)
            case .duplicateURL:
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
            case .failed:
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
            }
        } catch {
            if Task.isCancelled {
                return ImageResult(url: url.absoluteString, record: nil, errorDescription: nil)
            }
            return ImageResult(url: url.absoluteString, record: nil, errorDescription: error.localizedDescription)
        }
    }

    // MARK: - Filtering

    private static func acceptLink(_ url: URL, settings: CrawlSettings, allowedHosts: Set<String>, pathScopes: [String]) -> Bool {
        let extensionName = url.pathExtension.lowercased()
        if !extensionName.isEmpty && skippedLinkExtensions.contains(extensionName) {
            return false
        }
        if settings.sameHostOnly && !allowedHosts.contains(normalizedHost(of: url)) {
            return false
        }
        if settings.stayInsideStartFolder && !pathScopes.contains(where: { url.path.hasPrefix($0) }) {
            return false
        }
        return matchesTerms(url.absoluteString.lowercased(), includes: settings.includeTerms, excludes: settings.excludeTerms)
    }

    private static func acceptImage(_ url: URL, settings: CrawlSettings, allowedHosts: Set<String>) -> Bool {
        let extensionName = url.pathExtension.lowercased()
        if !extensionName.isEmpty && skippedImageExtensions.contains(extensionName) {
            return false
        }
        if isHostBlocked(url, settings: settings) {
            return false
        }
        if !isHostAllowed(url, settings: settings) {
            return false
        }
        if !settings.allowCrossHostImages && !allowedHosts.contains(normalizedHost(of: url)) {
            return false
        }
        let lowered = url.absoluteString.lowercased()
        for term in settings.excludeTerms where lowered.contains(term) {
            return false
        }
        return true
    }

    private static func isHostBlocked(_ url: URL, settings: CrawlSettings) -> Bool {
        let hosts = settings.skipHosts
        guard !hosts.isEmpty else { return false }
        let host = normalizedHost(of: url)
        guard !host.isEmpty else { return false }
        for entry in hosts {
            let blocked = entry.hasPrefix("www.") ? String(entry.dropFirst(4)) : entry
            if !blocked.isEmpty && (host == blocked || host.hasSuffix("." + blocked)) {
                return true
            }
        }
        return false
    }

    private static func isHostAllowed(_ url: URL, settings: CrawlSettings) -> Bool {
        let allowed = settings.allowedImageHosts
        guard !allowed.isEmpty else { return true }
        let host = normalizedHost(of: url)
        guard !host.isEmpty else { return false }
        for entry in allowed {
            let wanted = entry.hasPrefix("www.") ? String(entry.dropFirst(4)) : entry
            if !wanted.isEmpty && (host == wanted || host.hasSuffix("." + wanted)) {
                return true
            }
        }
        return false
    }

    private static func matchesTerms(_ loweredURL: String, includes: [String], excludes: [String]) -> Bool {
        for term in excludes where loweredURL.contains(term) {
            return false
        }
        if includes.isEmpty { return true }
        for term in includes where loweredURL.contains(term) {
            return true
        }
        return false
    }

    // MARK: - Helpers

    private static func formatLabel(for format: ImageFormat) -> String {
        switch format {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .gif: return "GIF"
        case .webp: return "WebP"
        case .other: return "Other"
        }
    }

    /// The key pages are deduplicated by; with query strings ignored, variants that
    /// differ only in their ?query part share one key.
    private static func pageKey(for url: URL, settings: CrawlSettings) -> String {
        guard settings.ignoreQueryStrings else { return url.absoluteString }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.query = nil
        components?.percentEncodedQuery = nil
        return components?.url?.absoluteString ?? url.absoluteString
    }

    private static func normalizedHost(of url: URL) -> String {
        var host = (url.host ?? "").lowercased()
        if host.hasPrefix("www.") {
            host = String(host.dropFirst(4))
        }
        return host
    }

    private static func scopePrefix(for startURL: URL) -> String {
        var directory = startURL.deletingLastPathComponent().path
        if directory.isEmpty {
            directory = "/"
        }
        if !directory.hasSuffix("/") {
            directory += "/"
        }
        return directory
    }

    private static func decodeText(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        if let text = String(data: data, encoding: .isoLatin1) {
            return text
        }
        return ""
    }

    private static func makeSession(timeout: Double) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = max(3, timeout)
        configuration.timeoutIntervalForResource = max(30, timeout * 2)
        configuration.httpMaximumConnectionsPerHost = 8
        configuration.httpShouldSetCookies = true
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpCookieStorage = .shared
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }
}
