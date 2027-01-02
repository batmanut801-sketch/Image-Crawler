//
//  AllTagsView.swift
//  Image Crawler
//
//  Every tag carried by images in any saved session, with the sessions that use it.
//

import SwiftUI
import UIKit

struct GlobalTagSession: Identifiable {
    let summary: SessionSummary
    let count: Int
    let storageBytes: Int

    var id: String { summary.id }
}

struct GlobalTagGroup: Identifiable {
    let tag: String
    let sessions: [GlobalTagSession]

    var id: String { tag }

    var totalImages: Int {
        sessions.reduce(0) { $0 + $1.count }
    }

    var totalStorageBytes: Int {
        sessions.reduce(0) { $0 + $1.storageBytes }
    }
}

enum AllTagsSort: String, CaseIterable, Identifiable {
    case mostImages = "Most images"
    case largestStorage = "Largest storage"
    case name = "Name A–Z"

    var id: String { rawValue }
}

struct AllTagsView: View {
    private struct PendingTagDelete {
        let tag: String
        let count: Int
    }

    private enum TagColorFilter: Hashable {
        case all
        case defaultColor
        case color(TagColor)
    }

    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var tagColors = TagColorStore.shared
    @ObservedObject private var starredTags = StarredTagStore.shared

    @State private var groups: [GlobalTagGroup] = []
    @State private var sessions: [SessionSummary] = []
    @State private var isLoading = true
    @State private var searchText = ""
    @State private var selectedSessionID: String?
    @State private var sort: AllTagsSort = .mostImages
    @State private var starredOnly = false
    @State private var colorFilter: TagColorFilter = .all
    @State private var sharePayload: SharePayload?
    @State private var copiedNotice: String?
    @State private var renamingTag: String?
    @State private var renameText = ""
    @State private var isRenaming = false
    @State private var tagToDelete: PendingTagDelete?
    @State private var isDeletingTag = false
    @State private var compareBase: TagCompareBase?
    @State private var pendingCompare: TagCompareRequest?
    @State private var compareRequest: TagCompareRequest?

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var selectedSessionName: String? {
        guard let selectedSessionID else { return nil }
        return sessions.first { $0.id == selectedSessionID }?.name
    }

    private var sessionScopedGroups: [GlobalTagGroup] {
        guard let selectedSessionID else { return groups }
        return groups.compactMap { group in
            guard let entry = group.sessions.first(where: { $0.summary.id == selectedSessionID }) else { return nil }
            return GlobalTagGroup(tag: group.tag, sessions: [entry])
        }
    }

    private var filteredGroups: [GlobalTagGroup] {
        var scoped = starredOnly ? sessionScopedGroups.filter { starredTags.isStarred($0.tag) } : sessionScopedGroups
        switch colorFilter {
        case .all:
            break
        case .defaultColor:
            scoped = scoped.filter { tagColors.color(for: $0.tag) == nil }
        case .color(let color):
            scoped = scoped.filter { tagColors.color(for: $0.tag) == color }
        }
        let matched: [GlobalTagGroup]
        if query.isEmpty {
            matched = scoped
        } else {
            matched = scoped.filter { $0.tag.lowercased().contains(query) }
        }
        switch sort {
        case .mostImages:
            return matched.sorted { lhs, rhs in
                if lhs.totalImages != rhs.totalImages { return lhs.totalImages > rhs.totalImages }
                return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
            }
        case .largestStorage:
            return matched.sorted { lhs, rhs in
                if lhs.totalStorageBytes != rhs.totalStorageBytes { return lhs.totalStorageBytes > rhs.totalStorageBytes }
                if lhs.totalImages != rhs.totalImages { return lhs.totalImages > rhs.totalImages }
                return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
            }
        case .name:
            return matched.sorted { lhs, rhs in
                lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
            }
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if groups.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        searchField
                        sessionPicker
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    if starredOnly || colorFilter != .all {
                        activeFilterChips
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }
                    if filteredGroups.isEmpty {
                        VStack(spacing: 12) {
                            Text(noMatchText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            if !query.isEmpty {
                                if starredOnly || colorFilter != .all {
                                    Button("Clear search") {
                                        searchText = ""
                                    }
                                    .buttonStyle(.bordered)
                                } else {
                                    Button("Clear search") {
                                        searchText = ""
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                            }
                            if starredOnly || colorFilter != .all {
                                Button("Show all tags") {
                                    starredOnly = false
                                    colorFilter = .all
                                    searchText = ""
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            if selectedSessionID != nil {
                                if query.isEmpty {
                                    Button("Show all sessions") {
                                        selectedSessionID = nil
                                    }
                                    .buttonStyle(.borderedProminent)
                                } else {
                                    Button("Show all sessions") {
                                        selectedSessionID = nil
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                        .padding(.top, 32)
                        Spacer(minLength: 0)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredGroups) { group in
                                    tagCard(group)
                                        .contextMenu {
                                            Button {
                                                startRename(group.tag)
                                            } label: {
                                                Label("Rename tag", systemImage: "pencil")
                                            }
                                            Button(role: .destructive) {
                                                startDelete(group)
                                            } label: {
                                                Label("Delete tag", systemImage: "trash")
                                            }
                                            Button {
                                                copyTag(group.tag)
                                            } label: {
                                                Label("Copy tag", systemImage: "doc.on.doc")
                                            }
                                            Button {
                                                compareBase = TagCompareBase(tag: group.tag)
                                            } label: {
                                                Label("Compare tags with…", systemImage: "square.split.2x1")
                                            }
                                        }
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
        .navigationTitle("All tags")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink("Manage") {
                    TagManagerView(onTagsChanged: {
                        Task { await load() }
                    })
                }
            }
            if !groups.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Filter", selection: $starredOnly) {
                            Text("All tags").tag(false)
                            Text("Starred tags").tag(true)
                        }
                        Picker("Colour", selection: $colorFilter) {
                            Text("All colours").tag(TagColorFilter.all)
                            Text("Default colour").tag(TagColorFilter.defaultColor)
                            ForEach(TagColor.allCases) { option in
                                Text(option.label).tag(TagColorFilter.color(option))
                            }
                        }
                    } label: {
                        Image(systemName: starredOnly || colorFilter != .all ? "star.circle.fill" : "star.circle")
                    }
                    .accessibilityLabel("Filter tags")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(AllTagsSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort tags")
                }
                if !filteredGroups.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            exportCSV()
                        } label: {
                            Image(systemName: "tablecells")
                        }
                        .accessibilityLabel("Export CSV")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            copySummary()
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .accessibilityLabel("Copy summary")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            shareTags()
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share tags")
                    }
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $compareBase, onDismiss: {
            if let pending = pendingCompare {
                pendingCompare = nil
                compareRequest = pending
            }
        }) { base in
            TagComparePicker(baseTag: base.tag, tags: groups.map { (tag: $0.tag, count: $0.totalImages) }) { other in
                pendingCompare = TagCompareRequest(firstTag: base.tag, secondTag: other)
                compareBase = nil
            }
        }
        .sheet(item: $compareRequest) { request in
            NavigationStack {
                TagCompareView(firstTag: request.firstTag, secondTag: request.secondTag)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Close") {
                                compareRequest = nil
                            }
                        }
                    }
            }
        }
        .alert("Rename tag", isPresented: renameAlertBinding, presenting: renamingTag) { tag in
            TextField("New label", text: $renameText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save") {
                commitRename(tag)
            }
            Button("Cancel", role: .cancel) {
                renamingTag = nil
            }
        } message: { tag in
            Text("The new label is applied to every image carrying “\(tag)” in every session.")
        }
        .alert("Delete tag?", isPresented: deleteAlertBinding, presenting: tagToDelete) { item in
            Button("Delete", role: .destructive) {
                commitDelete(item.tag)
            }
            Button("Cancel", role: .cancel) {
                tagToDelete = nil
            }
        } message: { item in
            Text("“\(item.tag)” is removed from \(item.count) \(item.count == 1 ? "image" : "images") across every session.")
        }
        .task {
            await tagColors.loadIfNeeded()
            await load()
        }
    }

    private func shareTags() {
        let shown = filteredGroups
        guard !shown.isEmpty else { return }
        var lines: [String] = ["Image Crawler — all tags", ""]
        for group in shown {
            lines.append("\(group.tag) — \(group.totalImages) \(group.totalImages == 1 ? "image" : "images") · \(group.sessions.count) \(group.sessions.count == 1 ? "session" : "sessions")")
            for entry in group.sessions {
                lines.append("  \(entry.summary.name): \(entry.count)")
            }
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("all-tags.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private var noMatchText: String {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let label = colorFilterLabel {
            if trimmed.isEmpty {
                return "No \(label) tags here yet."
            }
            return "No \(label) tag matches “\(trimmed)”."
        }
        if starredOnly {
            if trimmed.isEmpty {
                return "No starred tags here yet. Star a tag from the Tag manager to list it first."
            }
            return "No starred tag matches “\(trimmed)”."
        }
        if !trimmed.isEmpty {
            return "No tag matches “\(trimmed)”."
        }
        return "No tags were found in this session."
    }

    private var colorFilterLabel: String? {
        switch colorFilter {
        case .all: return nil
        case .defaultColor: return "default colour"
        case .color(let color): return color.label.lowercased()
        }
    }

    private var activeFilterChips: some View {
        HStack(spacing: 8) {
            if starredOnly {
                starredFilterChip
            }
            if colorFilter != .all {
                colorFilterChip
            }
            Spacer(minLength: 0)
        }
    }

    private var starredFilterChip: some View {
        Button {
            starredOnly = false
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.caption2)
                Text("Starred tags")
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
        .accessibilityLabel("Remove Starred tags filter")
    }

    private var colorFilterChip: some View {
        let tint: Color
        let title: String
        switch colorFilter {
        case .all:
            tint = accent
            title = "All colours"
        case .defaultColor:
            tint = accent
            title = "Default colour"
        case .color(let color):
            tint = color.color
            title = "\(color.label) tags"
        }
        return Button {
            colorFilter = .all
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "paintpalette.fill")
                    .font(.caption2)
                Text(title)
                    .font(.footnote.weight(.medium))
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(tint.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(title) filter")
    }

    private var sessionPicker: some View {
        Menu {
            Button("All sessions") {
                selectedSessionID = nil
            }
            ForEach(sessions) { session in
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

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tag")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No tags yet")
                .font(.headline)
            Text("Tags added to images in any session are gathered here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search tags", text: $searchText)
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

    private func tagCard(_ group: GlobalTagGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Menu {
                    ForEach(TagColor.allCases) { option in
                        Button {
                            setColor(option, for: group)
                        } label: {
                            Label(option.label, systemImage: tagColors.color(for: group.tag) == option ? "checkmark.circle.fill" : "circle.fill")
                        }
                    }
                    Divider()
                    Button {
                        setColor(nil, for: group)
                    } label: {
                        Label("Default colour", systemImage: "arrow.uturn.backward")
                    }
                } label: {
                    Circle()
                        .fill(tagColors.color(for: group.tag)?.color ?? accent)
                        .frame(width: 12, height: 12)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Colour for \(group.tag)")
                NavigationLink {
                    TagImagesView(tag: group.tag)
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(group.tag)
                            .font(.headline)
                            .lineLimit(1)
                        if starredTags.isStarred(group.tag) {
                            Image(systemName: "star.fill")
                                .font(.caption)
                                .foregroundStyle(.yellow)
                                .accessibilityLabel("Starred")
                        }
                        Spacer(minLength: 8)
                        Text("\(group.totalImages) \(group.totalImages == 1 ? "image" : "images") · \(byteText(group.totalStorageBytes)) · \(group.sessions.count) \(group.sessions.count == 1 ? "session" : "sessions")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View images tagged \(group.tag)")
            }
            ForEach(group.sessions) { entry in
                if entry.id != group.sessions.first?.id {
                    Divider()
                }
                NavigationLink(value: entry.summary) {
                    HStack(spacing: 8) {
                        Text(entry.summary.name)
                            .font(.subheadline)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text("\(entry.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func setColor(_ color: TagColor?, for group: GlobalTagGroup) {
        let ids = group.sessions.map { $0.summary.id }
        guard !ids.isEmpty else { return }
        Task { @MainActor in
            await tagColors.setColor(color, for: group.tag, sessionIDs: ids)
            if let color {
                showNotice("Coloured “\(group.tag)” \(color.label.lowercased())")
            } else {
                showNotice("Default colour for “\(group.tag)”")
            }
        }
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

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(get: { renamingTag != nil }, set: { if !$0 { renamingTag = nil } })
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(get: { tagToDelete != nil }, set: { if !$0 { tagToDelete = nil } })
    }

    private func startDelete(_ group: GlobalTagGroup) {
        tagToDelete = PendingTagDelete(tag: group.tag, count: group.totalImages)
    }

    private func commitDelete(_ tag: String) {
        tagToDelete = nil
        guard !tag.isEmpty, !isDeletingTag else { return }
        isDeletingTag = true
        Task { @MainActor in
            for summary in sessions {
                let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                _ = await database.deleteTag(tag)
                await database.close()
            }
            isDeletingTag = false
            await load()
        }
    }

    private func startRename(_ tag: String) {
        renameText = tag
        renamingTag = tag
    }

    private func commitRename(_ tag: String) {
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        renamingTag = nil
        guard !newName.isEmpty, newName != tag, !isRenaming else { return }
        isRenaming = true
        Task { @MainActor in
            for summary in sessions {
                let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                _ = await database.renameTag(tag, to: newName)
                await database.close()
            }
            isRenaming = false
            await load()
        }
    }

    private func copySummary() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        let lines = listed.map { group -> String in
            let sessionCount = group.sessions.count
            let imageCount = group.totalImages
            let sessionLabel = sessionCount == 1 ? "1 session" : "\(sessionCount) sessions"
            let imageLabel = imageCount == 1 ? "1 image" : "\(imageCount) images"
            return "\(group.tag) · \(sessionLabel) · \(imageLabel)"
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        let message = listed.count == 1 ? "Copied 1 tag" : "Copied \(listed.count) tags"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func exportCSV() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        var rows: [[String]] = [["Tag", "Sessions", "Images"]]
        for group in listed {
            rows.append([group.tag, "\(group.sessions.count)", "\(group.totalImages)"])
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("all-tags.csv")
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

    private func copyTag(_ tag: String) {
        guard !tag.isEmpty else { return }
        UIPasteboard.general.string = tag
        let message = "Tag copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func load() async {
        AppLog.log("Loading All tags")
        let summaries = await SessionStore.list()
        sessions = summaries
        var byTag: [String: [GlobalTagSession]] = [:]
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let counts = await database.tagCounts()
            let storageByTag = await database.tagStorageBytes()
            await database.close()
            for entry in counts where entry.count > 0 {
                byTag[entry.tag, default: []].append(GlobalTagSession(summary: summary, count: entry.count, storageBytes: storageByTag[entry.tag] ?? 0))
            }
        }
        let found = byTag.map { tag, sessions in
            GlobalTagGroup(
                tag: tag,
                sessions: sessions.sorted { lhs, rhs in
                    if lhs.count != rhs.count { return lhs.count > rhs.count }
                    return lhs.summary.name.localizedCaseInsensitiveCompare(rhs.summary.name) == .orderedAscending
                }
            )
        }
        groups = found.sorted { lhs, rhs in
            if lhs.totalImages != rhs.totalImages { return lhs.totalImages > rhs.totalImages }
            return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
        }
        if let selectedSessionID, !summaries.contains(where: { $0.id == selectedSessionID }) {
            self.selectedSessionID = nil
        }
        isLoading = false
        AppLog.log("All tags loaded: \(groups.count) tags across \(summaries.count) sessions")
    }
}
