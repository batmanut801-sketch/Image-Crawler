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

    private struct HostCount: Identifiable {
        let host: String
        let count: Int

        var id: String { host }
    }

    let database: SessionDatabase
    let onRestored: () -> Void

    @Environment(\.appAccentColor) private var accent

    @State private var records: [DeletedImageRecord] = []
    @State private var isLoading = true
    @State private var workingID: Int64?
    @State private var isRestoringAll = false
    @State private var searchText = ""
    @State private var sort: DeletedSort = .newest
    @State private var hostFilter: String?
    @State private var showRestoreAllConfirmation = false
    @State private var removeTarget: DeletedImageRecord?
    @State private var isExportingArchive = false
    @State private var archiveError: String?
    @State private var sharePayload: SharePayload?
    @State private var isSelecting = false
    @State private var selection: Set<Int64> = []
    @State private var isRestoringSelected = false
    @State private var confirmingRestoreSelected = false
    @State private var isRemovingSelected = false
    @State private var confirmingRemoveSelected = false
    @State private var copiedNotice: String?
    @State private var previewTarget: DeletedImageRecord?

    private var removeDialogBinding: Binding<Bool> {
        Binding(
            get: { removeTarget != nil },
            set: { showing in if !showing { removeTarget = nil } }
        )
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var hostCounts: [HostCount] {
        var counts: [String: Int] = [:]
        for record in records {
            guard let host = RecentlyDeletedView.host(of: record.url) else { continue }
            counts[host, default: 0] += 1
        }
        return counts
            .map { HostCount(host: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.host < $1.host }
    }

    private static func host(of urlString: String) -> String? {
        guard let host = URL(string: urlString)?.host?.lowercased(), !host.isEmpty else { return nil }
        return host
    }

    private func pruneHostFilter() {
        if let hostFilter, !hostCounts.contains(where: { $0.host == hostFilter }) {
            self.hostFilter = nil
        }
    }

    private var filteredRecords: [DeletedImageRecord] {
        var matches = records
        if let hostFilter {
            matches = matches.filter { record in
                RecentlyDeletedView.host(of: record.url) == hostFilter
            }
        }
        if !query.isEmpty {
            matches = matches.filter { record in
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
                    if !hostCounts.isEmpty {
                        hostFilterBar
                    }
                    if filteredRecords.isEmpty {
                        VStack(spacing: 12) {
                            Text(noMatchMessage)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            Button(hostFilter == nil ? "Clear search" : "Clear filters") {
                                searchText = ""
                                hostFilter = nil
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
        .overlay(alignment: .bottom) {
            copiedNoticeOverlay
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting && !records.isEmpty {
                selectionBar
            }
        }
        .navigationTitle("Recently deleted")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !records.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isSelecting ? "Done" : "Select") {
                        toggleSelecting()
                    }
                    .disabled(isRestoringAll || isRestoringSelected || isRemovingSelected)
                }
            }
            if !records.isEmpty && !isSelecting {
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
            if !records.isEmpty && !isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Restore all") {
                        showRestoreAllConfirmation = true
                    }
                    .disabled(workingID != nil || isRestoringAll)
                }
            }
            if !filteredRecords.isEmpty && !isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareList()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share deleted images")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            copyListedLinks()
                        } label: {
                            Label("Copy links", systemImage: "doc.on.doc")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More actions")
                }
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
            restoreSelectedTitle,
            isPresented: $confirmingRestoreSelected,
            titleVisibility: .visible
        ) {
            Button("Restore selected") {
                restoreSelected()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(restoreSelectedMessage)
        }
        .confirmationDialog(
            removeSelectedTitle,
            isPresented: $confirmingRemoveSelected,
            titleVisibility: .visible
        ) {
            Button("Remove for good", role: .destructive) {
                removeSelected()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removeSelectedMessage)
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
        .fullScreenCover(item: $previewTarget) { record in
            DeletedImagePreview(record: record, database: database)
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

    private var noMatchMessage: String {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hostFilter {
            if trimmed.isEmpty {
                return "No deleted image came from \(hostFilter)."
            }
            return "No deleted image from \(hostFilter) matches “\(trimmed)”."
        }
        return "No deleted image matches “\(trimmed)”."
    }

    private var hostFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    hostFilter = nil
                } label: {
                    hostChip("All hosts", isSelected: hostFilter == nil)
                }
                .buttonStyle(.plain)
                ForEach(hostCounts) { item in
                    Button {
                        hostFilter = item.host
                    } label: {
                        hostChip("\(item.host) (\(item.count))", isSelected: hostFilter == item.host)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func hostChip(_ text: String, isSelected: Bool) -> some View {
        Text(text)
            .font(.footnote.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(isSelected ? accent : Color(.tertiarySystemFill))
            )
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
            HStack(spacing: 12) {
                if isSelecting {
                    selectionCircle(isOn: selection.contains(record.id))
                }
                Button {
                    if isSelecting {
                        toggleSelection(record.id)
                    } else {
                        previewTarget = record
                    }
                } label: {
                    thumbnail(record)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Preview image")
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(record.width) × \(record.height)")
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard isSelecting else { return }
                toggleSelection(record.id)
            }
            Button("Restore") {
                restore(record)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(workingID != nil || isRestoringAll || isRestoringSelected || isRemovingSelected)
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

    private func selectionCircle(isOn: Bool) -> some View {
        ZStack {
            if isOn {
                Circle()
                    .fill(accent)
                    .frame(width: 24, height: 24)
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            } else {
                Circle()
                    .strokeBorder(Color.secondary, lineWidth: 2)
                    .frame(width: 22, height: 22)
            }
        }
    }

    private var selectionBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button(allListedSelected ? "Clear" : "Select All") {
                    if allListedSelected {
                        selection.removeAll()
                    } else {
                        selection = Set(filteredRecords.map { $0.id })
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isRestoringSelected || isRemovingSelected)

                Spacer(minLength: 4)

                Text("\(selection.count) selected")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Button {
                confirmingRestoreSelected = true
            } label: {
                HStack(spacing: 8) {
                    if isRestoringSelected {
                        ProgressView()
                    }
                    Text("Restore selected")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(selection.isEmpty || isRestoringSelected || isRemovingSelected)

            Button {
                copySelectedLinks()
            } label: {
                Label("Copy links", systemImage: "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(selection.isEmpty)

            Button(role: .destructive) {
                confirmingRemoveSelected = true
            } label: {
                HStack(spacing: 8) {
                    if isRemovingSelected {
                        ProgressView()
                    }
                    Text("Remove selected")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(selection.isEmpty || isRestoringSelected || isRemovingSelected)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var copiedNoticeOverlay: some View {
        Group {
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
        .animation(.easeInOut(duration: 0.2), value: copiedNotice)
    }

    private var allListedSelected: Bool {
        !filteredRecords.isEmpty && filteredRecords.allSatisfy { selection.contains($0.id) }
    }

    private var restoreSelectedTitle: String {
        selection.count == 1 ? "Restore 1 image?" : "Restore \(selection.count) images?"
    }

    private var restoreSelectedMessage: String {
        let count = selection.count
        return count == 1
            ? "Restores 1 image back into this session's gallery."
            : "Restores \(count) images back into this session's gallery."
    }

    private var removeSelectedTitle: String {
        selection.count == 1 ? "Remove 1 image for good?" : "Remove \(selection.count) images for good?"
    }

    private var removeSelectedMessage: String {
        let count = selection.count
        return count == 1
            ? "This image is removed from this session's deleted list and cannot be restored afterwards."
            : "These \(count) images are removed from this session's deleted list and cannot be restored afterwards."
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
        pruneHostFilter()
        isLoading = false
    }

    private func toggleSelecting() {
        isSelecting.toggle()
        if !isSelecting {
            selection.removeAll()
        }
    }

    private func toggleSelection(_ id: Int64) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    private func restore(_ record: DeletedImageRecord) {
        guard workingID == nil else { return }
        workingID = record.id
        Task { @MainActor in
            await database.restoreDeletedImage(id: record.id)
            records = await database.deletedImages()
            pruneHostFilter()
            selection.remove(record.id)
            if records.isEmpty {
                isSelecting = false
            }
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
            pruneHostFilter()
            isRestoringAll = false
            searchText = ""
            selection.removeAll()
            isSelecting = false
            onRestored()
        }
    }

    private func restoreSelected() {
        guard workingID == nil, !isRestoringAll, !isRestoringSelected, !isRemovingSelected else { return }
        let ids = records.filter { selection.contains($0.id) }.map { $0.id }
        guard !ids.isEmpty else { return }
        isRestoringSelected = true
        Task { @MainActor in
            for id in ids {
                await database.restoreDeletedImage(id: id)
            }
            records = await database.deletedImages()
            pruneHostFilter()
            selection.removeAll()
            isRestoringSelected = false
            if records.isEmpty {
                isSelecting = false
            }
            onRestored()
        }
    }

    private func removeSelected() {
        guard workingID == nil, !isRestoringAll, !isRestoringSelected, !isRemovingSelected else { return }
        let ids = records.filter { selection.contains($0.id) }.map { $0.id }
        guard !ids.isEmpty else { return }
        isRemovingSelected = true
        Task { @MainActor in
            for id in ids {
                await database.removeDeletedImage(id: id)
            }
            records = await database.deletedImages()
            pruneHostFilter()
            selection.removeAll()
            isRemovingSelected = false
            if records.isEmpty {
                isSelecting = false
            }
            onRestored()
        }
    }

    private func shareList() {
        let listed = filteredRecords
        guard !listed.isEmpty else { return }
        let lines = listed.map { record in
            let size = ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file)
            return "\(record.url)\t\(record.sourcePage)\t\(record.width)×\(record.height)\t\(size)"
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("recently-deleted.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func copyListedLinks() {
        let urls = filteredRecords.map { $0.url }.filter { !$0.isEmpty }
        guard !urls.isEmpty else { return }
        UIPasteboard.general.string = urls.joined(separator: "\n")
        let message = "Copied \(urls.count) \(urls.count == 1 ? "link" : "links")"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func copySelectedLinks() {
        let urls = records.filter { selection.contains($0.id) }.map { $0.url }.filter { !$0.isEmpty }
        guard !urls.isEmpty else { return }
        UIPasteboard.general.string = urls.joined(separator: "\n")
        let message = "Copied \(urls.count) \(urls.count == 1 ? "link" : "links")"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func removeForGood(_ record: DeletedImageRecord) {
        guard workingID == nil else { return }
        workingID = record.id
        Task { @MainActor in
            await database.removeDeletedImage(id: record.id)
            records = await database.deletedImages()
            pruneHostFilter()
            selection.remove(record.id)
            if records.isEmpty {
                isSelecting = false
            }
            workingID = nil
            onRestored()
        }
    }

    private func clearAll() {
        guard workingID == nil else { return }
        Task { @MainActor in
            await database.clearDeletedImages()
            records = await database.deletedImages()
            pruneHostFilter()
            selection.removeAll()
            isSelecting = false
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

/// A deleted image shown full screen so it can be looked at before restoring it.
private struct DeletedImagePreview: View {
    let record: DeletedImageRecord
    let database: SessionDatabase

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var isZoomed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { proxy in
                ZStack {
                    if let image {
                        ZoomableImage(image: image, containerSize: proxy.size, isZoomed: $isZoomed)
                    } else if isLoading {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "photo")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .ignoresSafeArea()
            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("Close")
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
                Spacer()
                Text(caption)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(.bottom, 20)
                    .allowsHitTesting(false)
            }
        }
        .task { await load() }
    }

    private var caption: String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file)
        return "\(record.width) × \(record.height) · \(size)"
    }

    private func load() async {
        let data = await database.deletedImageData(id: record.id)
        image = data.flatMap { UIImage(data: $0) }
        isLoading = false
    }
}
