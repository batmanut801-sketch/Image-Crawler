//
//  CrawlRun.swift
//  Image Crawler
//
//  Drives one live crawl session and publishes gallery updates to SwiftUI.
//

import Foundation
import Combine

@MainActor
final class CrawlRun: ObservableObject {
    enum Phase: Equatable {
        case running
        case finished
        case stopped
        case timedOut
        case dataLimitReached

        var title: String {
            switch self {
            case .running: return "Crawling…"
            case .finished: return "Finished"
            case .stopped: return "Stopped"
            case .timedOut: return "Time limit reached"
            case .dataLimitReached: return "Data limit reached"
            }
        }
    }

    let startURLs: [URL]
    let startDepths: [String: Int]
    let sessionName: String
    let settings: CrawlSettings
    let database: SessionDatabase
    let sessionID: String?

    @Published var images: [ImageRecord] = []
    @Published var phase: Phase = .running
    @Published var pagesCrawled = 0
    @Published var pagesQueued = 1
    @Published var imagesQueued = 0
    @Published var currentDepth = 0
    @Published var blockedByRobots = 0
    @Published var robotsCrawlDelay: TimeInterval?
    @Published var bytesSaved = 0
    @Published var lastError: String?
    @Published var selectedImage: ImageRecord?
    @Published private(set) var startedAt: Date?
    @Published private(set) var isPaused = false

    private var task: Task<Void, Never>?
    private let gate = CrawlGate()

    init(startURLs: [URL], startDepths: [String: Int] = [:], sessionName: String, sessionID: String? = nil, settings: CrawlSettings, database: SessionDatabase) {
        self.startURLs = startURLs
        self.startDepths = startDepths
        self.sessionName = sessionName
        self.sessionID = sessionID
        self.settings = settings
        self.database = database
    }

    var isRunning: Bool {
        phase == .running
    }

    var startLabel: String {
        guard let first = startURLs.first else { return "" }
        if startURLs.count > 1 {
            return "\(first.absoluteString) +\(startURLs.count - 1) more"
        }
        return first.absoluteString
    }

    func start() {
        guard task == nil else { return }
        startedAt = Date()
        task = Task { [weak self] in
            guard let self else { return }
            await CrawlEngine.run(startURLs: self.startURLs, startDepths: self.startDepths, settings: self.settings, database: self.database, gate: self.gate) { [weak self] event in
                guard let self else { return }
                await self.handle(event)
            }
        }
    }

    func pause() {
        guard isRunning, !isPaused else { return }
        isPaused = true
        Task { await gate.pause() }
    }

    func resume() {
        guard isRunning, isPaused else { return }
        isPaused = false
        Task { await gate.resume() }
    }

    func stop() {
        task?.cancel()
    }

    private func handle(_ event: CrawlEvent) {
        switch event {
        case .progress(let progress):
            pagesCrawled = progress.pagesCrawled
            pagesQueued = progress.pagesQueued
            imagesQueued = progress.imagesQueued
            currentDepth = progress.currentDepth
            blockedByRobots = progress.blockedByRobots
            robotsCrawlDelay = progress.robotsCrawlDelay
            bytesSaved = progress.bytesSaved
        case .page(_, _, let error):
            if let error {
                lastError = error
            }
        case .image(let record):
            images.append(record)
        case .finished(let summary):
            if let error = summary.lastError {
                lastError = error
            }
            if let sessionID {
                CrawlHistoryStore.shared.record(
                    sessionID: sessionID,
                    sessionName: sessionName,
                    startAddress: startURLs.first?.absoluteString ?? "",
                    imagesSaved: summary.imagesSaved,
                    error: summary.lastError
                )
            }
            CrawlFinishNotifier.notifyIfFinishedInBackground(sessionName: sessionName, imagesSaved: summary.imagesSaved)
            if summary.cancelled {
                if summary.stoppedByTimeLimit {
                    phase = .timedOut
                } else if summary.stoppedByDataLimit {
                    phase = .dataLimitReached
                } else {
                    phase = .stopped
                }
            } else {
                phase = .finished
            }
            isPaused = false
            task = nil
        }
    }
}
