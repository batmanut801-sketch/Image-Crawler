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
                Button("Clear") {
                    confirmingClear = true
                }
                .disabled(store.entries.isEmpty)
            }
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

    @MainActor
    private func loadSessions() async {
        let summaries = await SessionStore.list()
        sessionsByID = Dictionary(uniqueKeysWithValues: summaries.map { ($0.id, $0) })
        isLoading = false
    }
}
