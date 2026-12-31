//
//  GlobalRecentlyDeletedView.swift
//  Image Crawler
//
//  Images deleted from any saved session, grouped by session.
//

import SwiftUI
import UIKit

struct GlobalDeletedGroup: Identifiable {
    let sessionID: String
    let sessionName: String
    let records: [DeletedImageRecord]

    var id: String { sessionID }
}

struct GlobalDeletedRow: Identifiable {
    let sessionID: String
    let record: DeletedImageRecord

    var id: String { "\(sessionID)-\(record.id)" }
}

struct GlobalRecentlyDeletedView: View {
    private enum DeletedSort: String, CaseIterable, Identifiable {
        case newest = "Newest deleted"
        case oldest = "Oldest deleted"
        case largest = "Largest file"

        var id: String { rawValue }
    }

    @State private var groups: [GlobalDeletedGroup] = []
    @State private var isLoading = true
    @State private var workingKey: String?
    @State private var confirmingClear = false
    @State private var confirmingRestoreAll = false
    @State private var restoreTarget: GlobalDeletedGroup?
    @State private var nameFilter = ""
    @State private var sort: DeletedSort = .newest
    @State private var copiedNotice: String?
    @State private var sharePayload: SharePayload?

    private var trimmedFilter: String {
        nameFilter.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredGroups: [GlobalDeletedGroup] {
        let needle = trimmedFilter
        guard !needle.isEmpty else {
            return groups.map {
                GlobalDeletedGroup(sessionID: $0.sessionID, sessionName: $0.sessionName, records: sortedRecords($0.records))
            }
        }
        return groups.compactMap { group in
            if group.sessionName.localizedCaseInsensitiveContains(needle) {
                return GlobalDeletedGroup(sessionID: group.sessionID, sessionName: group.sessionName, records: sortedRecords(group.records))
            }
            let matching = group.records.filter { record in
                record.url.localizedCaseInsensitiveContains(needle) || record.sourcePage.localizedCaseInsensitiveContains(needle)
            }
            guard !matching.isEmpty else { return nil }
            return GlobalDeletedGroup(sessionID: group.sessionID, sessionName: group.sessionName, records: sortedRecords(matching))
        }
    }

    private func sortedRecords(_ records: [DeletedImageRecord]) -> [DeletedImageRecord] {
        switch sort {
        case .newest:
            return records.sorted { lhs, rhs in
                if lhs.deletedAt != rhs.deletedAt { return lhs.deletedAt > rhs.deletedAt }
                return lhs.id > rhs.id
            }
        case .oldest:
            return records.sorted { lhs, rhs in
                if lhs.deletedAt != rhs.deletedAt { return lhs.deletedAt < rhs.deletedAt }
                return lhs.id < rhs.id
            }
        case .largest:
            return records.sorted { lhs, rhs in
                if lhs.byteSize != rhs.byteSize { return lhs.byteSize > rhs.byteSize }
                return lhs.deletedAt > rhs.deletedAt
            }
        }
    }

    private var restoreDialogBinding: Binding<Bool> {
        Binding(
            get: { restoreTarget != nil },
            set: { isOn in
                if !isOn { restoreTarget = nil }
            }
        )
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
                    filterField
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    if filteredGroups.isEmpty {
                        VStack(spacing: 12) {
                            Text("No session or deleted image matches “\(trimmedFilter)”.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            Button("Clear") {
                                nameFilter = ""
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 32)
                        Spacer(minLength: 0)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredGroups) { group in
                                    sessionCard(group)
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
        .navigationTitle("Recently deleted")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !groups.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(DeletedSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort deleted images")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Restore all") {
                        confirmingRestoreAll = true
                    }
                    .disabled(workingKey != nil)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear all") {
                        confirmingClear = true
                    }
                }
                if !filteredGroups.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            shareList()
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share deleted images")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            copyLinks()
                        } label: {
                            Label("Copy links", systemImage: "doc.on.doc")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Recently deleted actions")
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .confirmationDialog(
            "Restore all deleted images?",
            isPresented: $confirmingRestoreAll,
            titleVisibility: .visible
        ) {
            Button("Restore all") {
                restoreAllDeleted()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(restoreAllDeletedMessage)
        }
        .confirmationDialog(
            "Clear all deleted images?",
            isPresented: $confirmingClear,
            titleVisibility: .visible
        ) {
            Button("Clear all", role: .destructive) {
                clearAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every deleted image from every session will be removed for good.")
        }
        .confirmationDialog(
            "Restore all deleted images?",
            isPresented: restoreDialogBinding,
            titleVisibility: .visible,
            presenting: restoreTarget
        ) { group in
            Button("Restore all") {
                restoreAll(group)
            }
            Button("Cancel", role: .cancel) {}
        } message: { group in
            let count = group.records.count
            Text(count == 1
                 ? "Restores 1 image back into “\(group.sessionName)”."
                 : "Restores \(count) images back into “\(group.sessionName)”.")
        }
        .task { await load() }
    }

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search sessions or deleted images", text: $nameFilter)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !nameFilter.isEmpty {
                Button {
                    nameFilter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear filter")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Nothing deleted")
                .font(.headline)
            Text("Images you delete from any saved session are kept here so you can restore them.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private func sessionCard(_ group: GlobalDeletedGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.sessionName)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(group.records.count == 1 ? "1 deleted" : "\(group.records.count) deleted") · \(ByteCountFormatter.string(fromByteCount: Int64(group.records.reduce(0) { $0 + $1.byteSize }), countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                Button("Restore all") {
                    restoreTarget = group
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(workingKey != nil)
            }
            ForEach(group.records) { record in
                if record.id != group.records.first?.id {
                    Divider()
                }
                row(GlobalDeletedRow(sessionID: group.sessionID, record: record))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func row(_ row: GlobalDeletedRow) -> some View {
        let record = row.record
        return HStack(spacing: 12) {
            thumbnail(record)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(record.width) × \(record.height)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Text(ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Restore") {
                restore(row)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(workingKey != nil)
        }
        .padding(.vertical, 2)
    }

    private func thumbnail(_ record: DeletedImageRecord) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(.tertiarySystemFill))
            if let image = UIImage(data: record.thumbData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func database(for sessionID: String) -> SessionDatabase? {
        let url = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
        return try? SessionDatabase(fileURL: url)
    }

    private func load() async {
        let summaries = await SessionStore.list()
        var loaded: [GlobalDeletedGroup] = []
        for summary in summaries {
            guard let db = database(for: summary.id) else { continue }
            let deleted = await db.deletedImages()
            await db.close()
            guard !deleted.isEmpty else { continue }
            loaded.append(GlobalDeletedGroup(sessionID: summary.id, sessionName: summary.name, records: deleted))
        }
        groups = loaded
        isLoading = false
    }

    private func restore(_ row: GlobalDeletedRow) {
        guard workingKey == nil else { return }
        workingKey = row.id
        Task { @MainActor in
            if let db = database(for: row.sessionID) {
                await db.restoreDeletedImage(id: row.record.id)
                await db.close()
            }
            await load()
            workingKey = nil
        }
    }

    private func restoreAll(_ group: GlobalDeletedGroup) {
        guard workingKey == nil else { return }
        workingKey = "restore-all-\(group.sessionID)"
        Task { @MainActor in
            if let db = database(for: group.sessionID) {
                for record in group.records {
                    await db.restoreDeletedImage(id: record.id)
                }
                await db.close()
            }
            await load()
            workingKey = nil
        }
    }

    private var restoreAllDeletedMessage: String {
        let images = groups.reduce(0) { $0 + $1.records.count }
        let sessions = groups.count
        let imageText = images == 1 ? "1 image" : "\(images) images"
        let sessionText = sessions == 1 ? "1 session" : "\(sessions) sessions"
        return "Restores \(imageText) across \(sessionText) back into their galleries."
    }

    private func restoreAllDeleted() {
        guard workingKey == nil, !groups.isEmpty else { return }
        workingKey = "restore-everything"
        let targets = groups
        Task { @MainActor in
            for group in targets {
                guard let db = database(for: group.sessionID) else { continue }
                for record in group.records {
                    await db.restoreDeletedImage(id: record.id)
                }
                await db.close()
            }
            await load()
            workingKey = nil
        }
    }

    private func shareList() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        var lines: [String] = ["Image Crawler — recently deleted", ""]
        for group in listed {
            lines.append("[\(group.sessionName)]")
            for record in group.records {
                let size = ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file)
                lines.append("\(record.url)\t\(record.sourcePage)\t\(record.width)×\(record.height)\t\(size)")
            }
            lines.append("")
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("recently-deleted-list.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func copyLinks() {
        let urls = filteredGroups.flatMap { group in group.records.map { $0.url } }.filter { !$0.isEmpty }
        guard !urls.isEmpty else { return }
        UIPasteboard.general.string = urls.joined(separator: "\n")
        let message = urls.count == 1 ? "Copied 1 link" : "Copied \(urls.count) links"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func clearAll() {
        guard workingKey == nil else { return }
        workingKey = ""
        let sessionIDs = groups.map { $0.sessionID }
        Task { @MainActor in
            for sessionID in sessionIDs {
                guard let db = database(for: sessionID) else { continue }
                await db.clearDeletedImages()
                await db.close()
            }
            await load()
            workingKey = nil
        }
    }
}
