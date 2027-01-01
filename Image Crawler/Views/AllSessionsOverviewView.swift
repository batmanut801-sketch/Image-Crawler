//
//  AllSessionsOverviewView.swift
//  Image Crawler
//
//  Totals across every saved session.
//

import SwiftUI
import UIKit

struct AllSessionsOverview {
    struct BusiestDay {
        let date: Date
        let sessionCount: Int
        let imageCount: Int
    }

    struct BusiestMonth {
        let month: Date
        let sessionCount: Int
        let imageCount: Int
    }

    struct BusiestYear {
        let year: Int
        let sessionCount: Int
        let imageCount: Int
    }

    struct YearSessionsTarget: Identifiable, Hashable {
        let year: Int

        var id: Int { year }
    }

    struct DaySessionsTarget: Identifiable, Hashable {
        let date: Date

        var id: Date { date }
    }

    struct MostActiveWeekday {
        let weekday: Int
        let sessionCount: Int
        let imageCount: Int
    }

    struct ActiveStreak {
        let days: Int
        let startDate: Date
        let endDate: Date
    }

    let sessionCount: Int
    let totalImages: Int
    let totalBytes: Int
    let duplicatesSkipped: Int
    let totalFavourites: Int
    let totalPages: Int
    let totalCrawlSeconds: Double?
    let crossSessionDuplicateGroups: Int
    let crossSessionExtraCopies: Int
    let crossSessionDuplicatedBytes: Int
    let notedSessionCount: Int
    let totalTags: Int
    let blockedHostCount: Int
    let totalDeleted: Int
    let totalDeletedBytes: Int
    let totalDeletedSessions: Int
    let weekSessionCount: Int
    let weekImageCount: Int
    let weekNewestName: String?
    let busiestDay: BusiestDay?
    let busiestMonth: BusiestMonth?
    let busiestYear: BusiestYear?
    let mostActiveWeekday: MostActiveWeekday?
    let activeStreak: ActiveStreak?
    let rankedSessions: [SessionSummary]
    let favouriteCounts: [String: Int]
    let deletedCounts: [String: Int]
    let deletedBytesCounts: [String: Int]
    let hostCounts: [SessionStats.HostCount]
    let hostStorageBytes: [String: Int]
    let hostSessionCounts: [String: Int]
}

enum SessionRanking: String, CaseIterable, Identifiable {
    case images = "Most images"
    case storage = "Largest storage"
    case favourites = "Most favourites"
    case deleted = "Most deleted"
    case pages = "Most pages"
    case name = "Name A–Z"

    var id: String { rawValue }

    var cardTitle: String {
        switch self {
        case .images: return "Sessions by images"
        case .storage: return "Sessions by storage"
        case .favourites: return "Sessions by favourites"
        case .deleted: return "Sessions by deleted"
        case .pages: return "Sessions by pages"
        case .name: return "Sessions by name"
        }
    }

    func sorted(_ sessions: [SessionSummary], favourites: [String: Int] = [:], deleted: [String: Int] = [:]) -> [SessionSummary] {
        switch self {
        case .images:
            return sessions.sorted {
                $0.imageCount != $1.imageCount
                    ? $0.imageCount > $1.imageCount
                    : $0.createdAt > $1.createdAt
            }
        case .storage:
            return sessions.sorted {
                $0.storageBytes != $1.storageBytes
                    ? $0.storageBytes > $1.storageBytes
                    : $0.createdAt > $1.createdAt
            }
        case .favourites:
            return sessions.sorted { lhs, rhs in
                let left = favourites[lhs.id] ?? 0
                let right = favourites[rhs.id] ?? 0
                if left != right { return left > right }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.createdAt > rhs.createdAt
            }
        case .deleted:
            return sessions.sorted { lhs, rhs in
                let left = deleted[lhs.id] ?? 0
                let right = deleted[rhs.id] ?? 0
                if left != right { return left > right }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.createdAt > rhs.createdAt
            }
        case .pages:
            return sessions.sorted { lhs, rhs in
                if lhs.pageCount != rhs.pageCount { return lhs.pageCount > rhs.pageCount }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.createdAt > rhs.createdAt
            }
        case .name:
            return sessions.sorted {
                let order = $0.name.localizedCaseInsensitiveCompare($1.name)
                if order != .orderedSame { return order == .orderedAscending }
                return $0.createdAt > $1.createdAt
            }
        }
    }
}

struct AllSessionsOverviewView: View {
    private struct LargestImageEntry {
        let summary: SessionSummary
        let record: ImageRecord
    }

    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var overview: AllSessionsOverview?
    @State private var isLoading = true
    @State private var sort: SessionRanking = .images
    @State private var nameFilter = ""
    @State private var hostFilter = ""
    @State private var blockedOnlyHosts = false
    @State private var hostSort: HostsSort = .mostImages
    @State private var shareFile: SharePayload?
    @State private var compareHostBase: HostComparisonStats?
    @State private var pendingHostComparison: HostComparison?
    @State private var hostComparison: HostComparison?
    @State private var copiedNotice: String?
    @State private var confirmingClearDeleted = false
    @State private var isClearingDeleted = false
    @State private var largestImage: LargestImageEntry?
    @State private var viewerRequest: ViewerRequest?
    @State private var recentlyDeletedTarget: SessionSummary?
    @State private var overviewTarget: SessionSummary?
    @State private var restoreTarget: SessionSummary?
    @State private var clearTarget: SessionSummary?
    @State private var showingActivity = false
    @State private var showingMonths = false
    @State private var showingYears = false
    @State private var yearSessions: AllSessionsOverview.YearSessionsTarget?
    @State private var daySessions: AllSessionsOverview.DaySessionsTarget?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if let overview, overview.sessionCount > 0 {
                ScrollView {
                    VStack(spacing: 16) {
                        summaryCard(overview)
                        sessionsCard(overview)
                        hostsCard(overview)
                        weekCard(overview)
                        largestImageCard
                        slowestCrawlCard
                        busiestDayCard
                        busiestMonthCard
                        busiestYearCard
                        mostActiveWeekdayCard
                        activeStreakCard
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView {
                    Label("No sessions yet", systemImage: "chart.bar.xaxis")
                } description: {
                    Text("Start a crawl and its totals will show up here.")
                }
            }
        }
        .navigationTitle("All sessions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let overview, overview.sessionCount > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareOverview(overview)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share overview")
                }
                if overview.totalDeleted > 0 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear deleted") {
                            confirmingClearDeleted = true
                        }
                        .disabled(isClearingDeleted)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            exportCSV(overview)
                        } label: {
                            Label("Export CSV", systemImage: "tablecells")
                        }
                        Button {
                            copySummary(overview)
                        } label: {
                            Label("Copy summary", systemImage: "doc.on.doc")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More actions")
                }
            }
        }
        .confirmationDialog(
            "Clear deleted images?",
            isPresented: $confirmingClearDeleted,
            titleVisibility: .visible
        ) {
            Button("Clear deleted", role: .destructive) {
                clearAllDeleted()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(clearDeletedMessage)
        }
        .confirmationDialog(
            "Restore deleted images?",
            isPresented: restoreDialogBinding,
            titleVisibility: .visible,
            presenting: restoreTarget
        ) { summary in
            Button("Restore deleted") {
                restoreDeleted(for: summary)
            }
            Button("Cancel", role: .cancel) {}
        } message: { summary in
            let count = overview?.deletedCounts[summary.id] ?? 0
            Text(count == 1
                 ? "Restores 1 image back into “\(summary.name)”."
                 : "Restores \(count) images back into “\(summary.name)”.")
        }
        .confirmationDialog(
            "Clear deleted images?",
            isPresented: clearDialogBinding,
            titleVisibility: .visible,
            presenting: clearTarget
        ) { summary in
            Button("Clear deleted", role: .destructive) {
                clearDeleted(for: summary)
            }
            Button("Cancel", role: .cancel) {}
        } message: { summary in
            let count = overview?.deletedCounts[summary.id] ?? 0
            Text(count == 1
                 ? "Removes 1 deleted image from “\(summary.name)” for good."
                 : "Removes \(count) deleted images from “\(summary.name)” for good.")
        }
        .navigationDestination(item: $hostComparison) { pair in
            CompareHostsView(first: pair.first, second: pair.second)
        }
        .navigationDestination(item: $recentlyDeletedTarget) { summary in
            SessionRecentlyDeletedScreen(summary: summary) {
                Task { await load() }
            }
        }
        .navigationDestination(item: $overviewTarget) { summary in
            SessionDetailView(summary: summary, initialOverview: true)
        }
        .navigationDestination(isPresented: $showingActivity) {
            CrawlActivityView()
        }
        .navigationDestination(isPresented: $showingMonths) {
            MonthsView()
        }
        .navigationDestination(isPresented: $showingYears) {
            YearsView()
        }
        .navigationDestination(item: $yearSessions) { target in
            SessionsView(initialYear: target.year)
        }
        .navigationDestination(item: $daySessions) { target in
            SessionsView(initialDay: target.date)
        }
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $viewerRequest) { request in
            ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
        }
        .sheet(item: $compareHostBase, onDismiss: {
            if let pending = pendingHostComparison {
                pendingHostComparison = nil
                hostComparison = pending
            }
        }) { base in
            CompareHostPicker(base: base, hosts: hostComparisonStats(overview)) { other in
                pendingHostComparison = HostComparison(first: base, second: other)
                compareHostBase = nil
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
        .task { await load() }
    }

    private func shareOverview(_ overview: AllSessionsOverview) {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("all-sessions-overview.txt")
        do {
            try summaryText(for: overview).write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    private func exportCSV(_ overview: AllSessionsOverview) {
        let ranked = sort.sorted(overview.rankedSessions, favourites: overview.favouriteCounts, deleted: overview.deletedCounts)
        let sessionsToWrite = ranked.isEmpty ? overview.rankedSessions : ranked
        var rows: [[String]] = [[
            "Session", "Address", "Started", "Finished", "Images", "Pages",
            "Storage bytes", "Storage", "Recently deleted", "Recently deleted bytes", "Favourites"
        ]]
        let formatter = ISO8601DateFormatter()
        for summary in sessionsToWrite {
            let finished: String
            if let duration = summary.durationSeconds {
                finished = formatter.string(from: summary.createdAt.addingTimeInterval(duration))
            } else {
                finished = ""
            }
            let favourites = overview.favouriteCounts[summary.id] ?? summary.favouriteCount
            let deleted = overview.deletedCounts[summary.id] ?? summary.deletedCount
            let deletedBytes = overview.deletedBytesCounts[summary.id] ?? summary.deletedBytes
            rows.append([
                summary.name,
                summary.startURL,
                formatter.string(from: summary.createdAt),
                finished,
                "\(summary.imageCount)",
                "\(summary.pageCount)",
                "\(summary.storageBytes)",
                byteText(summary.storageBytes),
                "\(deleted)",
                "\(deletedBytes)",
                "\(favourites)"
            ])
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("session-statistics.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            copiedNotice = "Could not write the CSV."
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func copySummary(_ overview: AllSessionsOverview) {
        UIPasteboard.general.string = summaryText(for: overview)
        let message = "Summary copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func summaryText(for overview: AllSessionsOverview) -> String {
        var lines: [String] = [
            "Image Crawler — all sessions overview",
            "",
            "Sessions\t\(overview.sessionCount)",
            "Images\t\(overview.totalImages)",
            "Storage\t\(byteText(overview.totalBytes))",
            "Pages\t\(overview.totalPages)",
            "Duplicates skipped\t\(overview.duplicatesSkipped)"
        ]
        if overview.blockedHostCount > 0 {
            lines.append("Blocked hosts\t\(overview.blockedHostCount)")
        }
        if overview.totalDeleted > 0 {
            lines.append("Recently deleted\t\(overview.totalDeleted) · \(byteText(overview.totalDeletedBytes))")
        }
        lines.append("")
        lines.append("Sessions ranked by \(sort.rawValue.lowercased())")
        let ranked = sort.sorted(overview.rankedSessions, favourites: overview.favouriteCounts, deleted: overview.deletedCounts)
        if ranked.isEmpty {
            lines.append("No sessions saved yet.")
        } else {
            for (index, summary) in ranked.enumerated() {
                lines.append("\(index + 1). \(summary.name)\t\(summary.imageCount) images\t\(byteText(summary.storageBytes))")
            }
        }
        lines.append("")
        lines.append("Top image hosts")
        let sharedHosts = Array(overview.hostCounts.prefix(5))
        if sharedHosts.isEmpty {
            lines.append("No images downloaded yet.")
        } else {
            for entry in sharedHosts {
                lines.append("\(entry.host)\t\(entry.imageCount) images")
            }
        }
        return lines.joined(separator: "\n").appending("\n")
    }

    private func summaryCard(_ overview: AllSessionsOverview) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                statColumn(title: "Sessions", value: "\(overview.sessionCount)")
                columnDivider
                statColumn(title: "Images", value: "\(overview.totalImages)")
                columnDivider
                statColumn(title: "Storage", value: byteText(overview.totalBytes))
            }
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "star")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Favourites")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("\(overview.totalFavourites)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            HStack(spacing: 8) {
                Image(systemName: "doc.text")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Pages")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("\(overview.totalPages)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            if let totalCrawlSeconds = overview.totalCrawlSeconds {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Total crawl time")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(SessionSummary.formatDuration(totalCrawlSeconds))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "square.on.square")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Duplicates skipped")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("\(overview.duplicatesSkipped)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            NavigationLink {
                DuplicateImagesView()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Duplicate groups across sessions")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(extraCopiesText(overview.crossSessionExtraCopies))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text("\(overview.crossSessionDuplicateGroups)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 8) {
                Image(systemName: "externaldrive")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Duplicated storage across sessions")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(byteText(overview.crossSessionDuplicatedBytes))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            HStack(spacing: 8) {
                Image(systemName: "note.text")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Sessions with a note")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("\(overview.notedSessionCount)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            HStack(spacing: 8) {
                Image(systemName: "tag")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Distinct tags")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("\(overview.totalTags)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            if overview.blockedHostCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "shield")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Blocked hosts")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text("\(overview.blockedHostCount)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
            if overview.totalDeleted > 0 {
                NavigationLink {
                    GlobalRecentlyDeletedView()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "trash")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Recently deleted")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(deletedSessionsText(overview.totalDeletedSessions))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text("\(overview.totalDeleted) · \(byteText(overview.totalDeletedBytes))")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private func extraCopiesText(_ extraCopies: Int) -> String {
        if extraCopies == 0 { return "No extra copies" }
        return extraCopies == 1 ? "1 extra copy" : "\(extraCopies) extra copies"
    }

    private func deletedSessionsText(_ sessions: Int) -> String {
        return sessions == 1 ? "In 1 session" : "In \(sessions) sessions"
    }

    private var clearDeletedMessage: String {
        guard let overview else { return "" }
        let images = overview.totalDeleted == 1 ? "1 deleted image" : "\(overview.totalDeleted) deleted images"
        let sessions = overview.totalDeletedSessions == 1 ? "1 session" : "\(overview.totalDeletedSessions) sessions"
        return "Removes \(images) across \(sessions) for good."
    }

    private func clearAllDeleted() {
        guard !isClearingDeleted else { return }
        isClearingDeleted = true
        Task { @MainActor in
            let summaries = await SessionStore.list()
            for summary in summaries {
                let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                if await database.deletedCount() > 0 {
                    await database.clearDeletedImages()
                }
                await database.close()
            }
            await load()
            isClearingDeleted = false
            let message = "Deleted images cleared"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private var restoreDialogBinding: Binding<Bool> {
        Binding(
            get: { restoreTarget != nil },
            set: { isOn in
                if !isOn { restoreTarget = nil }
            }
        )
    }

    private func restoreDeleted(for summary: SessionSummary) {
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            if let database = try? SessionDatabase(fileURL: databaseURL) {
                let records = await database.deletedImages()
                for record in records {
                    await database.restoreDeletedImage(id: record.id)
                }
                await database.close()
            }
            await load()
            let message = "Deleted images restored"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private var clearDialogBinding: Binding<Bool> {
        Binding(
            get: { clearTarget != nil },
            set: { isOn in
                if !isOn { clearTarget = nil }
            }
        )
    }

    private func clearDeleted(for summary: SessionSummary) {
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            if let database = try? SessionDatabase(fileURL: databaseURL) {
                await database.clearDeletedImages()
                await database.close()
            }
            await load()
            let message = "Deleted images cleared"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func sessionsCard(_ overview: AllSessionsOverview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(sort.cardTitle)
                    .font(.headline)
                Spacer(minLength: 8)
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(SessionRanking.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                        .labelStyle(.iconOnly)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Sort sessions")
            }
            filterField
            if overview.rankedSessions.isEmpty {
                Text("No sessions saved yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let matching = sort.sorted(overview.rankedSessions, favourites: overview.favouriteCounts, deleted: overview.deletedCounts).filter { matchesFilter($0) }
                if matching.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No session name matches “\(trimmedFilter)”.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Clear") {
                            nameFilter = ""
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else {
                    let maxValue = matching.map { barValue(for: $0, starred: overview.favouriteCounts[$0.id] ?? 0, deleted: overview.deletedCounts[$0.id] ?? 0) }.max() ?? 1
                    ForEach(matching) { summary in
                        NavigationLink(value: summary) {
                            HStack(spacing: 8) {
                                HostBarRow(
                                    host: summary.name,
                                    count: barValue(for: summary, starred: overview.favouriteCounts[summary.id] ?? 0, deleted: overview.deletedCounts[summary.id] ?? 0),
                                    maxCount: max(maxValue, 1),
                                    valueText: valueText(
                                        for: summary,
                                        starred: overview.favouriteCounts[summary.id] ?? 0,
                                        deleted: overview.deletedCounts[summary.id] ?? 0,
                                        deletedBytes: overview.deletedBytesCounts[summary.id] ?? 0
                                    )
                                )
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                overviewTarget = summary
                            } label: {
                                Label("Overview", systemImage: "chart.bar")
                            }
                            Button {
                                recentlyDeletedTarget = summary
                            } label: {
                                Label("Recently deleted", systemImage: "trash")
                            }
                            if (overview.deletedCounts[summary.id] ?? 0) > 0 {
                                Button {
                                    restoreTarget = summary
                                } label: {
                                    Label("Restore deleted", systemImage: "arrow.uturn.backward")
                                }
                                Button(role: .destructive) {
                                    clearTarget = summary
                                } label: {
                                    Label("Clear deleted", systemImage: "trash.slash")
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var trimmedFilter: String {
        nameFilter.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchesFilter(_ summary: SessionSummary) -> Bool {
        let needle = trimmedFilter
        guard !needle.isEmpty else { return true }
        return summary.name.localizedCaseInsensitiveContains(needle)
    }

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Filter sessions by name", text: $nameFilter)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !nameFilter.isEmpty {
                Button {
                    nameFilter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear filter")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func barValue(for summary: SessionSummary, starred: Int, deleted: Int) -> Int {
        switch sort {
        case .storage:
            return summary.storageBytes
        case .favourites:
            return starred
        case .deleted:
            return deleted
        case .pages:
            return summary.pageCount
        case .images, .name:
            return summary.imageCount
        }
    }

    private func valueText(for summary: SessionSummary, starred: Int, deleted: Int, deletedBytes: Int) -> String {
        let base: String
        switch sort {
        case .storage:
            base = byteText(summary.storageBytes)
        case .pages:
            base = "\(summary.pageCount)"
        case .images, .favourites, .deleted, .name:
            base = "\(summary.imageCount)"
        }
        var text = "\(base) · ★ \(starred)"
        if summary.pageCount > 0 {
            text += " · \(summary.pageCount) \(summary.pageCount == 1 ? "page" : "pages")"
        }
        if deleted > 0 {
            text += " · \(deleted) deleted · \(byteText(deletedBytes))"
        }
        if let durationText = summary.durationText {
            text += " · \(durationText)"
        }
        return text
    }

    private func weekCard(_ overview: AllSessionsOverview) -> some View {
        Button {
            showingActivity = true
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("Last 7 days")
                        .font(.headline)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                if overview.weekSessionCount == 0 {
                    Text("No crawls started in the last seven days.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(overview.weekSessionCount == 1 ? "Session started" : "Sessions started")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text("\(overview.weekSessionCount)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "photo")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(overview.weekImageCount == 1 ? "Image added" : "Images added")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text("\(overview.weekImageCount)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                    if let newest = overview.weekNewestName {
                        Text("Newest: \(newest)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows activity by day for the last two weeks.")
    }

    private var largestImageCard: some View {
        card(title: "Largest image") {
            if let largest = largestImage {
                Button {
                    openLargest(largest)
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(.tertiarySystemFill))
                            if let image = UIImage(data: largest.record.thumbData) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(largest.summary.name)
                                .font(.footnote.weight(.medium))
                                .lineLimit(1)
                            Text("\(largest.record.width) × \(largest.record.height) · \(byteText(largest.record.byteSize))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("No images downloaded yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var slowestCrawl: (summary: SessionSummary, seconds: Double)? {
        guard let overview else { return nil }
        return overview.rankedSessions
            .compactMap { summary in summary.durationSeconds.map { (summary: summary, seconds: $0) } }
            .max { $0.seconds < $1.seconds }
    }

    private var slowestCrawlCard: some View {
        card(title: "Slowest crawl") {
            if let slowest = slowestCrawl {
                NavigationLink(value: slowest.summary) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(slowest.summary.name)
                                .font(.footnote.weight(.medium))
                                .lineLimit(1)
                            Text(slowestCrawlCaption(for: slowest.summary, seconds: slowest.seconds))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("No crawl times recorded yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func slowestCrawlCaption(for summary: SessionSummary, seconds: Double) -> String {
        let duration = SessionSummary.formatDuration(seconds)
        let images = "\(summary.imageCount) \(summary.imageCount == 1 ? "image" : "images")"
        let pages = "\(summary.pageCount) \(summary.pageCount == 1 ? "page" : "pages")"
        return "\(duration) · \(images) · \(pages)"
    }

    private var busiestDayCard: some View {
        card(title: "Busiest day") {
            if let busiest = overview?.busiestDay {
                Button {
                    showingActivity = true
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(busiest.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.footnote.weight(.medium))
                            Text(busiestDayCaption(busiest))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        daySessions = AllSessionsOverview.DaySessionsTarget(date: busiest.date)
                    } label: {
                        Label("View sessions", systemImage: "calendar")
                    }
                }
            } else {
                Text("No sessions started in the last fourteen days.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func busiestDayCaption(_ day: AllSessionsOverview.BusiestDay) -> String {
        let sessions = "\(day.sessionCount) \(day.sessionCount == 1 ? "session" : "sessions") started"
        let images = "\(day.imageCount) \(day.imageCount == 1 ? "image" : "images") added"
        return "\(sessions) · \(images)"
    }

    private var busiestMonthCard: some View {
        card(title: "Busiest month") {
            if let busiest = overview?.busiestMonth {
                Button {
                    showingMonths = true
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(busiest.month.formatted(.dateTime.month(.wide).year()))
                                .font(.footnote.weight(.medium))
                            Text(busiestMonthCaption(busiest))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("No sessions started in the last twelve months.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func busiestMonthCaption(_ month: AllSessionsOverview.BusiestMonth) -> String {
        let sessions = "\(month.sessionCount) \(month.sessionCount == 1 ? "session" : "sessions") started"
        let images = "\(month.imageCount) \(month.imageCount == 1 ? "image" : "images") added"
        return "\(sessions) · \(images)"
    }

    private var busiestYearCard: some View {
        card(title: "Busiest year") {
            if let busiest = overview?.busiestYear {
                Button {
                    showingYears = true
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(busiest.year))
                                .font(.footnote.weight(.medium))
                            Text(busiestYearCaption(busiest))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        yearSessions = AllSessionsOverview.YearSessionsTarget(year: busiest.year)
                    } label: {
                        Label("View sessions", systemImage: "calendar")
                    }
                }
            } else {
                Text("No sessions started in the last five years.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func busiestYearCaption(_ year: AllSessionsOverview.BusiestYear) -> String {
        let sessions = "\(year.sessionCount) \(year.sessionCount == 1 ? "session" : "sessions") started"
        let images = "\(year.imageCount) \(year.imageCount == 1 ? "image" : "images") added"
        return "\(sessions) · \(images)"
    }

    private var mostActiveWeekdayCard: some View {
        card(title: "Most active weekday") {
            if let active = overview?.mostActiveWeekday {
                VStack(alignment: .leading, spacing: 2) {
                    Text(weekdayName(active.weekday))
                        .font(.footnote.weight(.medium))
                    Text(mostActiveWeekdayCaption(active))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            } else {
                Text("No sessions saved yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func weekdayName(_ weekday: Int) -> String {
        let symbols = Calendar.current.weekdaySymbols
        let index = weekday - 1
        guard symbols.indices.contains(index) else { return "" }
        return symbols[index]
    }

    private func mostActiveWeekdayCaption(_ active: AllSessionsOverview.MostActiveWeekday) -> String {
        let sessions = "\(active.sessionCount) \(active.sessionCount == 1 ? "session" : "sessions") started"
        let images = "\(active.imageCount) \(active.imageCount == 1 ? "image" : "images") added"
        return "\(sessions) · \(images)"
    }

    private var activeStreakCard: some View {
        card(title: "Active streak") {
            if let streak = overview?.activeStreak {
                VStack(alignment: .leading, spacing: 2) {
                    Text(streak.days == 1 ? "1 day" : "\(streak.days) days")
                        .font(.footnote.weight(.medium))
                    Text(activeStreakCaption(streak))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            } else {
                Text("No sessions saved yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func activeStreakCaption(_ streak: AllSessionsOverview.ActiveStreak) -> String {
        let start = streak.startDate.formatted(date: .abbreviated, time: .omitted)
        let end = streak.endDate.formatted(date: .abbreviated, time: .omitted)
        if start == end {
            return start
        }
        return "\(start) – \(end)"
    }

    private func openLargest(_ entry: LargestImageEntry) {
        let databaseURL = SessionStore.directory(for: entry.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        viewerRequest = ViewerRequest(records: [entry.record], initialID: entry.record.id, database: database)
    }

    private func hostsCard(_ overview: AllSessionsOverview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Top image hosts")
                    .font(.headline)
                Spacer(minLength: 8)
                if !overview.hostCounts.isEmpty {
                    Menu {
                        Picker("Sort", selection: $hostSort) {
                            ForEach(HostsSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Label("Sort", systemImage: "arrow.up.arrow.down")
                            .labelStyle(.iconOnly)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(6)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Sort hosts")
                }
            }
            if overview.hostCounts.isEmpty {
                Text("No images downloaded yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                hostFilterField
                blockedHostsToggle
                let matching = topHosts(overview).filter { matchesHostFilter($0) && (!blockedOnlyHosts || isBlocked($0.host)) }
                if matching.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(hostNoMatchText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Clear") {
                            hostFilter = ""
                            blockedOnlyHosts = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else {
                    let maxValue = matching.map { hostBarValue($0, overview: overview) }.max() ?? 1
                    ForEach(matching) { entry in
                        let blocked = isBlocked(entry.host)
                        NavigationLink {
                            HostImagesView(host: entry.host)
                        } label: {
                            HStack(spacing: 8) {
                                HostBarRow(
                                    host: entry.host,
                                    count: hostBarValue(entry, overview: overview),
                                    maxCount: max(maxValue, 1),
                                    valueText: "\(entry.imageCount) \(entry.imageCount == 1 ? "image" : "images") · \(byteText(overview.hostStorageBytes[entry.host] ?? 0))",
                                    isBlocked: blocked
                                )
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(entry.host)\(blocked ? ", Blocked" : "")")
                        .contextMenu {
                            Button {
                                copyHost(entry.host)
                            } label: {
                                Label("Copy host", systemImage: "doc.on.doc")
                            }
                            if overview.hostCounts.count > 1 {
                                Button {
                                    compareHostBase = hostStats(entry, overview: overview)
                                } label: {
                                    Label("Compare with…", systemImage: "rectangle.split.2x1")
                                }
                            }
                            if isBlocked(entry.host) {
                                Button {
                                    unblockHost(entry.host)
                                } label: {
                                    Label("Unblock host", systemImage: "hand.raised.slash.fill")
                                }
                            } else {
                                Button {
                                    blockHost(entry.host)
                                } label: {
                                    Label("Block host", systemImage: "hand.raised.fill")
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private func isBlocked(_ host: String) -> Bool {
        let name = host.lowercased()
        for entry in settingsStore.settings.skipHosts {
            let blocked = entry.hasPrefix("www.") ? String(entry.dropFirst(4)) : entry
            if !blocked.isEmpty && (name == blocked || name.hasSuffix("." + blocked)) {
                return true
            }
        }
        return false
    }

    private func copyHost(_ host: String) {
        guard !host.isEmpty else { return }
        UIPasteboard.general.string = host
        let message = "Host copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func unblockHost(_ host: String) {
        let name = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return }
        let remaining = CrawlSettings.terms(from: settingsStore.settings.skipHostsText).filter { entry in
            let blocked = entry.hasPrefix("www.") ? String(entry.dropFirst(4)) : entry
            return !(blocked.isEmpty || name == blocked || name.hasSuffix("." + blocked))
        }
        settingsStore.settings.skipHostsText = remaining.joined(separator: ", ")
        let message = "\(name) unblocked"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func blockHost(_ host: String) {
        let name = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return }
        var hosts = CrawlSettings.terms(from: settingsStore.settings.skipHostsText)
        if !hosts.contains(name) {
            hosts.append(name)
            settingsStore.settings.skipHostsText = hosts.joined(separator: ", ")
        }
        let message = "\(name) blocked"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func hostStats(_ entry: SessionStats.HostCount, overview: AllSessionsOverview) -> HostComparisonStats {
        HostComparisonStats(
            host: entry.host,
            images: entry.imageCount,
            bytes: overview.hostStorageBytes[entry.host] ?? 0,
            sessions: overview.hostSessionCounts[entry.host] ?? 0
        )
    }

    private func hostComparisonStats(_ overview: AllSessionsOverview?) -> [HostComparisonStats] {
        guard let overview else { return [] }
        return overview.hostCounts.map { hostStats($0, overview: overview) }
    }

    private func topHosts(_ overview: AllSessionsOverview) -> [SessionStats.HostCount] {
        let sorted = overview.hostCounts.sorted { lhs, rhs in
            switch hostSort {
            case .mostImages:
                return lhs.imageCount != rhs.imageCount ? lhs.imageCount > rhs.imageCount : lhs.host < rhs.host
            case .largestStorage:
                let left = overview.hostStorageBytes[lhs.host] ?? 0
                let right = overview.hostStorageBytes[rhs.host] ?? 0
                if left != right { return left > right }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.host < rhs.host
            }
        }
        return Array(sorted.prefix(5))
    }

    private func hostBarValue(_ entry: SessionStats.HostCount, overview: AllSessionsOverview) -> Int {
        switch hostSort {
        case .mostImages:
            return entry.imageCount
        case .largestStorage:
            return overview.hostStorageBytes[entry.host] ?? 0
        }
    }

    private var trimmedHostFilter: String {
        hostFilter.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchesHostFilter(_ entry: SessionStats.HostCount) -> Bool {
        let needle = trimmedHostFilter
        guard !needle.isEmpty else { return true }
        return entry.host.localizedCaseInsensitiveContains(needle)
    }

    private var blockedHostsToggle: some View {
        Toggle(isOn: $blockedOnlyHosts) {
            Label("Blocked only", systemImage: "shield")
                .font(.subheadline)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private var hostNoMatchText: String {
        if !trimmedHostFilter.isEmpty {
            return "No host matches “\(trimmedHostFilter)”."
        }
        return "No blocked host in the top hosts."
    }

    private var hostFilterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Filter hosts by name", text: $hostFilter)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !hostFilter.isEmpty {
                Button {
                    hostFilter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear host filter")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var columnDivider: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(width: 1, height: 36)
    }

    private func statColumn(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func card<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func load() async {
        let summaries = await SessionStore.list()
        var totalImages = 0
        var totalBytes = 0
        var duplicates = 0
        var hosts: [String: Int] = [:]
        var hostBytes: [String: Int] = [:]
        var hostSessions: [String: Int] = [:]
        var favourites: [String: Int] = [:]
        var deletedCounts: [String: Int] = [:]
        var deletedBytesCounts: [String: Int] = [:]
        let totalPages = summaries.reduce(0) { $0 + $1.pageCount }
        let crawlDurations = summaries.compactMap { $0.durationSeconds }
        let totalCrawlSeconds: Double? = crawlDurations.isEmpty ? nil : crawlDurations.reduce(0, +)
        var totalFavourites = 0
        var hashSessions: [String: Set<String>] = [:]
        var hashCopies: [String: Int] = [:]
        var hashTotalBytes: [String: Int] = [:]
        var hashLargestBytes: [String: Int] = [:]
        var notedSessions = 0
        var tags = Set<String>()
        var totalDeleted = 0
        var totalDeletedBytes = 0
        var deletedSessions = 0

        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let stats = await database.stats()
            let sessionHosts = await database.hostCounts()
            let sessionHostBytes = await database.hostStorageBytes()
            let sessionFavourites = await database.favouriteCount()
            let hashed = await database.hashedImages()
            let sessionTags = await database.allTags()
            let note = (await database.meta("note"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let sessionDeleted = await database.deletedCount()
            let sessionDeletedBytes = await database.deletedStorageBytes()
            let sessionLargest = await database.largestImage()
            await database.close()
            if let sessionLargest, sessionLargest.byteSize > (largestImage?.record.byteSize ?? -1) {
                largestImage = LargestImageEntry(summary: summary, record: sessionLargest)
            }
            tags.formUnion(sessionTags)
            deletedCounts[summary.id] = sessionDeleted
            deletedBytesCounts[summary.id] = sessionDeletedBytes
            totalDeleted += sessionDeleted
            totalDeletedBytes += sessionDeletedBytes
            if sessionDeleted > 0 {
                deletedSessions += 1
            }
            totalImages += stats.imageCount
            totalBytes += stats.totalBytes
            duplicates += stats.duplicatesSkipped
            favourites[summary.id] = sessionFavourites
            totalFavourites += sessionFavourites
            if !note.isEmpty {
                notedSessions += 1
            }
            for item in hashed {
                hashSessions[item.hash, default: []].insert(summary.id)
                hashCopies[item.hash, default: 0] += 1
                hashTotalBytes[item.hash, default: 0] += item.record.byteSize
                hashLargestBytes[item.hash] = max(hashLargestBytes[item.hash] ?? 0, item.record.byteSize)
            }
            for (host, count) in sessionHosts {
                hosts[host, default: 0] += count
                if count > 0 {
                    hostSessions[host, default: 0] += 1
                }
            }
            for (host, bytes) in sessionHostBytes {
                hostBytes[host, default: 0] += bytes
            }
        }

        let repeatedHashes = hashSessions.filter { $0.value.count > 1 }
        let extraCopies = repeatedHashes.keys.reduce(0) { partial, hash in
            partial + max(0, (hashCopies[hash] ?? 1) - 1)
        }
        let duplicatedBytes = repeatedHashes.keys.reduce(0) { partial, hash in
            let total = hashTotalBytes[hash] ?? 0
            let kept = hashLargestBytes[hash] ?? 0
            return partial + max(0, total - kept)
        }

        let weekCutoff = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        let weekSessions = summaries.filter { $0.createdAt >= weekCutoff }
        let weekImages = weekSessions.reduce(0) { $0 + $1.imageCount }
        let weekNewest = weekSessions.max { $0.createdAt < $1.createdAt }?.name

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var dayCounts: [Date: (sessions: Int, images: Int)] = [:]
        for summary in summaries {
            let day = calendar.startOfDay(for: summary.createdAt)
            guard let dayDelta = calendar.dateComponents([.day], from: day, to: today).day,
                  dayDelta >= 0, dayDelta < 14 else { continue }
            var entry = dayCounts[day] ?? (0, 0)
            entry.sessions += 1
            entry.images += summary.imageCount
            dayCounts[day] = entry
        }
        let busiestDay = dayCounts
            .map { AllSessionsOverview.BusiestDay(date: $0.key, sessionCount: $0.value.sessions, imageCount: $0.value.images) }
            .max { lhs, rhs in
                if lhs.sessionCount != rhs.sessionCount { return lhs.sessionCount < rhs.sessionCount }
                return lhs.date < rhs.date
            }

        let currentMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
        var monthCounts: [Date: (sessions: Int, images: Int)] = [:]
        for summary in summaries {
            guard let month = calendar.date(from: calendar.dateComponents([.year, .month], from: summary.createdAt)) else { continue }
            guard let monthDelta = calendar.dateComponents([.month], from: month, to: currentMonth).month,
                  monthDelta >= 0, monthDelta < 12 else { continue }
            var entry = monthCounts[month] ?? (0, 0)
            entry.sessions += 1
            entry.images += summary.imageCount
            monthCounts[month] = entry
        }
        let busiestMonth = monthCounts
            .map { AllSessionsOverview.BusiestMonth(month: $0.key, sessionCount: $0.value.sessions, imageCount: $0.value.images) }
            .max { lhs, rhs in
                if lhs.sessionCount != rhs.sessionCount { return lhs.sessionCount < rhs.sessionCount }
                return lhs.month < rhs.month
            }

        let currentYear = calendar.component(.year, from: Date())
        var yearCounts: [Int: (sessions: Int, images: Int)] = [:]
        for summary in summaries {
            let year = calendar.component(.year, from: summary.createdAt)
            guard year <= currentYear, year > currentYear - 5 else { continue }
            var entry = yearCounts[year] ?? (0, 0)
            entry.sessions += 1
            entry.images += summary.imageCount
            yearCounts[year] = entry
        }
        let busiestYear = yearCounts
            .map { AllSessionsOverview.BusiestYear(year: $0.key, sessionCount: $0.value.sessions, imageCount: $0.value.images) }
            .max { lhs, rhs in
                if lhs.sessionCount != rhs.sessionCount { return lhs.sessionCount < rhs.sessionCount }
                return lhs.year < rhs.year
            }

        var weekdayCounts: [Int: (sessions: Int, images: Int)] = [:]
        for summary in summaries {
            let weekday = calendar.component(.weekday, from: summary.createdAt)
            var entry = weekdayCounts[weekday] ?? (0, 0)
            entry.sessions += 1
            entry.images += summary.imageCount
            weekdayCounts[weekday] = entry
        }
        let mostActiveWeekday = weekdayCounts
            .map { AllSessionsOverview.MostActiveWeekday(weekday: $0.key, sessionCount: $0.value.sessions, imageCount: $0.value.images) }
            .max { lhs, rhs in
                if lhs.sessionCount != rhs.sessionCount { return lhs.sessionCount < rhs.sessionCount }
                return lhs.weekday > rhs.weekday
            }

        let activeDays = Set(summaries.map { calendar.startOfDay(for: $0.createdAt) }).filter { $0 <= today }.sorted()
        var activeStreak: AllSessionsOverview.ActiveStreak?
        var runStart: Date?
        var runEnd: Date?
        var runLength = 0
        for day in activeDays {
            if let end = runEnd, let next = calendar.date(byAdding: .day, value: 1, to: end), calendar.isDate(day, inSameDayAs: next) {
                runEnd = day
                runLength += 1
            } else {
                runStart = day
                runEnd = day
                runLength = 1
            }
            if runLength >= (activeStreak?.days ?? 0), let start = runStart, let end = runEnd {
                activeStreak = AllSessionsOverview.ActiveStreak(days: runLength, startDate: start, endDate: end)
            }
        }

        let ranked = summaries.sorted { $0.imageCount != $1.imageCount ? $0.imageCount > $1.imageCount : $0.createdAt > $1.createdAt }
        let blockedHostCount = Set(CrawlSettings.terms(from: settingsStore.settings.skipHostsText)).count
        let sortedHosts = hosts
            .map { SessionStats.HostCount(host: $0.key, imageCount: $0.value) }
            .sorted { $0.imageCount != $1.imageCount ? $0.imageCount > $1.imageCount : $0.host < $1.host }

        overview = AllSessionsOverview(
            sessionCount: summaries.count,
            totalImages: totalImages,
            totalBytes: totalBytes,
            duplicatesSkipped: duplicates,
            totalFavourites: totalFavourites,
            totalPages: totalPages,
            totalCrawlSeconds: totalCrawlSeconds,
            crossSessionDuplicateGroups: repeatedHashes.count,
            crossSessionExtraCopies: extraCopies,
            crossSessionDuplicatedBytes: duplicatedBytes,
            notedSessionCount: notedSessions,
            totalTags: tags.count,
            blockedHostCount: blockedHostCount,
            totalDeleted: totalDeleted,
            totalDeletedBytes: totalDeletedBytes,
            totalDeletedSessions: deletedSessions,
            weekSessionCount: weekSessions.count,
            weekImageCount: weekImages,
            weekNewestName: weekNewest,
            busiestDay: busiestDay,
            busiestMonth: busiestMonth,
            busiestYear: busiestYear,
            mostActiveWeekday: mostActiveWeekday,
            activeStreak: activeStreak,
            rankedSessions: ranked,
            favouriteCounts: favourites,
            deletedCounts: deletedCounts,
            deletedBytesCounts: deletedBytesCounts,
            hostCounts: sortedHosts,
            hostStorageBytes: hostBytes,
            hostSessionCounts: hostSessions
        )
        isLoading = false
    }
}

private struct SessionRecentlyDeletedScreen: View {
    let summary: SessionSummary
    let onRestored: () -> Void

    @State private var database: SessionDatabase?

    var body: some View {
        Group {
            if let database {
                RecentlyDeletedView(database: database, onRestored: onRestored)
            } else {
                ProgressView()
            }
        }
        .task {
            guard database == nil else { return }
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            database = try? SessionDatabase(fileURL: databaseURL)
        }
    }
}
