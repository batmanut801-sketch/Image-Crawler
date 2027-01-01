//
//  SessionCompareView.swift
//  Image Crawler
//
//  Two saved sessions compared side by side, one card per metric with the
//  larger value highlighted.
//

import SwiftUI
import UIKit

struct SessionComparison: Identifiable, Hashable {
    let first: SessionSummary
    let second: SessionSummary

    var id: String { "\(first.id)-\(second.id)" }
}

struct CompareSessionPicker: View {
    let base: SessionSummary
    let sessions: [SessionSummary]
    var title: String = "Compare with"
    let onPick: (SessionSummary) -> Void

    @Environment(\.dismiss) private var dismiss

    private var candidates: [SessionSummary] {
        sessions.filter { $0.id != base.id }
    }

    var body: some View {
        NavigationStack {
            List {
                if candidates.isEmpty {
                    Text("Save another session to compare with this one.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(candidates) { session in
                        Button {
                            onPick(session)
                        } label: {
                            SessionRow(summary: session)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct SessionCompareView: View {
    let first: SessionSummary
    let second: SessionSummary

    @Environment(\.appAccentColor) private var accent

    @State private var firstStats: SessionStats?
    @State private var secondStats: SessionStats?
    @State private var firstPagesWithImages = 0
    @State private var secondPagesWithImages = 0
    @State private var firstDeleted = 0
    @State private var secondDeleted = 0
    @State private var firstDeletedBytes = 0
    @State private var secondDeletedBytes = 0
    @State private var firstCrawlSeconds: Double?
    @State private var secondCrawlSeconds: Double?
    @State private var isLoading = true
    @State private var shareFile: SharePayload?
    @State private var copiedNotice: String?
    @State private var sharedSlideshowItems: [SlideshowItem] = []
    @State private var slideshowRequest: SlideshowRequest?
    @State private var onlyFirst: [ImageRecord] = []
    @State private var onlySecond: [ImageRecord] = []
    @State private var bothImages: [ImageRecord] = []

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if let firstStats, let secondStats {
                ScrollView {
                    VStack(spacing: 12) {
                        headerRow
                        metricCard("Images", first: firstStats.imageCount, second: secondStats.imageCount) {
                            "\($0)"
                        }
                        metricCard("Storage", first: firstStats.totalBytes, second: secondStats.totalBytes) {
                            ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
                        }
                        metricCard("Pages", first: firstStats.pageCount, second: secondStats.pageCount) {
                            "\($0)"
                        }
                        crawlTimeCard
                        metricCard("Pages with 2xx success", first: firstStats.status2xx, second: secondStats.status2xx) {
                            "\($0)"
                        }
                        metricCard("Pages with 3xx redirect", first: firstStats.status3xx, second: secondStats.status3xx) {
                            "\($0)"
                        }
                        metricCard("Pages with 4xx client error", first: firstStats.status4xx, second: secondStats.status4xx) {
                            "\($0)"
                        }
                        metricCard("Pages with 5xx server error", first: firstStats.status5xx, second: secondStats.status5xx) {
                            "\($0)"
                        }
                        metricCard("Pages with no response", first: firstStats.statusNone, second: secondStats.statusNone) {
                            "\($0)"
                        }
                        metricCard("Pages with images", first: firstPagesWithImages, second: secondPagesWithImages) {
                            "\($0)"
                        }
                        metricCard("Duplicates skipped", first: firstStats.duplicatesSkipped, second: secondStats.duplicatesSkipped) {
                            "\($0)"
                        }
                        metricCard("Recently deleted", first: firstDeleted, second: secondDeleted) {
                            "\($0)"
                        }
                        metricCard("Deleted storage", first: firstDeletedBytes, second: secondDeletedBytes) {
                            byteText($0)
                        }
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView("No data", systemImage: "chart.bar", description: Text("These sessions have no statistics yet."))
            }
        }
        .navigationTitle("Compare sessions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if firstStats != nil && secondStats != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        startSharedSlideshow()
                    } label: {
                        Image(systemName: "play.rectangle")
                    }
                    .disabled(sharedSlideshowItems.isEmpty)
                    .accessibilityLabel("Play slideshow")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareComparison()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share comparison")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            copyComparison()
                        } label: {
                            Label("Copy comparison", systemImage: "doc.on.doc")
                        }
                        Button {
                            exportCSV()
                        } label: {
                            Label("Export CSV", systemImage: "tablecells")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More actions")
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let copiedNotice {
                Text(copiedNotice)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
        .fullScreenCover(item: $slideshowRequest) { request in
            SlideshowView(title: request.title, items: request.items)
        }
        .task { await load() }
    }

    private func comparisonText() -> String? {
        guard let firstStats, let secondStats else { return nil }
        let lines: [String] = [
            "Image Crawler — session comparison",
            "",
            "Metric\t\(first.name)\t\(second.name)",
            "Images\t\(firstStats.imageCount)\t\(secondStats.imageCount)",
            "Storage\t\(byteText(firstStats.totalBytes))\t\(byteText(secondStats.totalBytes))",
            "Pages\t\(firstStats.pageCount)\t\(secondStats.pageCount)",
            "Crawl time\t\(crawlTimeText(firstCrawlSeconds))\t\(crawlTimeText(secondCrawlSeconds))",
            "2xx success\t\(firstStats.status2xx)\t\(secondStats.status2xx)",
            "3xx redirect\t\(firstStats.status3xx)\t\(secondStats.status3xx)",
            "4xx client error\t\(firstStats.status4xx)\t\(secondStats.status4xx)",
            "5xx server error\t\(firstStats.status5xx)\t\(secondStats.status5xx)",
            "No response\t\(firstStats.statusNone)\t\(secondStats.statusNone)",
            "Pages with images\t\(firstPagesWithImages)\t\(secondPagesWithImages)",
            "Duplicates skipped\t\(firstStats.duplicatesSkipped)\t\(secondStats.duplicatesSkipped)"
        ]
        return lines.joined(separator: "\n").appending("\n")
    }

    private func shareComparison() {
        guard let text = comparisonText() else { return }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("session-comparison.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    private func copyComparison() {
        guard let text = comparisonText() else { return }
        UIPasteboard.general.string = text
        let message = "Comparison copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func exportCSV() {
        var lines: [[String]] = [["Section", "Session", "Width", "Height", "File size bytes", "URL"]]
        for record in onlyFirst {
            lines.append(csvRow(section: "Only in A", session: first.name, record: record))
        }
        for record in onlySecond {
            lines.append(csvRow(section: "Only in B", session: second.name, record: record))
        }
        for record in bothImages {
            lines.append(csvRow(section: "In both", session: first.name, record: record))
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("session-comparison.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    private func csvRow(section: String, session: String, record: ImageRecord) -> [String] {
        [section, session, "\(record.width)", "\(record.height)", "\(record.byteSize)", record.url]
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            Text(first.name)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
            Text(second.name)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func metricCard(_ title: String, first firstValue: Int, second secondValue: Int, format: (Int) -> String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                valueText(format(firstValue), isHigher: firstValue > secondValue)
                valueText(format(secondValue), isHigher: secondValue > firstValue)
            }
            if firstValue == secondValue {
                Text("Equal in both sessions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var crawlTimeCard: some View {
        let first = firstCrawlSeconds
        let second = secondCrawlSeconds
        let bothKnown = first != nil && second != nil
        return VStack(alignment: .leading, spacing: 8) {
            Text("Crawl time")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                valueText(crawlTimeText(first), isHigher: bothKnown && (first ?? 0) > (second ?? 0))
                valueText(crawlTimeText(second), isHigher: bothKnown && (second ?? 0) > (first ?? 0))
            }
            if first == second {
                Text("Equal in both sessions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func crawlTimeText(_ seconds: Double?) -> String {
        guard let seconds else { return "—" }
        return SessionSummary.formatDuration(seconds)
    }

    private func valueText(_ text: String, isHigher: Bool) -> some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(isHigher ? accent : Color.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
    }

    private func startSharedSlideshow() {
        guard !sharedSlideshowItems.isEmpty else { return }
        slideshowRequest = SlideshowRequest(title: "Shared images", items: sharedSlideshowItems)
    }

    private struct SessionImages {
        let records: [ImageRecord]
        let hashes: [Int64: String]
    }

    private func loadImages(from database: SessionDatabase) async -> SessionImages {
        let records = await database.records()
        var map: [Int64: String] = [:]
        for item in await database.hashedImages() {
            map[item.record.id] = item.hash
        }
        return SessionImages(records: records, hashes: map)
    }

    private func load() async {
        var firstImages: SessionImages?
        var secondImages: SessionImages?
        if let database = try? SessionDatabase(fileURL: SessionStore.directory(for: first.id).appendingPathComponent(SessionStore.databaseFileName)) {
            firstStats = await database.stats()
            firstPagesWithImages = await database.pages().filter { $0.imageCount > 0 }.count
            let firstDeletedImages = await database.deletedImages()
            firstDeleted = firstDeletedImages.count
            firstDeletedBytes = firstDeletedImages.reduce(0) { $0 + $1.byteSize }
            firstCrawlSeconds = await crawlDuration(in: database)
            firstImages = await loadImages(from: database)
            await database.close()
        }
        if let database = try? SessionDatabase(fileURL: SessionStore.directory(for: second.id).appendingPathComponent(SessionStore.databaseFileName)) {
            secondStats = await database.stats()
            secondPagesWithImages = await database.pages().filter { $0.imageCount > 0 }.count
            let secondDeletedImages = await database.deletedImages()
            secondDeleted = secondDeletedImages.count
            secondDeletedBytes = secondDeletedImages.reduce(0) { $0 + $1.byteSize }
            secondCrawlSeconds = await crawlDuration(in: database)
            secondImages = await loadImages(from: database)
            await database.close()
        }
        if let firstImages, let secondImages {
            let secondURLs = Set(secondImages.records.map { $0.url })
            let secondHashes = Set(secondImages.hashes.values)
            var matchedURLs = Set<String>()
            var matchedHashes = Set<String>()
            var shared: [ImageRecord] = []
            var onlyA: [ImageRecord] = []
            for record in firstImages.records {
                let sameURL = secondURLs.contains(record.url)
                let sameHash = firstImages.hashes[record.id].map { secondHashes.contains($0) } ?? false
                if sameURL || sameHash {
                    shared.append(record)
                    matchedURLs.insert(record.url)
                    if let hash = firstImages.hashes[record.id] {
                        matchedHashes.insert(hash)
                    }
                } else {
                    onlyA.append(record)
                }
            }
            let onlyB = secondImages.records.filter { record in
                if matchedURLs.contains(record.url) { return false }
                if let hash = secondImages.hashes[record.id], matchedHashes.contains(hash) { return false }
                return true
            }
            onlyFirst = onlyA
            onlySecond = onlyB
            bothImages = shared
            sharedSlideshowItems = shared.map { SlideshowItem(sessionID: first.id, imageID: $0.id) }
        } else {
            onlyFirst = []
            onlySecond = []
            bothImages = []
            sharedSlideshowItems = []
        }
        isLoading = false
    }

    private func crawlDuration(in database: SessionDatabase) async -> Double? {
        let createdSeconds = Double((await database.meta("created_at")) ?? "") ?? 0
        let finishedSeconds = Double((await database.meta("finished_at")) ?? "") ?? 0
        guard createdSeconds > 0, finishedSeconds > 0, finishedSeconds >= createdSeconds else { return nil }
        return finishedSeconds - createdSeconds
    }
}
