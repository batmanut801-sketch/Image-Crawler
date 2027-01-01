//
//  CrawlHistoryView.swift
//  Image Crawler
//
//  Every finished crawl with its date, start address, images saved and any
//  error, each row opening its session when the session still exists.
//

import SwiftUI
import UIKit

struct CrawlHistoryView: View {
    private struct ReCrawlRequest: Identifiable {
        let address: String

        var id: String { address }
    }

    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var store = CrawlHistoryStore.shared

    @State private var sessionsByID: [String: SessionSummary] = [:]
    @State private var isLoading = true
    @State private var confirmingClear = false
    @State private var openSession: SessionSummary?
    @State private var searchText = ""
    @State private var shareFile: SharePayload?
    @State private var reCrawlRequest: ReCrawlRequest?
    @State private var errorsOnly = false
    @State private var removedEntry: CrawlHistoryEntry?
    @State private var removedIndex: Int?
    @State private var undoNotice: String?
    @State private var copyNotice: String?

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var errorEntries: [CrawlHistoryEntry] {
        store.entries.filter { hasError($0) }
    }

    private var filteredEntries: [CrawlHistoryEntry] {
        let base = errorsOnly ? errorEntries : store.entries
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.sessionName.lowercased().contains(query)
                || $0.startAddress.lowercased().contains(query)
        }
    }

    private struct HistoryDayGroup: Identifiable {
        let day: Date
        let entries: [CrawlHistoryEntry]

        var id: Double { day.timeIntervalSince1970 }
    }

    private var dayGroups: [HistoryDayGroup] {
        let calendar = Calendar.current
        var grouped: [Date: [CrawlHistoryEntry]] = [:]
        for entry in filteredEntries {
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: entry.date))
            grouped[day, default: []].append(entry)
        }
        return grouped.keys.sorted(by: >).map { day in
            HistoryDayGroup(day: day, entries: grouped[day] ?? [])
        }
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .complete, time: .omitted)
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if store.entries.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    if errorsOnly {
                        errorFilterChip
                    }
                    if filteredEntries.isEmpty {
                        if errorsOnly && errorEntries.isEmpty {
                            errorsEmptyState
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else {
                        List {
                            ForEach(dayGroups) { group in
                                Section {
                                    ForEach(group.entries) { entry in
                                        row(entry)
                                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                            .listRowBackground(Color.clear)
                                            .listRowSeparator(.hidden)
                                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                                Button(role: .destructive) {
                                                    removeEntry(entry)
                                                } label: {
                                                    Label("Remove", systemImage: "trash")
                                                }
                                            }
                                    }
                                } header: {
                                    Text(dayTitle(group.day))
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .textCase(nil)
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                        .scrollContentBackground(.hidden)
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let undoNotice, removedEntry != nil {
                HStack(spacing: 12) {
                    Text(undoNotice)
                        .font(.footnote.weight(.medium))
                    Button("Undo") {
                        undoRemove()
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(accent)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 16)
                .transition(.opacity)
            } else if let copyNotice {
                Text(copyNotice)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search history")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Filter", selection: $errorsOnly) {
                        Text("All entries").tag(false)
                        Text("With errors").tag(true)
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .disabled(store.entries.isEmpty)
                .accessibilityLabel("Filter the crawl history")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    copySummary()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .disabled(filteredEntries.isEmpty)
                .accessibilityLabel("Copy summary")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    exportCSV()
                } label: {
                    Image(systemName: "tablecells")
                }
                .disabled(filteredEntries.isEmpty)
                .accessibilityLabel("Export CSV")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Clear") {
                    confirmingClear = true
                }
                .disabled(store.entries.isEmpty)
            }
        }
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $reCrawlRequest) { request in
            NewCrawlView(initialAddress: request.address)
        }
        .confirmationDialog(
            "Clear crawl history?",
            isPresented: $confirmingClear,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) {
                store.clear()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The history is emptied. The sessions themselves stay in the Crawls list.")
        }
        .navigationDestination(item: $openSession) { summary in
            SessionDetailView(summary: summary)
        }
        .task { await loadSessions() }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No crawl history", systemImage: "clock")
        } description: {
            Text("Finished crawls appear here with their date, start address and how many images they saved.")
        }
    }

    private var errorFilterChip: some View {
        HStack {
            Button {
                errorsOnly = false
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.caption2)
                    Text("With errors")
                        .font(.footnote.weight(.medium))
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove With errors filter")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var errorsEmptyState: some View {
        ContentUnavailableView {
            Label("No errors in the history", systemImage: "checkmark.circle")
        } description: {
            Text("Every finished crawl in the history ended without an error.")
        } actions: {
            Button("Show all entries") {
                errorsOnly = false
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func removeEntry(_ entry: CrawlHistoryEntry) {
        let index = store.entries.firstIndex(where: { $0.id == entry.id }) ?? 0
        store.remove(id: entry.id)
        removedEntry = entry
        removedIndex = index
        let message = "Entry removed"
        undoNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if undoNotice == message {
                undoNotice = nil
                removedEntry = nil
                removedIndex = nil
            }
        }
    }

    private func undoRemove() {
        guard let entry = removedEntry else { return }
        let index = removedIndex ?? 0
        undoNotice = nil
        removedEntry = nil
        removedIndex = nil
        store.restore(entry, at: index)
    }

    private func row(_ entry: CrawlHistoryEntry) -> some View {
        HStack(spacing: 12) {
            if let summary = sessionsByID[entry.sessionID] {
                Button {
                    openSession = summary
                } label: {
                    historyContent(entry, showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(entry.sessionName)")
            } else {
                historyContent(entry, showsChevron: false)
            }
            Button {
                reCrawlRequest = ReCrawlRequest(address: entry.startAddress)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(width: 34, height: 34)
                    .background(accent.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(entry.startAddress.isEmpty)
            .accessibilityLabel("Crawl again")
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func historyContent(_ entry: CrawlHistoryEntry, showsChevron: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: hasError(entry) ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(hasError(entry) ? Color.orange : Color.green)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.sessionName.isEmpty ? "Untitled crawl" : entry.sessionName)
                    .font(.headline)
                    .lineLimit(1)
                Text(dateText(entry.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(entry.imagesSaved) \(entry.imagesSaved == 1 ? "image" : "images") saved")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if !entry.startAddress.isEmpty {
                    Text(entry.startAddress)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let error = entry.error, !error.isEmpty {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }

    private func hasError(_ entry: CrawlHistoryEntry) -> Bool {
        guard let error = entry.error else { return false }
        return !error.isEmpty
    }

    private func dateText(_ timestamp: Double) -> String {
        Date(timeIntervalSince1970: timestamp).formatted(date: .abbreviated, time: .shortened)
    }

    private func copySummary() {
        let shown = filteredEntries
        guard !shown.isEmpty else { return }
        let lines = shown.map { entry in
            var parts: [String] = []
            let name = entry.sessionName.trimmingCharacters(in: .whitespacesAndNewlines)
            parts.append(name.isEmpty ? "Untitled crawl" : name)
            parts.append(dateText(entry.date))
            if !entry.startAddress.isEmpty {
                parts.append(entry.startAddress)
            }
            parts.append("\(entry.imagesSaved) \(entry.imagesSaved == 1 ? "image" : "images") saved")
            if let error = entry.error, !error.isEmpty {
                parts.append("Error: \(error)")
            }
            return parts.joined(separator: " · ")
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        let message = "History copied"
        copyNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if copyNotice == message {
                copyNotice = nil
            }
        }
    }

    private func exportCSV() {
        var rows: [[String]] = [["Session", "Date", "Start address", "Images saved", "Error"]]
        let formatter = ISO8601DateFormatter()
        for entry in filteredEntries {
            rows.append([
                entry.sessionName,
                formatter.string(from: Date(timeIntervalSince1970: entry.date)),
                entry.startAddress,
                "\(entry.imagesSaved)",
                entry.error ?? ""
            ])
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("crawl-history.csv")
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

    @MainActor
    private func loadSessions() async {
        let summaries = await SessionStore.list()
        sessionsByID = Dictionary(uniqueKeysWithValues: summaries.map { ($0.id, $0) })
        isLoading = false
    }
}
