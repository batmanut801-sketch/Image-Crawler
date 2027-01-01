//
//  CrawlHistoryView.swift
//  Image Crawler
//
//  Every finished crawl with its date, start address, images saved and any
//  error, each row opening its session when the session still exists.
//

import SwiftUI

struct CrawlHistoryView: View {
    @ObservedObject private var store = CrawlHistoryStore.shared

    @State private var sessionsByID: [String: SessionSummary] = [:]
    @State private var isLoading = true
    @State private var confirmingClear = false
    @State private var openSession: SessionSummary?
    @State private var searchText = ""
    @State private var shareFile: SharePayload?

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredEntries: [CrawlHistoryEntry] {
        guard !query.isEmpty else { return store.entries }
        return store.entries.filter {
            $0.sessionName.lowercased().contains(query)
                || $0.startAddress.lowercased().contains(query)
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if store.entries.isEmpty {
                emptyState
            } else if filteredEntries.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                List {
                    ForEach(filteredEntries) { entry in
                        row(entry)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search history")
        .toolbar {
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

    private func row(_ entry: CrawlHistoryEntry) -> some View {
        let card = historyCard(entry)
        return Group {
            if let summary = sessionsByID[entry.sessionID] {
                Button {
                    openSession = summary
                } label: {
                    card
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(entry.sessionName)")
            } else {
                card
            }
        }
    }

    private func historyCard(_ entry: CrawlHistoryEntry) -> some View {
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
            if sessionsByID[entry.sessionID] != nil {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .contentShape(Rectangle())
    }

    private func hasError(_ entry: CrawlHistoryEntry) -> Bool {
        guard let error = entry.error else { return false }
        return !error.isEmpty
    }

    private func dateText(_ timestamp: Double) -> String {
        Date(timeIntervalSince1970: timestamp).formatted(date: .abbreviated, time: .shortened)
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
