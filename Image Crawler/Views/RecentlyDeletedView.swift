//
//  RecentlyDeletedView.swift
//  Image Crawler
//
//  Images deleted from a session, kept so they can be restored.
//

import SwiftUI
import UIKit

struct RecentlyDeletedView: View {
    enum DeletedSort: String, CaseIterable, Identifiable {
        case newest = "Newest deleted"
        case oldest = "Oldest deleted"
        case largest = "Largest file"

        var id: String { rawValue }
    }

    let database: SessionDatabase
    let onRestored: () -> Void

    @State private var records: [DeletedImageRecord] = []
    @State private var isLoading = true
    @State private var workingID: Int64?
    @State private var isRestoringAll = false
    @State private var searchText = ""
    @State private var sort: DeletedSort = .newest
    @State private var showRestoreAllConfirmation = false
    @State private var removeTarget: DeletedImageRecord?
    @State private var isExportingArchive = false
    @State private var archiveError: String?
    @State private var sharePayload: SharePayload?

    private var removeDialogBinding: Binding<Bool> {
        Binding(
            get: { removeTarget != nil },
            set: { showing in if !showing { removeTarget = nil } }
        )
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredRecords: [DeletedImageRecord] {
        let matches: [DeletedImageRecord]
        if query.isEmpty {
            matches = records
        } else {
            matches = records.filter { record in
                record.url.lowercased().contains(query) || record.sourcePage.lowercased().contains(query)
            }
        }
        switch sort {
        case .newest:
            return matches.sorted { lhs, rhs in
                if lhs.deletedAt != rhs.deletedAt { return lhs.deletedAt > rhs.deletedAt }
                return lhs.id > rhs.id
            }
        case .oldest:
            return matches.sorted { lhs, rhs in
                if lhs.deletedAt != rhs.deletedAt { return lhs.deletedAt < rhs.deletedAt }
                return lhs.id < rhs.id
            }
        case .largest:
            return matches.sorted { lhs, rhs in
                if lhs.byteSize != rhs.byteSize { return lhs.byteSize > rhs.byteSize }
                return lhs.deletedAt > rhs.deletedAt
            }
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if records.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    if filteredRecords.isEmpty {
                        VStack(spacing: 12) {
                            Text("No deleted image matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            Button("Clear search") {
                                searchText = ""
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 32)
                        Spacer(minLength: 0)
                    } else {
                        List {
                            ForEach(filteredRecords) { record in
                                row(record)
                            }
                        }
                        .listStyle(.insetGrouped)
                        .scrollContentBackground(.hidden)
                    }
                }
            }
            if isExportingArchive {
                packingOverlay
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isExportingArchive)
        .navigationTitle("Recently deleted")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !records.isEmpty {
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
                    Button {
                        exportArchive()
                    } label: {
                        Image(systemName: "doc.zipper")
                    }
                    .disabled(isExportingArchive)
                    .accessibilityLabel("Export archive")
                }
            }
            if !records.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Restore all") {
                        showRestoreAllConfirmation = true
                    }
                    .disabled(workingID != nil || isRestoringAll)
                }
            }
            if !filteredRecords.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear all") {
                        clearAll()
                    }
                }
            }
        }
        .confirmationDialog(
            "Restore all deleted images?",
            isPresented: $showRestoreAllConfirmation,
            titleVisibility: .visible
        ) {
            Button("Restore all") {
                restoreAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(restoreAllMessage)
        }
        .confirmationDialog(
            "Remove image for good?",
            isPresented: removeDialogBinding,
            titleVisibility: .visible,
            presenting: removeTarget
        ) { record in
            Button("Remove for good", role: .destructive) {
                removeForGood(record)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This image is removed from this session's deleted list and cannot be restored afterwards.")
        }
        .alert("Export archive", isPresented: Binding(
            get: { archiveError != nil },
            set: { isOn in
                if !isOn { archiveError = nil }
            }
        )) {
            Button("OK", role: .cancel) {
                archiveError = nil
            }
        } message: {
            Text(archiveError ?? "")
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .task { await load() }
    }

    private var packingOverlay: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text("Packing archive…")
                    .font(.footnote.weight(.medium))
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var restoreAllMessage: String {
        let count = records.count
        return count == 1
            ? "Restores 1 image back into this session's gallery."
            : "Restores \(count) images back into this session's gallery."
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search deleted images", text: $searchText)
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
            Image(systemName: "trash")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Nothing deleted")
                .font(.headline)
            Text("Images you delete from this session are kept here so you can restore them.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private func row(_ record: DeletedImageRecord) -> some View {
        HStack(spacing: 12) {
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
                restore(record)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(workingID != nil || isRestoringAll)
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button(role: .destructive) {
                removeTarget = record
            } label: {
                Label("Remove for good", systemImage: "trash.slash")
            }
        }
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

    private func load() async {
        records = await database.deletedImages()
        isLoading = false
    }

    private func restore(_ record: DeletedImageRecord) {
        guard workingID == nil else { return }
        workingID = record.id
        Task { @MainActor in
            await database.restoreDeletedImage(id: record.id)
            records = await database.deletedImages()
            workingID = nil
            onRestored()
        }
    }

    private func restoreAll() {
        guard workingID == nil, !isRestoringAll else { return }
        let ids = records.map { $0.id }
        guard !ids.isEmpty else { return }
        isRestoringAll = true
        Task { @MainActor in
            for id in ids {
                await database.restoreDeletedImage(id: id)
            }
            records = await database.deletedImages()
            isRestoringAll = false
            searchText = ""
            onRestored()
        }
    }

    private func removeForGood(_ record: DeletedImageRecord) {
        guard workingID == nil else { return }
        workingID = record.id
        Task { @MainActor in
            await database.removeDeletedImage(id: record.id)
            records = await database.deletedImages()
            workingID = nil
            onRestored()
        }
    }

    private func clearAll() {
        guard workingID == nil else { return }
        Task { @MainActor in
            await database.clearDeletedImages()
            records = await database.deletedImages()
            onRestored()
        }
    }

    private func exportArchive() {
        let listed = filteredRecords
        guard !listed.isEmpty, !isExportingArchive else { return }
        let ids = listed.map { $0.id }
        isExportingArchive = true
        archiveError = nil
        Task { @MainActor in
            do {
                let name = (await database.meta("name")) ?? "Untitled crawl"
                let archiveURL = try await SessionArchiveExporter.exportDeletedImages(sessionName: name, database: database, imageIDs: ids)
                isExportingArchive = false
                sharePayload = SharePayload(urls: [archiveURL])
            } catch {
                isExportingArchive = false
                archiveError = error.localizedDescription
            }
        }
    }
}
