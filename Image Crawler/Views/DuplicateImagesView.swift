//
//  DuplicateImagesView.swift
//  Image Crawler
//
//  Images with the same content hash found in more than one saved session.
//

import SwiftUI
import UIKit

struct DuplicateCopy: Identifiable {
    let sessionID: String
    let sessionName: String
    let record: ImageRecord

    var id: String { "\(sessionID)-\(record.id)" }
}

struct DuplicateGroup: Identifiable {
    let hash: String
    let copies: [DuplicateCopy]

    var id: String { hash }

    var width: Int { copies.first?.record.width ?? 0 }
    var height: Int { copies.first?.record.height ?? 0 }
    var largestByteSize: Int { copies.map { $0.record.byteSize }.max() ?? 0 }
    var duplicatedByteSize: Int {
        guard copies.count > 1 else { return 0 }
        let total = copies.reduce(0) { $0 + $1.record.byteSize }
        return max(0, total - largestByteSize)
    }
    var newestCreatedAt: Double { copies.map { $0.record.createdAt }.max() ?? 0 }
}

enum DuplicateSort: String, CaseIterable, Identifiable {
    case mostCopies = "Most copies"
    case largestFile = "Largest file"
    case largestDuplicated = "Largest duplicated storage"
    case newest = "Newest"

    var id: String { rawValue }
}

struct DuplicateImagesView: View {
    @Environment(\.appAccentColor) private var accent
    @State private var allGroups: [DuplicateGroup] = []
    @State private var crossSessionGroups: [DuplicateGroup] = []
    @State private var includeSameSession = false
    @State private var showingTrimSheet = false
    @State private var sessions: [SessionSummary] = []
    @State private var isLoading = true
    @State private var viewerRequest: ViewerRequest?
    @State private var searchText = ""
    @State private var selectedSessionID: String?
    @State private var sort: DuplicateSort = .mostCopies
    @State private var copiedNotice: String?
    @State private var sharePayload: SharePayload?
    @State private var deleteTarget: DuplicateCopy?
    @State private var keepLargestTarget: DuplicateGroup?
    @State private var isPruning = false
    @State private var openSessionSummary: SessionSummary?
    @State private var workingCopyID: String?

    let initialSessionID: String?

    init(initialSessionID: String? = nil) {
        self.initialSessionID = initialSessionID
        _selectedSessionID = State(initialValue: initialSessionID)
        _includeSameSession = State(initialValue: initialSessionID != nil)
    }

    private var deleteDialogBinding: Binding<Bool> {
        Binding(
            get: { deleteTarget != nil },
            set: { isOn in
                if !isOn { deleteTarget = nil }
            }
        )
    }

    private var keepDialogBinding: Binding<Bool> {
        Binding(
            get: { keepLargestTarget != nil },
            set: { isOn in
                if !isOn { keepLargestTarget = nil }
            }
        )
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var groups: [DuplicateGroup] {
        includeSameSession ? allGroups : crossSessionGroups
    }

    private var selectedSessionName: String? {
        guard let selectedSessionID else { return nil }
        return sessions.first { $0.id == selectedSessionID }?.name
    }

    private var filteredGroups: [DuplicateGroup] {
        let scoped: [DuplicateGroup]
        if let selectedSessionID {
            scoped = groups.filter { group in
                group.copies.contains { $0.sessionID == selectedSessionID }
            }
        } else {
            scoped = groups
        }
        let matched: [DuplicateGroup]
        if query.isEmpty {
            matched = scoped
        } else {
            matched = scoped.filter { group in
                group.copies.contains { copy in
                    copy.record.url.lowercased().contains(query)
                        || copy.record.sourcePage.lowercased().contains(query)
                        || copy.sessionName.lowercased().contains(query)
                }
            }
        }
        return sorted(matched)
    }

    private func sorted(_ items: [DuplicateGroup]) -> [DuplicateGroup] {
        switch sort {
        case .mostCopies:
            return items.sorted { lhs, rhs in
                if lhs.copies.count != rhs.copies.count { return lhs.copies.count > rhs.copies.count }
                if lhs.width != rhs.width { return lhs.width > rhs.width }
                return lhs.hash < rhs.hash
            }
        case .largestFile:
            return items.sorted { lhs, rhs in
                if lhs.largestByteSize != rhs.largestByteSize { return lhs.largestByteSize > rhs.largestByteSize }
                if lhs.copies.count != rhs.copies.count { return lhs.copies.count > rhs.copies.count }
                return lhs.hash < rhs.hash
            }
        case .largestDuplicated:
            return items.sorted { lhs, rhs in
                if lhs.duplicatedByteSize != rhs.duplicatedByteSize { return lhs.duplicatedByteSize > rhs.duplicatedByteSize }
                if lhs.copies.count != rhs.copies.count { return lhs.copies.count > rhs.copies.count }
                return lhs.hash < rhs.hash
            }
        case .newest:
            return items.sorted { lhs, rhs in
                if lhs.newestCreatedAt != rhs.newestCreatedAt { return lhs.newestCreatedAt > rhs.newestCreatedAt }
                if lhs.copies.count != rhs.copies.count { return lhs.copies.count > rhs.copies.count }
                return lhs.hash < rhs.hash
            }
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if groups.isEmpty {
                ContentUnavailableView {
                    Label("No duplicates", systemImage: "square.on.square")
                } description: {
                    Text("When the same image is saved in more than one session, it shows up here.")
                }
            } else {
                VStack(spacing: 0) {
                    sessionPicker
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                    HStack(spacing: 12) {
                        Text("Also show duplicates within one session")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Toggle("Also show duplicates within one session", isOn: $includeSameSession)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    if filteredGroups.isEmpty {
                        VStack(spacing: 12) {
                            Text(noMatchText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            if !searchText.isEmpty {
                                Button("Clear search") {
                                    searchText = ""
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            if selectedSessionID != nil {
                                if searchText.isEmpty {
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
                                headerCard
                                ForEach(filteredGroups) { group in
                                    groupCard(group)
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
            }
        }
        .navigationTitle("Duplicate images")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search duplicates")
        .toolbar {
            if !groups.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(DuplicateSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort duplicates")
                }
                if !filteredGroups.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                copyDuplicatesSummary()
                            } label: {
                                Label("Copy summary", systemImage: "doc.on.doc")
                            }
                            Button {
                                exportDuplicatesCSV()
                            } label: {
                                Label("Export CSV", systemImage: "tablecells")
                            }
                            Button {
                                showingTrimSheet = true
                            } label: {
                                Label("Trim small images", systemImage: "scissors")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("More actions")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            shareDuplicates()
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share duplicates")
                    }
                }
            }
        }
        .sheet(isPresented: $showingTrimSheet) {
            TrimSmallImagesSheet(sources: trimSources) { results in
                trimImages(results)
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .task { await load() }
        .sheet(item: $viewerRequest) { request in
            ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
        }
        .navigationDestination(item: $openSessionSummary) { summary in
            SessionDetailView(summary: summary)
        }
        .confirmationDialog(
            "Delete this copy?",
            isPresented: deleteDialogBinding,
            titleVisibility: .visible,
            presenting: deleteTarget
        ) { copy in
            Button("Delete", role: .destructive) {
                delete(copy)
            }
            Button("Cancel", role: .cancel) {}
        } message: { copy in
            Text("It is removed from “\(copy.sessionName)” and kept in that session's Recently deleted list.")
        }
        .confirmationDialog(
            "Keep only the largest copy?",
            isPresented: keepDialogBinding,
            titleVisibility: .visible,
            presenting: keepLargestTarget
        ) { group in
            let removedCount = max(group.copies.count - 1, 0)
            Button("Remove \(removedCount) \(removedCount == 1 ? "copy" : "copies")", role: .destructive) {
                keepLargest(group)
            }
            Button("Cancel", role: .cancel) {}
        } message: { group in
            let removedCount = max(group.copies.count - 1, 0)
            Text("\(removedCount) \(removedCount == 1 ? "copy is" : "copies are") removed from \(removedCount == 1 ? "its session" : "their sessions") and kept in each session's Recently deleted list.")
        }
    }

    private var noMatchText: String {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if let name = selectedSessionName {
                return "No duplicate image matches “\(trimmed)” in “\(name)”."
            }
            return "No duplicate image matches “\(trimmed)”."
        }
        if let name = selectedSessionName {
            return "No duplicate image includes a copy from “\(name)”."
        }
        return ""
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

    private var totalDuplicatedBytes: Int {
        groups.reduce(0) { $0 + $1.duplicatedByteSize }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Duplicated storage")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(byteText(totalDuplicatedBytes))
                .font(.system(size: 34, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(groups.count) duplicate \(groups.count == 1 ? "group" : "groups")")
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

    private func duplicatedBytesText(_ bytes: Int) -> String {
        if bytes <= 0 { return "No duplicated storage" }
        let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        return "\(size) duplicated"
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private var trimSources: [TrimSource] {
        var sessionNames: [String: String] = [:]
        var recordsBySession: [String: [Int64: ImageRecord]] = [:]
        for group in filteredGroups {
            for copy in group.copies {
                sessionNames[copy.sessionID] = copy.sessionName
                recordsBySession[copy.sessionID, default: [:]][copy.record.id] = copy.record
            }
        }
        return recordsBySession.map { sessionID, records in
            TrimSource(
                id: sessionID,
                name: sessionNames[sessionID] ?? "Session",
                records: records.values.sorted { $0.id < $1.id }
            )
        }
    }

    private func trimImages(_ results: [(sessionID: String, ids: [Int64])]) {
        let total = results.reduce(0) { $0 + $1.ids.count }
        guard total > 0 else { return }
        Task { @MainActor in
            var moved = 0
            for result in results {
                let databaseURL = SessionStore.directory(for: result.sessionID).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                moved += await database.deleteImages(ids: result.ids)
                await database.close()
            }
            await load()
            showNotice(moved > 0 ? "Moved \(moved) \(moved == 1 ? "image" : "images") to recently deleted" : "Nothing was trimmed")
        }
    }

    private func copyDuplicatesSummary() {
        let shown = filteredGroups
        guard !shown.isEmpty else { return }
        var lines: [String] = ["Image Crawler — duplicate images", ""]
        for (index, group) in shown.enumerated() {
            let copiesLabel = group.copies.count == 1 ? "1 copy" : "\(group.copies.count) copies"
            lines.append("Group \(index + 1) — \(copiesLabel) · \(group.width) × \(group.height) px · \(byteText(group.duplicatedByteSize)) duplicated")
            for copy in group.copies {
                lines.append("  \(copy.sessionName) · \(copy.record.width) × \(copy.record.height) · \(byteText(copy.record.byteSize)) · \(copy.record.url)")
            }
            lines.append("")
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        showNotice("Duplicates copied")
    }

    private func exportDuplicatesCSV() {
        let shown = filteredGroups
        guard !shown.isEmpty else { return }
        var rows: [[String]] = [["Session", "Width", "Height", "File size bytes", "URL"]]
        for group in shown {
            for copy in group.copies {
                rows.append([
                    copy.sessionName,
                    "\(copy.record.width)",
                    "\(copy.record.height)",
                    "\(copy.record.byteSize)",
                    copy.record.url
                ])
            }
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("duplicate-images.csv")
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

    private func shareDuplicates() {
        let shown = filteredGroups
        guard !shown.isEmpty else { return }
        var lines: [String] = ["Image Crawler — duplicate images", ""]
        for (index, group) in shown.enumerated() {
            let copiesLabel = group.copies.count == 1 ? "1 copy" : "\(group.copies.count) copies"
            lines.append("Group \(index + 1) — \(copiesLabel) · \(group.width) × \(group.height) px · \(byteText(group.duplicatedByteSize)) duplicated")
            for copy in group.copies {
                lines.append("  \(copy.sessionName) · \(copy.record.width) × \(copy.record.height) · \(byteText(copy.record.byteSize)) · \(copy.record.url)")
            }
            lines.append("")
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("duplicate-images.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func groupCard(_ group: DuplicateGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(group.width) × \(group.height) px")
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                    Text(duplicatedBytesText(group.duplicatedByteSize))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                Text("\(group.copies.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.15), in: Capsule())
            }
            ForEach(Array(group.copies.enumerated()), id: \.element.id) { index, copy in
                if index > 0 {
                    Divider()
                }
                Button {
                    open(copy, in: group)
                } label: {
                    copyRow(copy)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        openSession(copy)
                    } label: {
                        Label("Open session", systemImage: "folder")
                    }
                    Button(role: .destructive) {
                        deleteTarget = copy
                    } label: {
                        Label("Delete from \(copy.sessionName)", systemImage: "trash")
                    }
                }
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if group.copies.count > 1 {
                    Button {
                        keepLargestTarget = group
                    } label: {
                        Label("Keep largest", systemImage: "scissors")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isPruning || workingCopyID != nil)
                }
                Button {
                    copyLinks(group)
                } label: {
                    Label("Copy links", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func copyRow(_ copy: DuplicateCopy) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
                if let image = UIImage(data: copy.record.thumbData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(copy.record.width) × \(copy.record.height)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Text(byteText(copy.record.byteSize))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(copy.sessionName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func delete(_ copy: DuplicateCopy) {
        guard workingCopyID == nil else { return }
        workingCopyID = copy.id
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: copy.sessionID).appendingPathComponent(SessionStore.databaseFileName)
            if let database = try? SessionDatabase(fileURL: databaseURL) {
                _ = await database.deleteImages(ids: [copy.record.id])
                await database.close()
            }
            await load()
            workingCopyID = nil
            showNotice("Removed from \(copy.sessionName)")
        }
    }

    private func keepLargest(_ group: DuplicateGroup) {
        keepLargestTarget = nil
        guard !isPruning, let keeper = group.copies.max(by: { $0.record.byteSize < $1.record.byteSize }) else { return }
        let removed = group.copies.filter { $0.id != keeper.id }
        guard !removed.isEmpty else { return }
        isPruning = true
        Task { @MainActor in
            var idsBySession: [String: [Int64]] = [:]
            for copy in removed {
                idsBySession[copy.sessionID, default: []].append(copy.record.id)
            }
            for (sessionID, ids) in idsBySession {
                let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
                if let database = try? SessionDatabase(fileURL: databaseURL) {
                    _ = await database.deleteImages(ids: ids)
                    await database.close()
                }
            }
            isPruning = false
            await load()
            showNotice(removed.count == 1 ? "Removed 1 copy" : "Removed \(removed.count) copies")
        }
    }

    private func copyLinks(_ group: DuplicateGroup) {
        let links = group.copies.map { $0.record.url }
        guard !links.isEmpty else { return }
        UIPasteboard.general.string = links.joined(separator: "\n")
        showNotice("Copied \(links.count) \(links.count == 1 ? "link" : "links")")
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

    private func openSession(_ copy: DuplicateCopy) {
        guard let summary = sessions.first(where: { $0.id == copy.sessionID }) else { return }
        openSessionSummary = summary
    }

    private func open(_ copy: DuplicateCopy, in group: DuplicateGroup) {
        let databaseURL = SessionStore.directory(for: copy.sessionID).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        let records = group.copies
            .filter { $0.sessionID == copy.sessionID }
            .map { $0.record }
        viewerRequest = ViewerRequest(records: records.isEmpty ? [copy.record] : records, initialID: copy.record.id, database: database)
    }

    private func load() async {
        let summaries = await SessionStore.list()
        sessions = summaries
        if let selectedSessionID, !summaries.contains(where: { $0.id == selectedSessionID }) {
            self.selectedSessionID = nil
        }
        var byHash: [String: [DuplicateCopy]] = [:]
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let hashed = await database.hashedImages()
            await database.close()
            for item in hashed {
                byHash[item.hash, default: []].append(
                    DuplicateCopy(sessionID: summary.id, sessionName: summary.name, record: item.record)
                )
            }
        }
        let found = byHash.compactMap { hash, copies -> DuplicateGroup? in
            guard copies.count > 1 else { return nil }
            return DuplicateGroup(hash: hash, copies: copies)
        }
        let sortedGroups = found.sorted { lhs, rhs in
            if lhs.copies.count != rhs.copies.count { return lhs.copies.count > rhs.copies.count }
            if lhs.width != rhs.width { return lhs.width > rhs.width }
            return lhs.hash < rhs.hash
        }
        allGroups = sortedGroups
        crossSessionGroups = sortedGroups.filter { group in
            Set(group.copies.map { $0.sessionID }).count > 1
        }
        isLoading = false
    }
}
