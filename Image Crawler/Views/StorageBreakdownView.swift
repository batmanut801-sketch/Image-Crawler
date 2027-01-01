//
//  StorageBreakdownView.swift
//  Image Crawler
//
//  Shows how much space the app uses: the total across all sessions, then
//  each session sorted by size with its share and captions.
//

import SwiftUI
import UIKit

enum StorageSort: String, CaseIterable, Identifiable {
    case largestStorage = "Largest storage"
    case mostImages = "Most images"
    case mostRecentlyDeleted = "Most recently deleted"
    case nameAZ = "Name A to Z"

    var id: String { rawValue }
}

struct StorageBreakdownView: View {
    @Environment(\.appAccentColor) private var accent

    @State private var sessions: [SessionSummary] = []
    @State private var isLoading = true
    @State private var trimSources: [TrimSource] = []
    @State private var showingTrimSheet = false
    @State private var isPreparingTrim = false
    @State private var isTrimming = false
    @State private var showingLargest = false
    @State private var showingDuplicates = false
    @State private var notice: String?
    @State private var shareFile: SharePayload?
    @State private var searchText = ""
    @State private var sort: StorageSort = .largestStorage
    @State private var emptyTarget: Row?
    @State private var confirmingEmptyAll = false
    @State private var isEmptying = false

    private struct Row: Identifiable {
        let summary: SessionSummary
        let totalBytes: Int

        var id: String { summary.id }
    }

    private var rows: [Row] {
        let built = sessions.map { Row(summary: $0, totalBytes: max(0, $0.storageBytes) + max(0, $0.deletedBytes)) }
        switch sort {
        case .largestStorage:
            return built.sorted { lhs, rhs in
                if lhs.totalBytes != rhs.totalBytes { return lhs.totalBytes > rhs.totalBytes }
                return lhs.summary.createdAt > rhs.summary.createdAt
            }
        case .mostImages:
            return built.sorted { lhs, rhs in
                if lhs.summary.imageCount != rhs.summary.imageCount { return lhs.summary.imageCount > rhs.summary.imageCount }
                if lhs.totalBytes != rhs.totalBytes { return lhs.totalBytes > rhs.totalBytes }
                return lhs.summary.createdAt > rhs.summary.createdAt
            }
        case .mostRecentlyDeleted:
            return built.sorted { lhs, rhs in
                if lhs.summary.deletedCount != rhs.summary.deletedCount { return lhs.summary.deletedCount > rhs.summary.deletedCount }
                if lhs.summary.deletedBytes != rhs.summary.deletedBytes { return lhs.summary.deletedBytes > rhs.summary.deletedBytes }
                if lhs.totalBytes != rhs.totalBytes { return lhs.totalBytes > rhs.totalBytes }
                return lhs.summary.createdAt > rhs.summary.createdAt
            }
        case .nameAZ:
            return built.sorted { lhs, rhs in
                let order = lhs.summary.name.localizedCaseInsensitiveCompare(rhs.summary.name)
                if order != .orderedSame { return order == .orderedAscending }
                if lhs.totalBytes != rhs.totalBytes { return lhs.totalBytes > rhs.totalBytes }
                return lhs.summary.createdAt > rhs.summary.createdAt
            }
        }
    }

    private var totalBytes: Int {
        rows.reduce(0) { $0 + $1.totalBytes }
    }

    private var totalImages: Int {
        sessions.reduce(0) { $0 + $1.imageCount }
    }

    private var totalDeleted: Int {
        sessions.reduce(0) { $0 + $1.deletedCount }
    }

    private var totalDeletedBytes: Int {
        sessions.reduce(0) { $0 + max(0, $1.deletedBytes) }
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredRows: [Row] {
        guard !query.isEmpty else { return rows }
        return rows.filter { $0.summary.name.lowercased().contains(query) }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if rows.isEmpty {
                ContentUnavailableView {
                    Label("No sessions yet", systemImage: "internaldrive")
                } description: {
                    Text("Sessions you crawl are stored here, and their size shows up on this screen once there are some.")
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        headerCard
                        if filteredRows.isEmpty {
                            VStack(spacing: 10) {
                                Text("No session matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                Button("Clear search") {
                                    searchText = ""
                                }
                                .buttonStyle(.bordered)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                        } else {
                            ForEach(filteredRows) { row in
                                sessionCard(row)
                            }
                        }
                    }
                    .padding(16)
                }
            }
            if isPreparingTrim || isTrimming {
                workingOverlay
            }
        }
        .overlay(alignment: .bottom) {
            if let notice {
                Text(notice)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search sessions")
        .toolbar {
            if !rows.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(StorageSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort sessions")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingLargest = true
                        } label: {
                            Label("Largest images", systemImage: "photo")
                        }
                        Button {
                            showingDuplicates = true
                        } label: {
                            Label("Duplicates", systemImage: "square.on.square")
                        }
                        Button {
                            prepareTrim()
                        } label: {
                            Label("Trim small images", systemImage: "scissors")
                        }
                        Button(role: .destructive) {
                            confirmingEmptyAll = true
                        } label: {
                            Label("Empty all recently deleted", systemImage: "trash")
                        }
                        .disabled(totalDeleted == 0 || isEmptying || isPreparingTrim || isTrimming)
                        Button {
                            copySummary()
                        } label: {
                            Label("Copy summary", systemImage: "doc.on.doc")
                        }
                        .disabled(filteredRows.isEmpty)
                        Button {
                            exportCSV()
                        } label: {
                            Label("Export CSV", systemImage: "tablecells")
                        }
                        .disabled(filteredRows.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Storage actions")
                    .disabled(isPreparingTrim || isTrimming)
                }
            }
        }
        .sheet(isPresented: $showingTrimSheet) {
            TrimSmallImagesSheet(sources: trimSources) { results in
                trimSessions(results)
            }
        }
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
        .confirmationDialog(
            "Empty recently deleted?",
            isPresented: Binding(
                get: { emptyTarget != nil },
                set: { isOn in
                    if !isOn { emptyTarget = nil }
                }
            ),
            titleVisibility: .visible,
            presenting: emptyTarget
        ) { row in
            Button("Empty", role: .destructive) {
                emptyDeleted(for: row)
            }
            Button("Cancel", role: .cancel) {}
        } message: { row in
            let count = row.summary.deletedCount
            let imagesText = count == 1 ? "1 image" : "\(count) images"
            Text("Permanently removes \(imagesText) (\(byteText(row.summary.deletedBytes))). They can no longer be restored.")
        }
        .confirmationDialog(
            "Empty all recently deleted?",
            isPresented: $confirmingEmptyAll,
            titleVisibility: .visible
        ) {
            Button("Empty", role: .destructive) {
                emptyAllDeleted()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(emptyAllMessage)
        }
        .navigationDestination(isPresented: $showingLargest) {
            LargestImagesView()
        }
        .navigationDestination(isPresented: $showingDuplicates) {
            DuplicateImagesView()
        }
        .task { await load() }
    }

    private var emptyAllMessage: String {
        let count = totalDeleted
        let imagesText = count == 1 ? "1 image" : "\(count) images"
        return "Permanently removes \(imagesText) (\(byteText(totalDeletedBytes))) from every session's recently deleted list. They can no longer be restored."
    }

    private func emptyAllDeleted() {
        guard !isEmptying, totalDeleted > 0 else { return }
        isEmptying = true
        let sessionIDs = sessions.map { $0.id }
        Task { @MainActor in
            var removed = 0
            var freed = 0
            for sessionID in sessionIDs {
                let url = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: url) else { continue }
                removed += await database.deletedCount()
                freed += await database.deletedStorageBytes()
                await database.clearDeletedImages()
                await database.close()
            }
            isEmptying = false
            await load()
            if removed > 0 {
                showNotice("Emptied \(removed) \(removed == 1 ? "image" : "images") · freed \(byteText(freed))")
            } else {
                showNotice("Nothing to empty")
            }
        }
    }

    private var workingOverlay: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(isTrimming ? "Trimming images…" : "Reading images…")
                    .font(.subheadline.weight(.medium))
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func prepareTrim() {
        guard !isPreparingTrim, !isTrimming else { return }
        isPreparingTrim = true
        Task { @MainActor in
            var built: [TrimSource] = []
            for summary in sessions {
                let url = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: url) else { continue }
                let records = await database.records()
                await database.close()
                if !records.isEmpty {
                    built.append(TrimSource(id: summary.id, name: summary.name, records: records))
                }
            }
            trimSources = built
            isPreparingTrim = false
            if built.isEmpty {
                showNotice("There are no images to trim")
            } else {
                showingTrimSheet = true
            }
        }
    }

    private func trimSessions(_ results: [(sessionID: String, ids: [Int64])]) {
        let total = results.reduce(0) { $0 + $1.ids.count }
        guard total > 0, !isTrimming else { return }
        isTrimming = true
        Task { @MainActor in
            var moved = 0
            for result in results {
                let url = SessionStore.directory(for: result.sessionID).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: url) else { continue }
                let removed = await database.deleteImages(ids: result.ids)
                await database.close()
                moved += removed
            }
            isTrimming = false
            await load()
            if moved == 0 {
                showNotice("Nothing was trimmed")
            } else {
                showNotice("Moved \(moved) \(moved == 1 ? "image" : "images") to recently deleted")
            }
        }
    }

    private func copySummary() {
        let listed = filteredRows
        guard !listed.isEmpty else { return }
        let listedBytes = listed.reduce(0) { $0 + $1.totalBytes }
        let listedImages = listed.reduce(0) { $0 + $1.summary.imageCount }
        var lines: [String] = [
            "Image Crawler — storage breakdown",
            "",
            "Total storage: \(byteText(listedBytes))",
            "Images: \(listedImages)",
            "Sessions: \(listed.count)",
            ""
        ]
        for row in listed {
            let summary = row.summary
            let imageLabel = summary.imageCount == 1 ? "1 image" : "\(summary.imageCount) images"
            lines.append("\(summary.name) · \(imageLabel) · \(byteText(summary.storageBytes)) images · \(byteText(summary.deletedBytes)) deleted · \(byteText(row.totalBytes)) total")
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        showNotice("Storage breakdown copied")
    }

    private func exportCSV() {
        let listed = filteredRows
        guard !listed.isEmpty else { return }
        var lines: [[String]] = [[
            "Session", "Images", "Image storage bytes", "Recently deleted", "Recently deleted bytes", "Total storage bytes"
        ]]
        for row in listed {
            lines.append([
                row.summary.name,
                "\(row.summary.imageCount)",
                "\(row.summary.storageBytes)",
                "\(row.summary.deletedCount)",
                "\(row.summary.deletedBytes)",
                "\(row.totalBytes)"
            ])
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("storage-breakdown.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func emptyDeleted(for row: Row) {
        guard !isEmptying else { return }
        isEmptying = true
        let sessionID = row.summary.id
        Task { @MainActor in
            let url = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
            var removed = 0
            var freed = 0
            if let database = try? SessionDatabase(fileURL: url) {
                removed = await database.deletedCount()
                freed = await database.deletedStorageBytes()
                await database.clearDeletedImages()
                await database.close()
            }
            isEmptying = false
            await load()
            if removed > 0 {
                showNotice("Emptied \(removed) \(removed == 1 ? "image" : "images") · freed \(byteText(freed))")
            } else {
                showNotice("Nothing to empty")
            }
        }
    }

    private func showNotice(_ message: String) {
        notice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if notice == message {
                notice = nil
            }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Total storage")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(byteText(totalBytes))
                .font(.system(size: 34, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(breakdownText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var breakdownText: String {
        "\(totalImages) \(totalImages == 1 ? "image" : "images") · \(totalDeleted) recently deleted · \(sessions.count) \(sessions.count == 1 ? "session" : "sessions")"
    }

    private func sessionCard(_ row: Row) -> some View {
        NavigationLink {
            SessionDetailView(summary: row.summary)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(row.summary.name)
                        .font(.headline)
                        .lineLimit(1)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color(.tertiarySystemFill))
                            Capsule()
                                .fill(accent)
                                .frame(width: barWidth(share: share(of: row), in: proxy.size.width))
                        }
                    }
                    .frame(height: 5)
                    Text(captionText(row))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                emptyTarget = row
            } label: {
                Label("Empty recently deleted", systemImage: "trash")
            }
            .disabled(row.summary.deletedCount == 0 || isEmptying)
        }
        .accessibilityLabel("\(row.summary.name), \(byteText(row.totalBytes)), \(row.summary.imageCount) \(row.summary.imageCount == 1 ? "image" : "images")")
    }

    private func share(of row: Row) -> Double {
        guard totalBytes > 0 else { return 0 }
        return Double(row.totalBytes) / Double(totalBytes)
    }

    private func barWidth(share: Double, in width: CGFloat) -> CGFloat {
        guard width > 0, share > 0 else { return 0 }
        return max(4, min(width, width * CGFloat(share)))
    }

    private func captionText(_ row: Row) -> String {
        var parts: [String] = []
        parts.append("\(row.summary.imageCount) \(row.summary.imageCount == 1 ? "image" : "images")")
        parts.append(byteText(row.summary.storageBytes))
        if row.summary.deletedBytes > 0 {
            parts.append("\(byteText(row.summary.deletedBytes)) recently deleted")
        }
        return parts.joined(separator: " · ")
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    @MainActor
    private func load() async {
        sessions = await SessionStore.list()
        isLoading = false
    }
}
