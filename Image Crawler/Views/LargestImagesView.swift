//
//  LargestImagesView.swift
//  Image Crawler
//
//  The biggest images across every session, largest file first, each showing
//  its thumbnail, dimensions, size and session.
//

import SwiftUI
import UIKit

enum LargestImagesSort: String, CaseIterable, Identifiable {
    case largestFile = "Largest file"
    case widest = "Widest"
    case tallest = "Tallest"
    case newest = "Newest"

    var id: String { rawValue }
}

struct LargestImagesView: View {
    @Environment(\.appAccentColor) private var accent

    @State private var summariesByID: [String: SessionSummary] = [:]
    @State private var entries: [Entry] = []
    @State private var sessionOptions: [SessionSummary] = []
    @State private var selectedSessionID: String?
    @State private var selectedFormat: GalleryImageFormat?
    @State private var searchText = ""
    @State private var sort: LargestImagesSort = .largestFile
    @State private var isLoading = true
    @State private var shareFile: SharePayload?
    @State private var notice: String?

    private struct Entry: Identifiable {
        let sessionID: String
        let sessionName: String
        let record: ImageRecord
        let format: GalleryImageFormat?

        var id: String { "\(sessionID)-\(record.id)" }
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var displayedEntries: [Entry] {
        var matched = entries
        if let selectedSessionID {
            matched = matched.filter { $0.sessionID == selectedSessionID }
        }
        if let selectedFormat {
            matched = matched.filter { $0.format == selectedFormat }
        }
        if !query.isEmpty {
            matched = matched.filter { entry in
                if entry.record.url.lowercased().contains(query) { return true }
                if entry.sessionName.lowercased().contains(query) { return true }
                if let host = URL(string: entry.record.url)?.host?.lowercased(), host.contains(query) { return true }
                if let sourceHost = URL(string: entry.record.sourcePage)?.host?.lowercased(), sourceHost.contains(query) { return true }
                return false
            }
        }
        return sorted(matched)
    }

    private func sorted(_ items: [Entry]) -> [Entry] {
        switch sort {
        case .largestFile:
            return items.sorted { lhs, rhs in
                if lhs.record.byteSize != rhs.record.byteSize { return lhs.record.byteSize > rhs.record.byteSize }
                return lhs.id < rhs.id
            }
        case .widest:
            return items.sorted { lhs, rhs in
                if lhs.record.width != rhs.record.width { return lhs.record.width > rhs.record.width }
                if lhs.record.height != rhs.record.height { return lhs.record.height > rhs.record.height }
                if lhs.record.byteSize != rhs.record.byteSize { return lhs.record.byteSize > rhs.record.byteSize }
                return lhs.id < rhs.id
            }
        case .tallest:
            return items.sorted { lhs, rhs in
                if lhs.record.height != rhs.record.height { return lhs.record.height > rhs.record.height }
                if lhs.record.width != rhs.record.width { return lhs.record.width > rhs.record.width }
                if lhs.record.byteSize != rhs.record.byteSize { return lhs.record.byteSize > rhs.record.byteSize }
                return lhs.id < rhs.id
            }
        case .newest:
            return items.sorted { lhs, rhs in
                if lhs.record.createdAt != rhs.record.createdAt { return lhs.record.createdAt > rhs.record.createdAt }
                return lhs.id < rhs.id
            }
        }
    }

    private var selectedSessionName: String? {
        guard let selectedSessionID else { return nil }
        return sessionOptions.first { $0.id == selectedSessionID }?.name
    }

    private var totalBytes: Int {
        displayedEntries.reduce(0) { $0 + $1.record.byteSize }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if entries.isEmpty {
                ContentUnavailableView {
                    Label("No images yet", systemImage: "photo")
                } description: {
                    Text("Images saved in your sessions show up here, largest first.")
                }
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        sessionPicker
                        formatFilter
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    ScrollView {
                        VStack(spacing: 12) {
                            headerCard
                            if displayedEntries.isEmpty {
                                VStack(spacing: 10) {
                                    Text(emptyResultMessage)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                    if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Button("Clear search") {
                                            searchText = ""
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 20)
                            } else {
                                ForEach(displayedEntries) { entry in
                                    rowCard(entry)
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
        }
        .navigationTitle("Largest images")
        .navigationBarTitleDisplayMode(.inline)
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
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search images")
        .toolbar {
            if !entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(LargestImagesSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort images")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            copySummary()
                        } label: {
                            Label("Copy summary", systemImage: "doc.on.doc")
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
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
        .task { await load() }
    }

    private var sessionPicker: some View {
        Menu {
            Button("All sessions") {
                selectedSessionID = nil
            }
            ForEach(sessionOptions) { session in
                Button(session.name) {
                    selectedSessionID = session.id
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.footnote)
                Text(selectedSessionName ?? "All sessions")
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .accessibilityLabel("Filter by session")
    }

    private var formatOptions: [GalleryImageFormat] {
        [.jpeg, .png, .gif, .webp]
    }

    @ViewBuilder
    private var formatFilter: some View {
        if let selectedFormat {
            Button {
                self.selectedFormat = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .font(.footnote)
                    Text(selectedFormat.rawValue)
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(selectedFormat.rawValue) filter")
        } else {
            Menu {
                Button("All formats") {
                    selectedFormat = nil
                }
                ForEach(formatOptions) { format in
                    Button(format.rawValue) {
                        selectedFormat = format
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.footnote)
                    Text("All formats")
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .accessibilityLabel("Filter by format")
        }
    }

    private var emptyResultMessage: String {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, let selectedFormat {
            return "No \(selectedFormat.rawValue) image matches “\(trimmed)”."
        }
        if !trimmed.isEmpty {
            return "No image matches “\(trimmed)”."
        }
        if let selectedFormat {
            return "No \(selectedFormat.rawValue) images to show."
        }
        return "No images match the current filters."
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
            let shownCount = displayedEntries.count
            let sessionCount = Set(displayedEntries.map { $0.sessionID }).count
            Text("\(shownCount) \(shownCount == 1 ? "image" : "images") across \(sessionCount) \(sessionCount == 1 ? "session" : "sessions")")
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

    @ViewBuilder
    private func rowCard(_ entry: Entry) -> some View {
        if let summary = summariesByID[entry.sessionID] {
            NavigationLink {
                SessionDetailView(summary: summary)
            } label: {
                rowContent(entry)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(entry.sessionName), \(entry.record.width) by \(entry.record.height), \(byteText(entry.record.byteSize))")
        } else {
            rowContent(entry)
        }
    }

    private func rowContent(_ entry: Entry) -> some View {
        HStack(spacing: 12) {
            thumbnail(for: entry.record)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(entry.record.width) × \(entry.record.height)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Text(byteText(entry.record.byteSize))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(entry.sessionName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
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

    private func thumbnail(for record: ImageRecord) -> some View {
        Group {
            if !record.thumbData.isEmpty, let image = UIImage(data: record.thumbData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(.tertiarySystemFill)
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func copySummary() {
        let shown = displayedEntries
        guard !shown.isEmpty else { return }
        let lines = shown.map { entry in
            "\(entry.sessionName) · \(entry.record.width) × \(entry.record.height) · \(byteText(entry.record.byteSize))"
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        let message = "Copied \(shown.count) \(shown.count == 1 ? "image" : "images")"
        notice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if notice == message {
                notice = nil
            }
        }
    }

    private func exportCSV() {
        var lines: [[String]] = [["Session", "Width", "Height", "File size bytes", "URL"]]
        for entry in displayedEntries {
            lines.append([
                entry.sessionName,
                "\(entry.record.width)",
                "\(entry.record.height)",
                "\(entry.record.byteSize)",
                entry.record.url
            ])
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("largest-images.csv")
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

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    @MainActor
    private func load() async {
        let summaries = await SessionStore.list()
        var byID: [String: SessionSummary] = [:]
        var collected: [Entry] = []
        for summary in summaries {
            byID[summary.id] = summary
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let records = await database.records()
            let formats = await database.imageFormats()
            await database.close()
            for record in records {
                let format = GalleryImageFormat.detect(label: formats[record.id], url: record.url)
                collected.append(Entry(sessionID: summary.id, sessionName: summary.name, record: record, format: format))
            }
        }
        summariesByID = byID
        sessionOptions = summaries.filter { summary in
            collected.contains { $0.sessionID == summary.id }
        }
        entries = collected.sorted { lhs, rhs in
            if lhs.record.byteSize != rhs.record.byteSize { return lhs.record.byteSize > rhs.record.byteSize }
            return lhs.id < rhs.id
        }
        if let selectedSessionID, !sessionOptions.contains(where: { $0.id == selectedSessionID }) {
            self.selectedSessionID = nil
        }
        if let selectedFormat, !entries.contains(where: { $0.format == selectedFormat }) {
            self.selectedFormat = nil
        }
        isLoading = false
    }
}
