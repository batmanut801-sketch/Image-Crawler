//
//  TagManagerView.swift
//  Image Crawler
//
//  Every tag in the app with its image count and total size across all
//  sessions, where a tag can be renamed, merged into another tag or deleted
//  everywhere at once.
//

import SwiftUI

struct ManagedTagRow: Identifiable, Equatable {
    let tag: String
    let imageCount: Int
    let storageBytes: Int
    let sessionIDs: [String]

    var sessionCount: Int { sessionIDs.count }

    var id: String { tag }
}

enum TagManagerSort: String, CaseIterable, Identifiable {
    case mostUsed = "Most used"
    case mostSessions = "Most sessions"
    case largestStorage = "Largest storage"
    case name = "Name A–Z"

    var id: String { rawValue }
}

struct TagManagerView: View {
    private struct MergeCandidate {
        let source: ManagedTagRow
        let target: String
    }

    private enum TagColorFilter: Hashable {
        case all
        case defaultColor
        case color(TagColor)
    }

    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var tagColors = TagColorStore.shared
    @ObservedObject private var starredTags = StarredTagStore.shared

    var onTagsChanged: (() -> Void)? = nil

    @State private var rows: [ManagedTagRow] = []
    @State private var sessionIDs: [String] = []
    @State private var totalTaggedImages = 0
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var searchText = ""
    @State private var sort: TagManagerSort = .mostUsed
    @State private var starredOnly = false
    @State private var colorFilter: TagColorFilter = .all
    @State private var notice: String?

    @State private var renameTarget: ManagedTagRow?
    @State private var renameText = ""
    @State private var deleteTarget: ManagedTagRow?
    @State private var mergeSource: ManagedTagRow?
    @State private var mergeCandidate: MergeCandidate?
    @State private var confirmingMerge = false
    @State private var shareFile: SharePayload?
    @State private var compareBase: TagCompareBase?
    @State private var pendingCompare: TagCompareRequest?
    @State private var compareRequest: TagCompareRequest?

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var starredRows: [ManagedTagRow] {
        rows.filter { starredTags.isStarred($0.tag) }
    }

    private var filteredRows: [ManagedTagRow] {
        var base = starredOnly ? starredRows : rows
        switch colorFilter {
        case .all:
            break
        case .defaultColor:
            base = base.filter { tagColors.color(for: $0.tag) == nil }
        case .color(let color):
            base = base.filter { tagColors.color(for: $0.tag) == color }
        }
        let matched: [ManagedTagRow]
        if query.isEmpty {
            matched = base
        } else {
            matched = base.filter { $0.tag.lowercased().contains(query) }
        }
        return ordered(matched)
    }

    private func ordered(_ list: [ManagedTagRow]) -> [ManagedTagRow] {
        switch sort {
        case .mostUsed:
            return list.sorted { lhs, rhs in
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
            }
        case .mostSessions:
            return list.sorted { lhs, rhs in
                if lhs.sessionCount != rhs.sessionCount { return lhs.sessionCount > rhs.sessionCount }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
            }
        case .largestStorage:
            return list.sorted { lhs, rhs in
                if lhs.storageBytes != rhs.storageBytes { return lhs.storageBytes > rhs.storageBytes }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
            }
        case .name:
            return list.sorted { lhs, rhs in
                lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
            }
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if rows.isEmpty {
                ContentUnavailableView {
                    Label("No tags yet", systemImage: "tag")
                } description: {
                    Text("Tags added to images in any session are gathered here to rename, merge or delete.")
                }
            } else {
                tagList
            }
            if isWorking {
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
        .navigationTitle("Tag manager")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !rows.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            shareSummary()
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .disabled(filteredRows.isEmpty)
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
                    .accessibilityLabel("More actions")
                }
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
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filter tags")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(TagManagerSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort tags")
                }
            }
        }
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $compareBase, onDismiss: {
            if let pending = pendingCompare {
                pendingCompare = nil
                compareRequest = pending
            }
        }) { base in
            TagComparePicker(baseTag: base.tag, tags: tagOptions) { other in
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
        .alert("Rename tag", isPresented: renameBinding, presenting: renameTarget) { row in
            TextField("New label", text: $renameText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Rename") {
                commitRename(row)
            }
            Button("Cancel", role: .cancel) {
                renameTarget = nil
            }
        } message: { row in
            Text("The new label is applied to \(row.imageCount) \(row.imageCount == 1 ? "image" : "images") carrying “\(row.tag)” across \(row.sessionCount) \(row.sessionCount == 1 ? "session" : "sessions").")
        }
        .confirmationDialog(
            mergeTitle,
            isPresented: $confirmingMerge,
            titleVisibility: .visible,
            presenting: mergeCandidate
        ) { candidate in
            Button("Merge") {
                commitMerge(candidate)
            }
            Button("Cancel", role: .cancel) {
                mergeCandidate = nil
            }
        } message: { candidate in
            Text("\(candidate.source.imageCount) \(candidate.source.imageCount == 1 ? "image" : "images") carrying “\(candidate.source.tag)” will carry “\(candidate.target)” instead.")
        }
        .confirmationDialog(
            deleteTitle,
            isPresented: deleteBinding,
            titleVisibility: .visible,
            presenting: deleteTarget
        ) { row in
            Button("Delete", role: .destructive) {
                commitDelete(row)
            }
            Button("Cancel", role: .cancel) {
                deleteTarget = nil
            }
        } message: { row in
            Text("“\(row.tag)” is removed from \(row.imageCount) \(row.imageCount == 1 ? "image" : "images") across \(row.sessionCount) \(row.sessionCount == 1 ? "session" : "sessions").")
        }
        .sheet(item: $mergeSource, onDismiss: {
            if mergeCandidate != nil {
                confirmingMerge = true
            }
        }) { source in
            MergeTagPicker(sourceTag: source.tag, tags: rows) { target in
                mergeCandidate = MergeCandidate(source: source, target: target)
                mergeSource = nil
            }
        }
        .task {
            await tagColors.loadIfNeeded()
            await load()
        }
    }

    private var tagList: some View {
        List {
            Section {
                headerCard
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if starredOnly || colorFilter != .all {
                Section {
                    activeFilterChips
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            Section {
                if filteredRows.isEmpty {
                    VStack(spacing: 10) {
                        Text(emptyResultText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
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
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(filteredRows) { row in
                        NavigationLink {
                            TagImagesView(tag: row.tag)
                        } label: {
                            tagRow(row)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                Button {
                                    startRename(row)
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                .tint(accent)
                                Button {
                                    startMerge(row)
                                } label: {
                                    Label("Merge", systemImage: "arrow.triangle.merge")
                                }
                                .tint(.blue)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    deleteTarget = row
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .contextMenu {
                                Button {
                                    startRename(row)
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                Button {
                                    startMerge(row)
                                } label: {
                                    Label("Merge into…", systemImage: "arrow.triangle.merge")
                                }
                                Button {
                                    compareBase = TagCompareBase(tag: row.tag)
                                } label: {
                                    Label("Compare tags with…", systemImage: "square.split.2x1")
                                }
                                Button {
                                    starredTags.toggle(row.tag)
                                } label: {
                                    Label(
                                        starredTags.isStarred(row.tag) ? "Unstar tag" : "Star tag",
                                        systemImage: starredTags.isStarred(row.tag) ? "star.slash" : "star"
                                    )
                                }
                                Menu {
                                    ForEach(TagColor.allCases) { option in
                                        Button(option.label) {
                                            setColor(option, for: row)
                                        }
                                    }
                                    Button("Default colour") {
                                        setColor(nil, for: row)
                                    }
                                } label: {
                                    Label("Colour", systemImage: "paintpalette")
                                }
                                Button(role: .destructive) {
                                    deleteTarget = row
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search tags")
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

    private var colorFilterLabel: String? {
        switch colorFilter {
        case .all: return nil
        case .defaultColor: return "default colour"
        case .color(let color): return color.label.lowercased()
        }
    }

    private var emptyResultText: String {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let label = colorFilterLabel {
            if trimmed.isEmpty {
                return "No \(label) tags here yet."
            }
            return "No \(label) tag matches “\(trimmed)”."
        }
        if starredOnly {
            if trimmed.isEmpty {
                return "No starred tags yet. Star a tag from its menu to keep it here."
            }
            return "No starred tag matches “\(trimmed)”."
        }
        return "No tag matches “\(trimmed)”."
    }

    private var headerCard: some View {
        HStack(spacing: 16) {
            headerStat(title: "Tags", value: "\(rows.count)", systemImage: "tag")
            Divider()
                .frame(height: 34)
            headerStat(title: "Tagged images", value: "\(totalTaggedImages)", systemImage: "photo.on.rectangle")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func headerStat(title: String, value: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tagRow(_ row: ManagedTagRow) -> some View {
        let tagColor = tagColors.color(for: row.tag)?.color ?? accent
        return HStack(spacing: 12) {
            Menu {
                ForEach(TagColor.allCases) { option in
                    Button {
                        setColor(option, for: row)
                    } label: {
                        Label(option.label, systemImage: tagColors.color(for: row.tag) == option ? "checkmark.circle.fill" : "circle.fill")
                    }
                }
                Divider()
                Button {
                    setColor(nil, for: row)
                } label: {
                    Label("Default colour", systemImage: "arrow.uturn.backward")
                }
            } label: {
                Image(systemName: "tag")
                    .font(.footnote)
                    .foregroundStyle(tagColors.color(for: row.tag) == nil ? accent : Color.white)
                    .frame(width: 26, height: 26)
                    .background(tagColor, in: Circle())
            }
            .accessibilityLabel("Colour for \(row.tag)")
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(row.tag)
                        .font(.headline)
                        .lineLimit(1)
                    if starredTags.isStarred(row.tag) {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .accessibilityLabel("Starred")
                    }
                }
                Text(byteText(row.storageBytes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            Text("\(row.imageCount)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tagColor)
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(tagColor.opacity(0.14), in: Capsule())
                .accessibilityLabel("\(row.imageCount) \(row.imageCount == 1 ? "image" : "images")")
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

    private var workingOverlay: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text("Updating tags…")
                    .font(.footnote.weight(.medium))
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    private var renameBinding: Binding<Bool> {
        Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })
    }

    private var mergeTitle: String {
        guard let mergeCandidate else { return "Merge tag?" }
        return "Merge “\(mergeCandidate.source.tag)” into “\(mergeCandidate.target)”?"
    }

    private var deleteTitle: String {
        guard let deleteTarget else { return "Delete tag?" }
        return "Delete “\(deleteTarget.tag)”?"
    }

    private func startRename(_ row: ManagedTagRow) {
        renameText = row.tag
        renameTarget = row
    }

    private func startMerge(_ row: ManagedTagRow) {
        mergeSource = row
    }

    private func setColor(_ color: TagColor?, for row: ManagedTagRow) {
        Task { @MainActor in
            await tagColors.setColor(color, for: row.tag, sessionIDs: row.sessionIDs)
            if let color {
                showNotice("Coloured “\(row.tag)” \(color.label.lowercased())")
            } else {
                showNotice("Default colour for “\(row.tag)”")
            }
        }
    }

    private func applyAcrossSessions(_ operation: @escaping (SessionDatabase) async -> Int) async -> Int {
        var affected = 0
        for sessionID in sessionIDs {
            let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            affected += await operation(database)
            await database.close()
        }
        return affected
    }

    private func commitRename(_ row: ManagedTagRow) {
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        renameTarget = nil
        guard !newName.isEmpty, newName != row.tag, !isWorking else { return }
        isWorking = true
        let oldName = row.tag
        Task { @MainActor in
            _ = await applyAcrossSessions { database in
                await database.renameTag(oldName, to: newName)
            }
            isWorking = false
            showNotice("Renamed “\(oldName)” on \(row.imageCount) \(row.imageCount == 1 ? "image" : "images")")
            await load()
            onTagsChanged?()
        }
    }

    private func commitMerge(_ candidate: MergeCandidate) {
        guard !isWorking else { return }
        mergeCandidate = nil
        isWorking = true
        let sourceTag = candidate.source.tag
        let targetTag = candidate.target
        let count = candidate.source.imageCount
        Task { @MainActor in
            _ = await applyAcrossSessions { database in
                await database.renameTag(sourceTag, to: targetTag)
            }
            isWorking = false
            showNotice("Merged “\(sourceTag)” into “\(targetTag)” on \(count) \(count == 1 ? "image" : "images")")
            await load()
            onTagsChanged?()
        }
    }

    private func commitDelete(_ row: ManagedTagRow) {
        guard !isWorking else { return }
        deleteTarget = nil
        isWorking = true
        let tag = row.tag
        let count = row.imageCount
        Task { @MainActor in
            _ = await applyAcrossSessions { database in
                await database.deleteTag(tag)
            }
            isWorking = false
            showNotice("Deleted “\(tag)” from \(count) \(count == 1 ? "image" : "images")")
            await load()
            onTagsChanged?()
        }
    }

    private func showNotice(_ message: String) {
        notice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if notice == message {
                notice = nil
            }
        }
    }

    private var tagOptions: [(tag: String, count: Int)] {
        rows.map { (tag: $0.tag, count: $0.imageCount) }
    }

    private func copySummary() {
        let listed = filteredRows
        guard !listed.isEmpty else { return }
        let lines = listed.map { row in
            let imageLabel = row.imageCount == 1 ? "1 image" : "\(row.imageCount) images"
            return "\(row.tag) · \(imageLabel) · \(byteText(row.storageBytes))"
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        showNotice(listed.count == 1 ? "Copied 1 tag" : "Copied \(listed.count) tags")
    }

    private func shareSummary() {
        let listed = filteredRows
        guard !listed.isEmpty else { return }
        let lines = listed.map { row -> String in
            let imageLabel = row.imageCount == 1 ? "1 image" : "\(row.imageCount) images"
            let sessionLabel = row.sessionCount == 1 ? "1 session" : "\(row.sessionCount) sessions"
            return "\(row.tag) · \(imageLabel) · \(sessionLabel) · \(byteText(row.storageBytes))"
        }
        let text = lines.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("tags.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            showNotice("Could not write the file.")
        }
    }

    private func exportCSV() {
        let list = filteredRows
        guard !list.isEmpty else { return }
        var lines: [[String]] = [["Tag", "Images", "Sessions", "Storage bytes"]]
        for row in list {
            lines.append([row.tag, "\(row.imageCount)", "\(row.sessionCount)", "\(row.storageBytes)"])
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("tags.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            showNotice("Could not write the CSV.")
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    @MainActor
    private func load() async {
        let summaries = await SessionStore.list()
        sessionIDs = summaries.map { $0.id }
        var countsByTag: [String: Int] = [:]
        var bytesByTag: [String: Int] = [:]
        var sessionsByTag: [String: [String]] = [:]
        var taggedImages = 0
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let counts = await database.tagCounts()
            let storageByTag = await database.tagStorageBytes()
            let tagged = await database.taggedImageCount()
            await database.close()
            taggedImages += tagged
            for entry in counts where entry.count > 0 {
                countsByTag[entry.tag, default: 0] += entry.count
                bytesByTag[entry.tag, default: 0] += storageByTag[entry.tag] ?? 0
                sessionsByTag[entry.tag, default: []].append(summary.id)
            }
        }
        totalTaggedImages = taggedImages
        rows = countsByTag.map { tag, count in
            ManagedTagRow(
                tag: tag,
                imageCount: count,
                storageBytes: bytesByTag[tag] ?? 0,
                sessionIDs: sessionsByTag[tag] ?? []
            )
        }
        .sorted { lhs, rhs in
            if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
            return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
        }
        isLoading = false
    }
}

private struct MergeTagPicker: View {
    let sourceTag: String
    let tags: [ManagedTagRow]
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var options: [ManagedTagRow] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let others = tags.filter { $0.tag != sourceTag }
        guard !query.isEmpty else { return others }
        return others.filter { $0.tag.lowercased().contains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if options.isEmpty {
                        Text("No other tag matches.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(options) { option in
                            Button {
                                onPick(option.tag)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(option.tag)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text("\(option.imageCount)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Merge “\(sourceTag)” into")
                }
            }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search tags")
            .navigationTitle("Merge tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}
