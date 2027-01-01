//
//  SessionNotesView.swift
//  Image Crawler
//
//  Every saved session that carries a note, newest first.
//

import SwiftUI
import UIKit

struct SessionNoteEntry: Identifiable {
    let summary: SessionSummary
    let note: String
    var pinned: Bool = false

    var id: String { summary.id }
}

enum SessionNotesSort: String, CaseIterable, Identifiable {
    case newest = "Newest first"
    case name = "Name A–Z"

    var id: String { rawValue }
}

struct SessionNotesView: View {
    @Environment(\.appAccentColor) private var accent
    @State private var entries: [SessionNoteEntry] = []
    @State private var isLoading = true
    @State private var searchText = ""
    @State private var sort: SessionNotesSort = .newest
    @State private var pinnedOnly = false
    @State private var sharePayload: SharePayload?
    @State private var copiedNotice: String?
    @State private var noteToRemove: SessionNoteEntry?

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredEntries: [SessionNoteEntry] {
        let base = pinnedOnly ? entries.filter { $0.pinned } : entries
        let matched: [SessionNoteEntry]
        if query.isEmpty {
            matched = base
        } else {
            matched = base.filter { entry in
                entry.summary.name.lowercased().contains(query)
                    || entry.note.lowercased().contains(query)
            }
        }
        guard sort == .name else { return matched }
        return matched.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned && !rhs.pinned }
            let cmp = lhs.summary.name.localizedCaseInsensitiveCompare(rhs.summary.name)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.summary.createdAt > rhs.summary.createdAt
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if entries.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    if pinnedOnly {
                        pinnedFilterChip
                            .padding(.horizontal, 16)
                            .padding(.bottom, 4)
                    }
                    if filteredEntries.isEmpty {
                        VStack(spacing: 12) {
                            Text(emptyResultText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            if !query.isEmpty {
                                Button("Clear search") {
                                    searchText = ""
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            if pinnedOnly {
                                Button("Show all notes") {
                                    pinnedOnly = false
                                    searchText = ""
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .padding(.top, 32)
                        Spacer(minLength: 0)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredEntries) { entry in
                                    noteCard(entry)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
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
        .navigationTitle("Session notes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(SessionNotesSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort notes")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Filter", selection: $pinnedOnly) {
                            Text("All notes").tag(false)
                            Text("Pinned notes").tag(true)
                        }
                    } label: {
                        Image(systemName: pinnedOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filter notes")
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
                        shareNotes()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share notes")
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .alert("Remove note?", isPresented: removeNoteBinding, presenting: noteToRemove) { entry in
            Button("Remove", role: .destructive) {
                removeNote(entry)
            }
            Button("Cancel", role: .cancel) {
                noteToRemove = nil
            }
        } message: { entry in
            Text("The note on “\(entry.summary.name)” is cleared. The session and its images are kept.")
        }
        .task { await load() }
    }

    private var pinnedFilterChip: some View {
        HStack {
            Button {
                pinnedOnly = false
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                    Text("Pinned notes")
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
            .accessibilityLabel("Remove Pinned notes filter")
            Spacer(minLength: 0)
        }
    }

    private var emptyResultText: String {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if pinnedOnly {
            if trimmed.isEmpty {
                return "No pinned notes yet. Pin a note from its menu to keep it here."
            }
            return "No pinned note matches “\(trimmed)”."
        }
        return "No note matches “\(trimmed)”."
    }

    private func copySummary() {
        let listed = filteredEntries
        guard !listed.isEmpty else { return }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        var blocks: [String] = []
        for entry in listed {
            let name = entry.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            var header = "\(name.isEmpty ? "Untitled crawl" : name) — \(formatter.string(from: entry.summary.createdAt))"
            if entry.pinned {
                header += " · Pinned"
            }
            blocks.append("\(header)\n\(entry.note)")
        }
        UIPasteboard.general.string = blocks.joined(separator: "\n\n")
        showNotice(listed.count == 1 ? "Copied 1 note" : "Copied \(listed.count) notes")
    }

    private func exportCSV() {
        let listed = filteredEntries
        guard !listed.isEmpty else { return }
        var rows: [[String]] = [["Session", "Date", "Pinned", "Note"]]
        let formatter = ISO8601DateFormatter()
        for entry in listed {
            let name = entry.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            rows.append([
                name.isEmpty ? "Untitled crawl" : name,
                formatter.string(from: entry.summary.createdAt),
                entry.pinned ? "Yes" : "No",
                entry.note
            ])
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("session-notes.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func shareNotes() {
        guard !entries.isEmpty else { return }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        var lines: [String] = ["Image Crawler — session notes", ""]
        for entry in entries {
            lines.append("\(entry.summary.name) — \(formatter.string(from: entry.summary.createdAt))")
            lines.append(entry.note)
            lines.append("")
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("session-notes.txt")
        do {
            try lines.joined(separator: "\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search notes", text: $searchText)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                    if entry.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(accent)
                            .accessibilityLabel("Pinned")
                    }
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
        .contextMenu {
            Button {
                copyNote(entry)
            } label: {
                Label("Copy note", systemImage: "doc.on.doc")
            }
            Button {
                togglePin(entry)
            } label: {
                Label(entry.pinned ? "Unpin note" : "Pin note",
                      systemImage: entry.pinned ? "pin.slash" : "pin")
            }
            Button(role: .destructive) {
                noteToRemove = entry
            } label: {
                Label("Remove note", systemImage: "trash")
            }
        }
    }

    private var removeNoteBinding: Binding<Bool> {
        Binding(get: { noteToRemove != nil }, set: { if !$0 { noteToRemove = nil } })
    }

    private func removeNote(_ entry: SessionNoteEntry) {
        noteToRemove = nil
        let databaseURL = SessionStore.directory(for: entry.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        Task { @MainActor in
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
            await database.setMeta("note", "")
            await database.close()
            showNotice("Note removed")
            await load()
        }
    }

    private func togglePin(_ entry: SessionNoteEntry) {
        let newPinned = !entry.pinned
        let databaseURL = SessionStore.directory(for: entry.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        Task { @MainActor in
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
            await database.setMeta("note_pinned", newPinned ? "1" : "0")
            await database.close()
            if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                entries[index].pinned = newPinned
            }
            sortEntries()
            showNotice(newPinned ? "Note pinned" : "Note unpinned")
        }
    }

    private func sortEntries() {
        entries.sort { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned && !rhs.pinned }
            return lhs.summary.createdAt > rhs.summary.createdAt
        }
    }

    private func copyNote(_ entry: SessionNoteEntry) {
        guard !entry.note.isEmpty else { return }
        UIPasteboard.general.string = entry.note
        showNotice("Note copied")
    }

    private func showNotice(_ message: String) {
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func load() async {
        let summaries = await SessionStore.list()
        var found: [SessionNoteEntry] = []
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let note = (await database.meta("note"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let pinned = (await database.meta("note_pinned")) == "1"
            await database.close()
            guard !note.isEmpty else { continue }
            found.append(SessionNoteEntry(summary: summary, note: note, pinned: pinned))
        }
        entries = found
        sortEntries()
        isLoading = false
    }
}
