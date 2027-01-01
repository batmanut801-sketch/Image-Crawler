//
//  RecrawlController.swift
//  Image Crawler
//
//  Runs a session's crawl settings again into a staging database seeded with
//  what the session already holds, so only new images come back. Nothing joins
//  the session until the user confirms them on the review screen.
//

import Foundation
import Combine

struct RecrawlRequest: Identifiable {
    let id = UUID()
    let sessionID: String
    let sessionName: String
}

@MainActor
final class RecrawlController: ObservableObject {
    enum Stage: Equatable {
        case running
        case review
        case adding
        case finished(added: Int, skipped: Int)
        case failed(String)
    }

    let request: RecrawlRequest

    @Published private(set) var stage: Stage = .running
    @Published private(set) var run: CrawlRun?
    @Published private(set) var candidates: [ImageRecord] = []
    @Published private(set) var existingCount = 0

    var sessionName: String {
        request.sessionName
    }

    /// The session's own database and start addresses, opened when the crawl starts.
    private var session: OpenSession?
    private var stagingDatabase: SessionDatabase?
    private var stagingDirectory: URL?
    private var existingURLs: Set<String> = []
    private var candidateMeta: [Int64: ImageExportRecord] = [:]
    private var phaseSubscription: AnyCancellable?
    private var started = false

    init(request: RecrawlRequest) {
        self.request = request
    }

    // MARK: - Crawl

    func start() async {
        guard !started else { return }
        started = true
        do {
            let open = try await SessionStore.openExisting(id: request.sessionID)
            session = open
            let urls = open.startURLs.filter { url in
                let scheme = url.scheme?.lowercased()
                return scheme == "http" || scheme == "https"
            }
            guard !urls.isEmpty else {
                stage = .failed("This session has no start address to crawl again.")
                return
            }
            let settings = open.settings ?? CrawlSettings()

            // Everything the session already holds, including its recently deleted images.
            let liveRecords = await open.database.exportRecords()
            let deletedRecords = await open.database.deletedExportRecords()
            var hashByURL: [String: String] = [:]
            for hashed in await open.database.hashedImages() {
                hashByURL[hashed.record.url] = hashed.hash
            }
            var knownURLs = Set<String>()
            for record in liveRecords {
                knownURLs.insert(record.url)
            }
            for record in deletedRecords {
                knownURLs.insert(record.url)
            }
            existingURLs = knownURLs
            existingCount = knownURLs.count

            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("recrawl-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            stagingDirectory = directory
            let staging = try SessionDatabase(fileURL: directory.appendingPathComponent("staging.sqlite"))
            stagingDatabase = staging
            await staging.seedExistingImages(knownURLs.map { url in
                (url: url, hash: hashByURL[url])
            })

            let crawlRun = CrawlRun(startURLs: urls, sessionName: open.name, sessionID: open.id, settings: settings, database: staging)
            run = crawlRun
            phaseSubscription = crawlRun.$phase
                .removeDuplicates()
                .sink { [weak self] phase in
                    guard phase != .running else { return }
                    Task { @MainActor [weak self] in
                        await self?.crawlFinished()
                    }
                }
            crawlRun.start()
        } catch {
            stage = .failed(error.localizedDescription)
        }
    }

    /// Called once the crawl stops for any reason: collects the images the
    /// session does not already have and moves to the review screen.
    func crawlFinished() async {
        guard stage == .running, let staging = stagingDatabase else { return }
        let records = await staging.records()
        let fresh = records.filter { !existingURLs.contains($0.url) }
        let metadata = await staging.exportRecords()
        candidateMeta = Dictionary(uniqueKeysWithValues: metadata.map { ($0.id, $0) })
        candidates = fresh
        stage = .review
    }

    // MARK: - Adding

    func addNewImages() async {
        guard stage == .review, let session, let staging = stagingDatabase else { return }
        stage = .adding
        let target = session.database
        let skipDuplicates = run?.settings.skipDuplicateImages ?? true
        var added = 0
        var skipped = 0
        for record in candidates {
            guard let data = await staging.imageData(id: record.id), !data.isEmpty else {
                skipped += 1
                continue
            }
            let meta = candidateMeta[record.id]
            let stagedTags = await staging.tags(for: record.id)
            let hash = ImageDecoding.contentHash(of: data)
            let outcome = await target.insertImage(
                url: record.url,
                sourcePage: meta?.sourcePage ?? record.sourcePage,
                mime: meta?.mime ?? "",
                byteSize: data.count,
                width: record.width,
                height: record.height,
                hash: hash,
                skipDuplicates: skipDuplicates,
                data: data,
                thumb: record.thumbData
            )
            if case .inserted(let newID) = outcome {
                if !stagedTags.isEmpty {
                    await target.setTags(ids: [newID], tags: stagedTags)
                }
                added += 1
            } else {
                skipped += 1
            }
        }
        await staging.close()
        stagingDatabase = nil
        removeStagingDirectory()
        phaseSubscription = nil
        stage = .finished(added: added, skipped: skipped)
    }

    // MARK: - Cleanup

    func cleanup() async {
        phaseSubscription = nil
        run?.stop()
        if let staging = stagingDatabase {
            await staging.close()
        }
        stagingDatabase = nil
        if let session {
            await session.database.close()
        }
        session = nil
        removeStagingDirectory()
    }

    private func removeStagingDirectory() {
        if let stagingDirectory {
            try? FileManager.default.removeItem(at: stagingDirectory)
        }
        stagingDirectory = nil
    }
}
