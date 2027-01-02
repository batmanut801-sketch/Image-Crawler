//
//  TagImagesView.swift
//  Image Crawler
//
//  Every image that carries one tag, grouped by the session it lives in.
//

import SwiftUI
import UIKit
import Photos

struct TagSessionImages: Identifiable {
    let summary: SessionSummary
    let images: [ImageRecord]
    let tagsByImage: [Int64: [String]]
    let formatsByImage: [Int64: String]

    var id: String { summary.id }
}

enum TagImagesSort: String, CaseIterable, Identifiable {
    case newest = "Newest first"
    case largestFile = "Largest file"
    case largestDimensions = "Largest dimensions"

    var id: String { rawValue }
}

struct TagImagesView: View {
    let tag: String

    @Environment(\.appAccentColor) private var accent
    @State private var groups: [TagSessionImages] = []
    @State private var isLoading = true
    @State private var searchText = ""
    @State private var viewerRequest: ViewerRequest?
    @State private var sort: TagImagesSort = .newest
    @State private var copiedNotice: String?
    @State private var isSavingToAlbum = false
    @State private var albumMessage = ""
    @State private var showingAlbumAlert = false
    @State private var galleryFilter = GalleryFilter()
    @State private var showingFilterSheet = false
    @State private var isSelecting = false
    @State private var selection = Set<SelectionKey>()
    @State private var isWorking = false
    @State private var showingSelectionTagPrompt = false
    @State private var selectionTagText = ""
    @State private var confirmingDeleteSelection = false
    @State private var sharePayload: SharePayload?
    @State private var isExportingContactSheet = false
    @State private var contactSheetError: String?
    @State private var showingContactSheetOptions = false
    @State private var showingTrimSheet = false
    @State private var slideshowRequest: SlideshowRequest?
    @State private var tagTarget: TagTarget?
    @State private var tagText = ""

    private struct TagTarget: Identifiable {
        let record: ImageRecord
        let sessionID: String

        var id: Int64 { record.id }
    }

    private struct SelectionKey: Hashable {
        let sessionID: String
        let imageID: Int64
    }

    private let thumbColumns = [GridItem(.adaptive(minimum: 84), spacing: 4, alignment: .top)]

    private var filterKey: String {
        "tag:\(tag)"
    }

    private var albumName: String {
        "Image Crawler \(tag)"
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var totalImageCount: Int {
        groups.reduce(0) { $0 + $1.images.count }
    }

    private var totalBytes: Int {
        groups.reduce(0) { total, group in
            total + group.images.reduce(0) { $0 + $1.byteSize }
        }
    }

    private var filteredGroups: [TagSessionImages] {
        let narrowed: [TagSessionImages] = groups.compactMap { group -> TagSessionImages? in
            let matched = group.images.filter { record in
                guard galleryFilter.matches(record, formatLabel: group.formatsByImage[record.id]) else { return false }
                guard !query.isEmpty else { return true }
                if record.url.lowercased().contains(query) { return true }
                return (group.tagsByImage[record.id] ?? []).contains { $0.lowercased().contains(query) }
            }
            guard !matched.isEmpty else { return nil }
            return TagSessionImages(summary: group.summary, images: matched, tagsByImage: group.tagsByImage, formatsByImage: group.formatsByImage)
        }
        guard sort != .newest else { return narrowed }
        return narrowed.map { group in
            TagSessionImages(
                summary: group.summary,
                images: sorted(group.images),
                tagsByImage: group.tagsByImage,
                formatsByImage: group.formatsByImage
            )
        }
    }

    private func sorted(_ images: [ImageRecord]) -> [ImageRecord] {
        switch sort {
        case .newest:
            return images
        case .largestFile:
            return images.sorted { $0.byteSize != $1.byteSize ? $0.byteSize > $1.byteSize : $0.id > $1.id }
        case .largestDimensions:
            return images.sorted { lhs, rhs in
                let leftArea = lhs.width * lhs.height
                let rightArea = rhs.width * rhs.height
                return leftArea != rightArea ? leftArea > rightArea : lhs.id > rhs.id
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
                    summaryLine
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    if !galleryFilter.isEmpty {
                        GalleryFilterChipBar(filter: $galleryFilter)
                    }
                    if filteredGroups.isEmpty {
                        noMatchNote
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
        .overlay {
            if isExportingContactSheet {
                packingOverlay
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
        .safeAreaInset(edge: .bottom) {
            if isSelecting && !groups.isEmpty {
                selectionBar
            }
        }
        .navigationTitle(tag)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !groups.isEmpty && !isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingFilterSheet = true
                    } label: {
                        Image(systemName: galleryFilter.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filter images")
                }
            }
            if !filteredGroups.isEmpty && !isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(TagImagesSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort images")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save to album") {
                        saveToAlbum()
                    }
                    .disabled(isSavingToAlbum)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingContactSheetOptions = true
                    } label: {
                        Image(systemName: "doc.richtext")
                    }
                    .disabled(isExportingContactSheet)
                    .accessibilityLabel("Export contact sheet")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            startSlideshow()
                        } label: {
                            Label("Play slideshow", systemImage: "play.rectangle")
                        }
                        Button {
                            showingTrimSheet = true
                        } label: {
                            Label("Trim small images", systemImage: "scissors")
                        }
                        Button {
                            copyLinks()
                        } label: {
                            Label("Copy links", systemImage: "link")
                        }
                        Button {
                            exportAddresses()
                        } label: {
                            Label("Export addresses", systemImage: "doc.plaintext")
                        }
                        Button {
                            exportCSV()
                        } label: {
                            Label("Export CSV", systemImage: "tablecells")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More actions")
                }
            }
            if !groups.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isSelecting ? "Done" : "Select") {
                        toggleSelecting()
                    }
                }
            }
        }
        .alert("Save to album", isPresented: $showingAlbumAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(albumMessage)
        }
        .alert("Contact sheet", isPresented: Binding(
            get: { contactSheetError != nil },
            set: { isOn in
                if !isOn { contactSheetError = nil }
            }
        )) {
            Button("OK", role: .cancel) {
                contactSheetError = nil
            }
        } message: {
            Text(contactSheetError ?? "")
        }
        .sheet(isPresented: Binding(
            get: { tagTarget != nil },
            set: { isOn in
                if !isOn { tagTarget = nil }
            }
        )) {
            TagEntrySheet(
                title: "Tag image",
                message: "Labels are stored with the image in its session. Leave empty to remove tags.",
                text: $tagText
            ) {
                saveTags()
            }
        }
        .sheet(isPresented: $showingSelectionTagPrompt) {
            TagEntrySheet(
                title: selection.count == 1 ? "Tag image" : "Tag \(selection.count) images",
                message: "Labels are added to each chosen image in its session, keeping the tags it already has.",
                text: $selectionTagText
            ) {
                applyTagsToSelection()
            }
        }
        .confirmationDialog(
            selection.count == 1 ? "Delete 1 image?" : "Delete \(selection.count) images?",
            isPresented: $confirmingDeleteSelection,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteSelection()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They are removed from their sessions and kept in each session's recently deleted list.")
        }
        .task { await load() }
        .onAppear {
            let stored = GalleryFilterStore.shared.filter(for: filterKey)
            if stored != galleryFilter {
                galleryFilter = stored
            }
        }
        .onChange(of: galleryFilter) { _, newValue in
            GalleryFilterStore.shared.set(newValue, for: filterKey)
        }
        .sheet(isPresented: $showingFilterSheet) {
            GalleryFilterSheet(filter: $galleryFilter)
        }
        .sheet(isPresented: $showingContactSheetOptions) {
            ContactSheetOptionsSheet { layout in
                exportContactSheet(layout: layout)
            }
        }
        .sheet(isPresented: $showingTrimSheet) {
            TrimSmallImagesSheet(sources: groups.map { group in
                TrimSource(id: group.summary.id, name: group.summary.name, records: group.images)
            }) { results in
                trimImages(results)
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $viewerRequest, onDismiss: {
            Task { await load() }
        }) { request in
            ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
        }
        .fullScreenCover(item: $slideshowRequest) { request in
            SlideshowView(title: request.title, items: request.items)
        }
    }

    private var summaryLine: some View {
        let count = totalImageCount
        let sessionCount = groups.count
        let sizeText = ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
        return HStack(spacing: 6) {
            Image(systemName: "tag.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(count) \(count == 1 ? "image" : "images") · \(sessionCount) \(sessionCount == 1 ? "session" : "sessions") · \(sizeText)")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search by address or tag", text: $searchText)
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

    private var noMatchNote: some View {
        VStack(spacing: 12) {
            Text(noMatchText)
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
            if !galleryFilter.isEmpty {
                if query.isEmpty {
                    Button("Clear filters") {
                        galleryFilter = GalleryFilter()
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Clear filters") {
                        galleryFilter = GalleryFilter()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(.top, 32)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var noMatchText: String {
        if !query.isEmpty {
            return "No image tagged “\(tag)” matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”."
        }
        return "No image tagged “\(tag)” matches the filters."
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No images", systemImage: "tag")
        } description: {
            Text("No image carries the tag “\(tag)” right now.")
        }
    }

    private func sessionCard(_ group: TagSessionImages) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.summary.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(group.images.count) \(group.images.count == 1 ? "image" : "images")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            LazyVGrid(columns: thumbColumns, spacing: 4) {
                ForEach(group.images) { record in
                    Button {
                        if isSelecting {
                            toggleSelection(record, in: group)
                        } else {
                            open(record, in: group)
                        }
                    } label: {
                        GalleryThumb(record: record)
                            .overlay(alignment: .topTrailing) {
                                if isSelecting {
                                    selectionBadge(isOn: selection.contains(SelectionKey(sessionID: group.summary.id, imageID: record.id)))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if !isSelecting {
                            Button {
                                openTagPrompt(for: record, in: group)
                            } label: {
                                Label("Tag image", systemImage: "tag")
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var selectionBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button("Select All") {
                    selection = Set(filteredGroups.flatMap { group in
                        group.images.map { SelectionKey(sessionID: group.summary.id, imageID: $0.id) }
                    })
                }
                .buttonStyle(.bordered)
                .disabled(filteredGroups.isEmpty)

                Button("Clear") {
                    selection.removeAll()
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty)

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(selection.count) selected")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if !selection.isEmpty {
                        Text(selectionTotalsText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }

            if isWorking {
                ProgressView()
            } else {
                HStack(spacing: 8) {
                    Button {
                        starSelection()
                    } label: {
                        Image(systemName: allSelectedStarred ? "star.fill" : "star")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel(allSelectedStarred ? "Remove star from selected images" : "Star selected images")

                    Button {
                        selectionTagText = ""
                        showingSelectionTagPrompt = true
                    } label: {
                        Image(systemName: "tag")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Tag selected images")

                    Button {
                        saveSelectionToAlbum()
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty || isSavingToAlbum)
                    .accessibilityLabel("Save selected images to Photos")

                    Button {
                        shareSelectedLinks()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Share links")

                    Button(role: .destructive) {
                        confirmingDeleteSelection = true
                    } label: {
                        Image(systemName: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Delete selected images")
                }
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func selectionBadge(isOn: Bool) -> some View {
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
                    .strokeBorder(Color.white, lineWidth: 2)
                    .background(Circle().fill(Color.black.opacity(0.2)))
                    .frame(width: 22, height: 22)
            }
        }
        .padding(6)
    }

    private var allSelectedStarred: Bool {
        let chosen = selectedPairs()
        return !chosen.isEmpty && chosen.allSatisfy { $0.record.favourite }
    }

    private var selectionTotalsText: String {
        let chosen = selectedPairs().map { $0.record }
        let bytes = chosen.reduce(0) { $0 + $1.byteSize }
        let imageText = "\(chosen.count) \(chosen.count == 1 ? "image" : "images")"
        let sizeText = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        return "\(imageText) · \(sizeText)"
    }

    private func selectedPairs() -> [(sessionID: String, record: ImageRecord)] {
        var result: [(sessionID: String, record: ImageRecord)] = []
        for group in groups {
            for record in group.images where selection.contains(SelectionKey(sessionID: group.summary.id, imageID: record.id)) {
                result.append((sessionID: group.summary.id, record: record))
            }
        }
        return result
    }

    private func toggleSelecting() {
        isSelecting.toggle()
        if !isSelecting {
            selection.removeAll()
        }
    }

    private func toggleSelection(_ record: ImageRecord, in group: TagSessionImages) {
        let key = SelectionKey(sessionID: group.summary.id, imageID: record.id)
        if selection.contains(key) {
            selection.remove(key)
        } else {
            selection.insert(key)
        }
    }

    private func openDatabase(for sessionID: String) -> SessionDatabase? {
        let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
        return try? SessionDatabase(fileURL: databaseURL)
    }

    private func starSelection() {
        let chosen = selection
        guard !chosen.isEmpty, !isWorking else { return }
        let newValue = !allSelectedStarred
        isWorking = true
        Task { @MainActor in
            let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
            for (sessionID, keys) in bySession {
                guard let database = openDatabase(for: sessionID) else { continue }
                await database.setFavourite(ids: keys.map { $0.imageID }, value: newValue)
                await database.close()
            }
            isWorking = false
            showNotice(newValue
                       ? "Starred \(chosen.count) \(chosen.count == 1 ? "image" : "images")"
                       : "Removed star from \(chosen.count) \(chosen.count == 1 ? "image" : "images")")
            await load()
        }
    }

    private func applyTagsToSelection() {
        let chosen = selection
        let tags = CrawlSettings.terms(from: selectionTagText)
        guard !chosen.isEmpty, !tags.isEmpty else { return }
        isWorking = true
        Task { @MainActor in
            let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
            for (sessionID, keys) in bySession {
                guard let database = openDatabase(for: sessionID) else { continue }
                let existing = await database.allImageTags()
                var idsByExisting: [[String]: [Int64]] = [:]
                for key in keys {
                    idsByExisting[existing[key.imageID] ?? [], default: []].append(key.imageID)
                }
                for (current, ids) in idsByExisting {
                    await database.setTags(ids: ids, tags: current + tags)
                }
                await database.close()
            }
            isWorking = false
            showNotice(chosen.count == 1 ? "Tagged 1 image" : "Tagged \(chosen.count) images")
            await load()
        }
    }

    private func saveSelectionToAlbum() {
        let chosen = selection
        guard !chosen.isEmpty, !isSavingToAlbum else { return }
        isSavingToAlbum = true
        Task { @MainActor in
            let status = await requestPhotoAccess()
            guard status == .authorized || status == .limited else {
                isSavingToAlbum = false
                albumMessage = "Photos access is off. Allow it in Settings to save images to an album."
                showingAlbumAlert = true
                return
            }
            var payloads: [Data] = []
            let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
            for (sessionID, keys) in bySession {
                guard let database = openDatabase(for: sessionID) else { continue }
                for key in keys {
                    if let data = await database.imageData(id: key.imageID) {
                        payloads.append(data)
                    }
                }
                await database.close()
            }
            guard !payloads.isEmpty else {
                isSavingToAlbum = false
                albumMessage = "Could not load the selected images."
                showingAlbumAlert = true
                return
            }
            do {
                let saved = try await saveToAlbum(payloads: payloads)
                albumMessage = "Saved \(saved) \(saved == 1 ? "image" : "images") to the album \(albumName)."
            } catch {
                albumMessage = "Could not save to the album: \(error.localizedDescription)"
            }
            isSavingToAlbum = false
            showingAlbumAlert = true
        }
    }

    private func shareSelectedLinks() {
        let chosen = selection
        guard !chosen.isEmpty else { return }
        var blocks: [String] = []
        for group in groups {
            let urls = group.images
                .filter { chosen.contains(SelectionKey(sessionID: group.summary.id, imageID: $0.id)) }
                .map { $0.url }
            guard !urls.isEmpty else { continue }
            blocks.append(([group.summary.name] + urls).joined(separator: "\n"))
        }
        guard !blocks.isEmpty else { return }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("tagged-links.txt")
        do {
            try blocks.joined(separator: "\n\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func deleteSelection() {
        let chosen = selection
        guard !chosen.isEmpty, !isWorking else { return }
        isWorking = true
        Task { @MainActor in
            var removed = 0
            let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
            for (sessionID, keys) in bySession {
                guard let database = openDatabase(for: sessionID) else { continue }
                removed += await database.deleteImages(ids: keys.map { $0.imageID })
                await database.close()
            }
            selection.removeAll()
            isWorking = false
            showNotice(removed > 0 ? "Deleted \(removed) \(removed == 1 ? "image" : "images")" : "Nothing was deleted.")
            await load()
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

    private func saveToAlbum() {
        let listed = filteredGroups
        guard !listed.isEmpty, !isSavingToAlbum else { return }
        isSavingToAlbum = true
        Task { @MainActor in
            let status = await requestPhotoAccess()
            guard status == .authorized || status == .limited else {
                isSavingToAlbum = false
                albumMessage = "Photos access is off. Allow it in Settings to save images to an album."
                showingAlbumAlert = true
                return
            }

            var payloads: [Data] = []
            for group in listed {
                let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                for record in group.images {
                    if let data = await database.imageData(id: record.id) {
                        payloads.append(data)
                    }
                }
                await database.close()
            }
            guard !payloads.isEmpty else {
                isSavingToAlbum = false
                albumMessage = "Could not load the tagged images."
                showingAlbumAlert = true
                return
            }

            do {
                let saved = try await saveToAlbum(payloads: payloads)
                albumMessage = "Saved \(saved) \(saved == 1 ? "image" : "images") to the album \(albumName)."
            } catch {
                albumMessage = "Could not save to the album: \(error.localizedDescription)"
            }
            isSavingToAlbum = false
            showingAlbumAlert = true
        }
    }

    private func requestPhotoAccess() async -> PHAuthorizationStatus {
        await withCheckedContinuation { (continuation: CheckedContinuation<PHAuthorizationStatus, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func saveToAlbum(payloads: [Data]) async throws -> Int {
        let albumID = try await albumIdentifier()
        guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject else {
            return 0
        }
        var added = 0
        let title = albumName
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                guard let albumRequest = PHAssetCollectionChangeRequest(for: collection) else { return }
                var placeholders: [PHObjectPlaceholder] = []
                for data in payloads {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, data: data, options: nil)
                    if let placeholder = request.placeholderForCreatedAsset {
                        placeholders.append(placeholder)
                    }
                }
                added = placeholders.count
                albumRequest.addAssets(placeholders as NSArray)
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    let failure = error ?? NSError(domain: "ImageCrawler", code: 1, userInfo: [NSLocalizedDescriptionKey: "The photo library refused the images for \(title)."])
                    continuation.resume(throwing: failure)
                }
            })
        }
        return added
    }

    private func albumIdentifier() async throws -> String {
        if let existing = findAlbum()?.localIdentifier {
            return existing
        }
        var createdID: String?
        let title = albumName
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                createdID = request.placeholderForCreatedAssetCollection.localIdentifier
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    let failure = error ?? NSError(domain: "ImageCrawler", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not create the album \(title)."])
                    continuation.resume(throwing: failure)
                }
            })
        }
        guard let createdID else {
            throw NSError(domain: "ImageCrawler", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not create the album."])
        }
        return createdID
    }

    private func findAlbum() -> PHAssetCollection? {
        let title = albumName
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var found: PHAssetCollection?
        collections.enumerateObjects { collection, _, stop in
            if collection.localizedTitle == title {
                found = collection
                stop.pointee = true
            }
        }
        return found
    }

    private var packingOverlay: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text("Building contact sheet…")
                    .font(.footnote.weight(.medium))
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func startSlideshow() {
        let listed = filteredGroups
        let items = listed.flatMap { group in
            group.images.map { record in
                SlideshowItem(sessionID: group.summary.id, imageID: record.id)
            }
        }
        guard !items.isEmpty else { return }
        slideshowRequest = SlideshowRequest(title: tag, items: items)
    }

    private func trimImages(_ results: [(sessionID: String, ids: [Int64])]) {
        let total = results.reduce(0) { $0 + $1.ids.count }
        guard total > 0 else { return }
        Task { @MainActor in
            var moved = 0
            for result in results {
                guard let database = openDatabase(for: result.sessionID) else { continue }
                moved += await database.deleteImages(ids: result.ids)
                await database.close()
            }
            showNotice(moved > 0 ? "Moved \(moved) \(moved == 1 ? "image" : "images") to recently deleted" : "Nothing was trimmed")
            await load()
        }
    }

    private func exportContactSheet(layout: ContactSheetLayout) {
        let listed = filteredGroups
        guard !listed.isEmpty, !isExportingContactSheet else { return }
        let sections = listed.map { group in
            ContactSheetSection(
                sessionID: group.summary.id,
                sessionName: group.summary.name,
                sessionDate: group.summary.createdAt,
                records: group.images
            )
        }
        isExportingContactSheet = true
        contactSheetError = nil
        Task { @MainActor in
            do {
                let pdfURL = try await ContactSheetExporter.export(sections: sections, documentTitle: tag, filePrefix: "contact-sheet", layout: layout)
                isExportingContactSheet = false
                sharePayload = SharePayload(urls: [pdfURL])
            } catch {
                isExportingContactSheet = false
                contactSheetError = error.localizedDescription
            }
        }
    }

    private func copyLinks() {
        let urls = filteredGroups.flatMap { $0.images.map { $0.url } }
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

    private func exportAddresses() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        var lines: [String] = []
        for group in listed {
            let sessionName = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            for record in group.images {
                var comments: [String] = []
                if record.width > 0 && record.height > 0 {
                    comments.append("\(record.width)×\(record.height)")
                }
                if !sessionName.isEmpty {
                    comments.append(sessionName)
                }
                if !comments.isEmpty {
                    lines.append("# " + comments.joined(separator: " · "))
                }
                lines.append(record.url)
                lines.append("")
            }
        }
        let text = lines.joined(separator: "\n")
        let cleaned = tag
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let name = cleaned.isEmpty ? "tag-links.txt" : "tag-links-\(cleaned).txt"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func exportCSV() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        var lines: [[String]] = [["Session", "Width", "Height", "File size bytes", "URL"]]
        for group in listed {
            let sessionName = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            for record in group.images {
                lines.append([
                    sessionName.isEmpty ? "Untitled crawl" : sessionName,
                    "\(record.width)",
                    "\(record.height)",
                    "\(record.byteSize)",
                    record.url
                ])
            }
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("tagged-images.csv")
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

    private func openTagPrompt(for record: ImageRecord, in group: TagSessionImages) {
        let sessionID = group.summary.id
        Task { @MainActor in
            guard let database = openDatabase(for: sessionID) else { return }
            let existing = await database.tags(for: record.id)
            await database.close()
            tagText = existing.joined(separator: ", ")
            tagTarget = TagTarget(record: record, sessionID: sessionID)
        }
    }

    private func saveTags() {
        guard let target = tagTarget else { return }
        let tags = CrawlSettings.terms(from: tagText)
        Task { @MainActor in
            guard let database = openDatabase(for: target.sessionID) else { return }
            await database.setTags(ids: [target.record.id], tags: tags)
            await database.close()
            showNotice(tags.isEmpty ? "Removed tags" : "Saved tags")
            await load()
        }
    }

    private func open(_ record: ImageRecord, in group: TagSessionImages) {
        let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        viewerRequest = ViewerRequest(records: group.images, initialID: record.id, database: database)
    }

    @MainActor
    private func load() async {
        AppLog.log("Opening tag gallery for “\(tag)”")
        let summaries = await SessionStore.list()
        var found: [TagSessionImages] = []
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let records = await database.records()
            let tagsByImage = await database.allImageTags()
            let formatsByImage = await database.imageFormats()
            await database.close()
            let tagged = records.filter { (tagsByImage[$0.id] ?? []).contains(tag) }
            if !tagged.isEmpty {
                found.append(TagSessionImages(summary: summary, images: tagged, tagsByImage: tagsByImage, formatsByImage: formatsByImage))
            }
        }
        groups = found
        let validKeys = Set(found.flatMap { group in
            group.images.map { SelectionKey(sessionID: group.summary.id, imageID: $0.id) }
        })
        selection = selection.intersection(validKeys)
        if found.isEmpty {
            isSelecting = false
            selection.removeAll()
        }
        isLoading = false
        let imageCount = found.reduce(0) { $0 + $1.images.count }
        AppLog.log("Tag gallery for “\(tag)” loaded: \(found.count) sessions, \(imageCount) images")
    }
}
