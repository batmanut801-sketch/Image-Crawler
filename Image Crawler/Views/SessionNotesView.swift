//
//  SessionNotesView.swift
//  Image Crawler
//
//  Every saved session that carries a note, newest first.
//

import SwiftUI

struct SessionNoteEntry: Identifiable {
    let summary: SessionSummary
    let note: String

    var id: String { summary.id }
}

struct SessionNotesView: View {
    @State private var entries: [SessionNoteEntry] = []
    @State private var isLoading = true

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if entries.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(entries) { entry in
                            noteCard(entry)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
        }
        .navigationTitle("Session notes")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "note.text")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No notes yet")
                .font(.headline)
            Text("Add a note to a session from its more menu and it will show up here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private func noteCard(_ entry: SessionNoteEntry) -> some View {
        NavigationLink(value: entry.summary) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.summary.name)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(entry.summary.createdAt, style: .date)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 8) {
                    Text(entry.note)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        let summaries = await SessionStore.list()
        var found: [SessionNoteEntry] = []
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let note = (await database.meta("note"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            await database.close()
            guard !note.isEmpty else { continue }
            found.append(SessionNoteEntry(summary: summary, note: note))
        }
        entries = found.sorted { $0.summary.createdAt > $1.summary.createdAt }
        isLoading = false
    }
}
