//
//  RecentlyViewedView.swift
//  Image Crawler
//
//  The images opened most recently across every session, so the user can
//  return to one quickly. Tapping an entry opens the viewer with its session's
//  records so swiping continues there.
//

import SwiftUI
import UIKit

struct RecentlyViewedView: View {
    private struct ViewedDayGroup: Identifiable {
        let day: Date
        let entries: [ViewedImageEntry]

        var id: Date { day }
    }

    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var store = ViewedImageStore.shared

    @State private var thumbnails: [String: Data] = [:]
    @State private var imageURLs: [String: String] = [:]
    @State private var missing: Set<String> = []
    @State private var isLoading = true
    @State private var confirmingClear = false
    @State private var viewerRequest: ViewerRequest?
    @State private var sharePayload: SharePayload?
    @State private var selectedSessionID: String?
    @State private var removedEntry: ViewedImageEntry?
    @State private var removedIndex: Int?
    @State private var undoNotice: String?
    @State private var copiedNotice: String?

    private var visibleEntries: [ViewedImageEntry] {
        store.entries.filter { !missing.contains($0.id) }
    }

    private var sessionChoices: [(id: String, name: String)] {
        var seen = Set<String>()
        var choices: [(id: String, name: String)] = []
        for entry in visibleEntries where seen.insert(entry.sessionID).inserted {
            let name = entry.sessionName.isEmpty ? "Untitled crawl" : entry.sessionName
            choices.append((id: entry.sessionID, name: name))
        }
        return choices
    }

    private var selectedSessionName: String? {
        guard let selectedSessionID else { return nil }
        return sessionChoices.first { $0.id == selectedSessionID }?.name
    }

    private var filteredEntries: [ViewedImageEntry] {
        guard let selectedSessionID else { return visibleEntries }
        return visibleEntries.filter { $0.sessionID == selectedSessionID }
    }

    private var dayGroups: [ViewedDayGroup] {
        let calendar = Calendar.current
        var grouped: [Date: [ViewedImageEntry]] = [:]
        for entry in filteredEntries {
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: entry.openedAt))
            grouped[day, default: []].append(entry)
        }
        return grouped.keys.sorted(by: >).map { day in
            ViewedDayGroup(day: day, entries: grouped[day] ?? [])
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
            } else if visibleEntries.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    if let selectedSessionName {
                        filterChip(selectedSessionName)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .padding(.bottom, 4)
                    }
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
            } else if let copiedNotice {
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
        .navigationTitle("Recently viewed")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("All sessions") {
                        selectedSessionID = nil
                    }
                    ForEach(sessionChoices, id: \.id) { choice in
                        Button(choice.name) {
                            selectedSessionID = choice.id
                        }
                    }
                } label: {
                    Image(systemName: selectedSessionID == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
                .disabled(visibleEntries.isEmpty)
                .accessibilityLabel("Filter by session")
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
                    shareRecentlyViewed()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(filteredEntries.isEmpty)
                .accessibilityLabel("Share recently viewed")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Clear") {
                    confirmingClear = true
                }
                .disabled(store.entries.isEmpty)
            }
        }
        .confirmationDialog(
            "Clear recently viewed?",
            isPresented: $confirmingClear,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) {
                store.clear()
                thumbnails = [:]
                imageURLs = [:]
                missing = []
                selectedSessionID = nil
                undoNotice = nil
                copiedNotice = nil
                removedEntry = nil
                removedIndex = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The list of opened images is emptied. The images themselves stay in their sessions.")
        }
        .task { await loadThumbnails() }
        .sheet(item: $viewerRequest, onDismiss: {
            Task { await loadThumbnails() }
        }) { request in
            ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No recently viewed images", systemImage: "clock")
        } description: {
            Text("Images you open in the viewer show up here so you can return to them quickly.")
        }
    }

    private func filterChip(_ name: String) -> some View {
        HStack {
            Button {
                selectedSessionID = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .font(.caption2)
                    Text(name)
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(name) filter")
            Spacer(minLength: 0)
        }
    }

    private func row(_ entry: ViewedImageEntry) -> some View {
        Button {
            open(entry)
        } label: {
            HStack(spacing: 12) {
                thumbnail(entry)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.sessionName.isEmpty ? "Untitled crawl" : entry.sessionName)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(entry.width) × \(entry.height) px · \(ByteCountFormatter.string(fromByteCount: Int64(entry.byteSize), countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Text(openedText(entry.openedAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                copyLink(entry)
            } label: {
                Label("Copy link", systemImage: "link")
            }
            .disabled((imageURLs[entry.id] ?? "").isEmpty)
        }
        .accessibilityLabel("Open image from \(entry.sessionName), \(entry.width) by \(entry.height) pixels")
    }

    private func thumbnail(_ entry: ViewedImageEntry) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accent.opacity(0.12))
            if let data = thumbnails[entry.id], let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.title3)
                    .foregroundStyle(accent)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func openedText(_ timestamp: Double) -> String {
        let date = Date(timeIntervalSince1970: timestamp)
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return "Opened \(formatter.localizedString(for: date, relativeTo: Date()))"
    }

    private func copyLink(_ entry: ViewedImageEntry) {
        guard let address = imageURLs[entry.id], !address.isEmpty else { return }
        UIPasteboard.general.string = address
        let message = "Link copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func copySummary() {
        let listed = filteredEntries
        guard !listed.isEmpty else { return }
        let lines = listed.map { entry -> String in
            let name = entry.sessionName.isEmpty ? "Untitled crawl" : entry.sessionName
            let opened = Date(timeIntervalSince1970: entry.openedAt).formatted(date: .abbreviated, time: .shortened)
            return "\(name) — \(entry.width)×\(entry.height) px — \(opened)"
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        let message = "Copied \(listed.count) \(listed.count == 1 ? "image" : "images")"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func shareRecentlyViewed() {
        let shown = filteredEntries
        guard !shown.isEmpty else { return }
        var lines: [String] = []
        for entry in shown {
            let name = entry.sessionName.isEmpty ? "Untitled crawl" : entry.sessionName
            let address = imageURLs[entry.id] ?? ""
            lines.append("\(name) — \(entry.width)×\(entry.height) px — \(address)")
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("recently-viewed.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func removeEntry(_ entry: ViewedImageEntry) {
        let index = store.entries.firstIndex(where: { $0.id == entry.id }) ?? 0
        store.remove(id: entry.id)
        removedEntry = entry
        removedIndex = index
        if let selected = selectedSessionID,
           !store.entries.contains(where: { $0.sessionID == selected && !missing.contains($0.id) }) {
            selectedSessionID = nil
        }
        let message = "Removed from recently viewed"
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

    private func open(_ entry: ViewedImageEntry) {
        let databaseURL = SessionStore.directory(for: entry.sessionID).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        Task { @MainActor in
            let records = await database.records()
            guard records.contains(where: { $0.id == entry.imageID }) else {
                await database.close()
                await loadThumbnails()
                return
            }
            viewerRequest = ViewerRequest(records: records, initialID: entry.imageID, database: database)
        }
    }

    @MainActor
    private func loadThumbnails() async {
        var found: [String: Data] = [:]
        var urls: [String: String] = [:]
        var gone = Set<String>()
        var openDatabases: [String: SessionDatabase] = [:]
        for entry in store.entries {
            if let database = openDatabases[entry.sessionID] {
                if let record = await database.imageRecord(id: entry.imageID) {
                    found[entry.id] = record.thumbData
                    urls[entry.id] = record.url
                } else {
                    gone.insert(entry.id)
                }
                continue
            }
            let databaseURL = SessionStore.directory(for: entry.sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else {
                gone.insert(entry.id)
                continue
            }
            openDatabases[entry.sessionID] = database
            if let record = await database.imageRecord(id: entry.imageID) {
                found[entry.id] = record.thumbData
                urls[entry.id] = record.url
            } else {
                gone.insert(entry.id)
            }
        }
        for (_, database) in openDatabases {
            await database.close()
        }
        thumbnails = found
        imageURLs = urls
        missing = gone
        if let selected = selectedSessionID,
           !store.entries.contains(where: { $0.sessionID == selected && !gone.contains($0.id) }) {
            selectedSessionID = nil
        }
        isLoading = false
    }
}
