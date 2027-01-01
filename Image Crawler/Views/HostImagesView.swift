//
//  HostImagesView.swift
//  Image Crawler
//
//  Every image that came from one host, grouped by the session it lives in.
//

import SwiftUI
import UIKit
import Photos

struct HostSessionImages: Identifiable {
    let summary: SessionSummary
    let images: [ImageRecord]
    let tagsByImage: [Int64: [String]]
    let formatsByImage: [Int64: String]

    var id: String { summary.id }
}

enum HostImagesSort: String, CaseIterable, Identifiable {
    case newest = "Newest first"
    case largestFile = "Largest file"
    case largestDimensions = "Largest dimensions"

    var id: String { rawValue }
}

struct HostImagesView: View {
    let host: String

    @Environment(\.appAccentColor) private var accent
    @State private var groups: [HostSessionImages] = []
    @State private var isLoading = true
    @State private var searchText = ""
    @State private var selectedSessionID: String?
    @State private var selectedFormat: String?
    @State private var sort: HostImagesSort = .newest
    @State private var tagTarget: TagTarget?
    @State private var tagText = ""

    private struct TagTarget: Identifiable {
        let record: ImageRecord
        let sessionID: String

        var id: Int64 { record.id }
    }
    @State private var viewerRequest: ViewerRequest?
    @State private var openSession: SessionSummary?
    @State private var copiedNotice: String?
    @State private var isSavingToAlbum = false
    @State private var albumMessage = ""
    @State private var showingAlbumAlert = false
    @State private var isExportingArchive = false
    @State private var archiveError: String?
    @State private var sharePayload: SharePayload?
    @State private var galleryFilter = GalleryFilter()
    @State private var showingFilterSheet = false
    @State private var isSelecting = false
    @State private var selection = Set<SelectionKey>()
    @State private var isWorking = false
    @State private var showingSelectionTagPrompt = false
    @State private var selectionTagText = ""
    @State private var showingTagAllPrompt = false
    @State private var tagAllText = ""
    @State private var confirmingDeleteSelection = false
    @State private var isExportingContactSheet = false
    @State private var contactSheetError: String?
    @State private var showingContactSheetOptions = false
    @State private var showingTrimSheet = false
    @State private var slideshowRequest: SlideshowRequest?

    private struct SelectionKey: Hashable {
        let sessionID: String
        let imageID: Int64
    }

    private let thumbColumns = [GridItem(.adaptive(minimum: 84), spacing: 4, alignment: .top)]

    private var filterKey: String {
        "host:\(host)"
    }

    private var albumName: String {
        "Image Crawler \(host)"
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var totalImageCount: Int {
        filteredGroups.reduce(0) { $0 + $1.images.count }
    }

    private var totalBytes: Int {
        filteredGroups.reduce(0) { total, group in
            total + group.images.reduce(0) { $0 + $1.byteSize }
        }
    }

    private var formatCounts: [(format: String, count: Int)] {
        var counts: [String: Int] = [:]
        for group in groups {
            for record in group.images {
                counts[group.formatsByImage[record.id] ?? "Other", default: 0] += 1
            }
        }
        return counts
            .map { (format: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.format < $1.format }
    }

    private var selectedSessionName: String? {
        guard let selectedSessionID else { return nil }
        return groups.first { $0.summary.id == selectedSessionID }?.summary.name
    }

    private var sessionScopedGroups: [HostSessionImages] {
        guard let selectedSessionID else { return groups }
        return groups.filter { $0.summary.id == selectedSessionID }
    }

    private var filteredGroups: [HostSessionImages] {
        let scoped = sessionScopedGroups
        let narrowed: [HostSessionImages]
        if query.isEmpty && selectedFormat == nil && galleryFilter.isEmpty {
            narrowed = scoped
        } else {
            narrowed = scoped.compactMap { group in
                let matched = group.images.filter { record in
                    if let selectedFormat, (group.formatsByImage[record.id] ?? "Other") != selectedFormat {
                        return false
                    }
                    guard galleryFilter.matches(record, formatLabel: group.formatsByImage[record.id]) else { return false }
                    guard !query.isEmpty else { return true }
                    if record.url.lowercased().contains(query) { return true }
                    return (group.tagsByImage[record.id] ?? []).contains { $0.lowercased().contains(query) }
                }
                guard !matched.isEmpty else { return nil }
                return HostSessionImages(
                    summary: group.summary,
                    images: matched,
                    tagsByImage: group.tagsByImage,
                    formatsByImage: group.formatsByImage
                )
            }
        }
        guard sort != .newest else { return narrowed }
        return narrowed.map { group in
            HostSessionImages(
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
                    HStack(spacing: 8) {
                        searchField
                        sessionPicker
                        formatPicker
                    }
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
            if isExportingArchive || isExportingContactSheet {
                packingOverlay
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isExportingArchive)
        .animation(.easeInOut(duration: 0.2), value: isExportingContactSheet)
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
        .navigationTitle(host)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if isSelecting && !groups.isEmpty {
                selectionBar
            }
        }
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
                            ForEach(HostImagesSort.allCases) { option in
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
                        exportArchive()
                    } label: {
                        Image(systemName: "doc.zipper")
                    }
                    .disabled(isExportingArchive)
                    .accessibilityLabel("Export archive")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copyLinks()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy links")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareLinks()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share links")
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
                            tagAllText = ""
                            showingTagAllPrompt = true
                        } label: {
                            Label("Tag all images", systemImage: "tag")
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
        .sheet(isPresented: $showingTagAllPrompt) {
            TagEntrySheet(
                title: "Tag all images",
                message: "Labels are added to every image from \(host), keeping the tags each image already has.",
                text: $tagAllText
            ) {
                applyTagsToAll()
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
        .sheet(item: $viewerRequest, onDismiss: {
            Task { await load() }
        }) { request in
            ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .fullScreenCover(item: $slideshowRequest) { request in
            SlideshowView(title: request.title, items: request.items)
        }
        .navigationDestination(item: $openSession) { summary in
            SessionDetailView(summary: summary)
        }
    }

    private var packingOverlay: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(isExportingContactSheet ? "Building contact sheet…" : "Packing archive…")
                    .font(.footnote.weight(.medium))
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var summaryLine: some View {
        let count = totalImageCount
        let sessionCount = groups.count
        let sizeText = ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
        return HStack(spacing: 6) {
            Image(systemName: "globe")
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

    private var sessionPicker: some View {
        Menu {
            Button("All sessions") {
                selectedSessionID = nil
            }
            ForEach(groups) { group in
                Button(group.summary.name) {
                    selectedSessionID = group.summary.id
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

    private var formatPicker: some View {
        Menu {
            Button("All formats") {
                selectedFormat = nil
            }
            ForEach(formatCounts, id: \.format) { item in
                Button("\(item.format) (\(item.count))") {
                    selectedFormat = item.format
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "photo.on.rectangle")
                    .font(.footnote)
                Text(selectedFormat ?? "All formats")
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .accessibilityLabel("Filter by format")
    }

    private var noMatchText: String {
        if !query.isEmpty {
            return "No image from “\(host)” matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”."
        }
        if let selectedFormat {
            return "No \(selectedFormat) images from “\(host)” are shown."
        }
        if !galleryFilter.isEmpty {
            return "No image from “\(host)” matches the filters."
        }
        return "No images from “\(host)” are shown in this session."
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
            if selectedFormat != nil {
                if query.isEmpty {
                    Button("Clear format filter") {
                        selectedFormat = nil
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Clear format filter") {
                        selectedFormat = nil
                    }
                    .buttonStyle(.bordered)
                }
            }
            if !galleryFilter.isEmpty {
                Button("Clear filters") {
                    galleryFilter = GalleryFilter()
                }
                .buttonStyle(.bordered)
            }
            if selectedSessionID != nil {
                if query.isEmpty && selectedFormat == nil {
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
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No images", systemImage: "globe")
        } description: {
            Text("No image came from \(host) right now.")
        }
    }

    private func sessionCard(_ group: HostSessionImages) -> some View {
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
                                copyLink(of: record)
                            } label: {
                                Label("Copy link", systemImage: "doc.on.doc")
                            }
                            Button {
                                openTagPrompt(for: record, in: group)
                            } label: {
                                Label("Tag image", systemImage: "tag")
                            }
                            Button {
                                openSession = group.summary
                            } label: {
                                Label("Open session", systemImage: "photo.on.rectangle")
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
                albumMessage = "Could not load the host's images."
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

    private func startSlideshow() {
        let listed = filteredGroups
        let items = listed.flatMap { group in
            group.images.map { record in
                SlideshowItem(sessionID: group.summary.id, imageID: record.id)
            }
        }
        guard !items.isEmpty else { return }
        slideshowRequest = SlideshowRequest(title: host, items: items)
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
                let pdfURL = try await ContactSheetExporter.export(sections: sections, documentTitle: host, filePrefix: "contact-sheet", layout: layout)
                isExportingContactSheet = false
                sharePayload = SharePayload(urls: [pdfURL])
            } catch {
                isExportingContactSheet = false
                contactSheetError = error.localizedDescription
            }
        }
    }

    private func exportArchive() {
        let listed = filteredGroups
        guard !listed.isEmpty, !isExportingArchive else { return }
        let sources = listed.map { group in
            SelectedFavouriteArchiveSource(
                sessionID: group.summary.id,
                sessionName: group.summary.name,
                imageIDs: group.images.map { $0.id }
            )
        }
        isExportingArchive = true
        archiveError = nil
        Task { @MainActor in
            do {
                let archiveURL = try await SessionArchiveExporter.exportHostImages(host: host, sessions: sources)
                isExportingArchive = false
                sharePayload = SharePayload(urls: [archiveURL])
            } catch {
                isExportingArchive = false
                archiveError = error.localizedDescription
            }
        }
    }

    private func shareLinks() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        var blocks: [String] = []
        for group in listed {
            let urls = group.images.map { $0.url }.joined(separator: "\n")
            blocks.append("\(group.summary.name)\n\(urls)")
        }
        let text = blocks.joined(separator: "\n\n")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("host-links.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func openTagPrompt(for record: ImageRecord, in group: HostSessionImages) {
        let sessionID = group.summary.id
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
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
            let databaseURL = SessionStore.directory(for: target.sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
            await database.setTags(ids: [target.record.id], tags: tags)
            await database.close()
            let message = tags.isEmpty ? "Removed tags" : "Saved tags"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
            await load()
        }
    }

    private func copyLink(of record: ImageRecord) {
        guard !record.url.isEmpty else { return }
        UIPasteboard.general.string = record.url
        let message = "Link copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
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

    private func toggleSelection(_ record: ImageRecord, in group: HostSessionImages) {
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

    private func applyTagsToAll() {
        let tags = CrawlSettings.terms(from: tagAllText)
        let listed = groups
        guard !listed.isEmpty, !tags.isEmpty, !isWorking else { return }
        isWorking = true
        Task { @MainActor in
            var tagged = 0
            for group in listed {
                guard let database = openDatabase(for: group.summary.id) else { continue }
                let existing = await database.allImageTags()
                var idsByExisting: [[String]: [Int64]] = [:]
                for record in group.images {
                    idsByExisting[existing[record.id] ?? [], default: []].append(record.id)
                }
                for (current, ids) in idsByExisting {
                    await database.setTags(ids: ids, tags: current + tags)
                }
                await database.close()
                tagged += group.images.count
            }
            isWorking = false
            showNotice(tagged == 1 ? "Tagged 1 image" : "Tagged \(tagged) images")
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
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("host-selection-links.txt")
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

    private func open(_ record: ImageRecord, in group: HostSessionImages) {
        let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        viewerRequest = ViewerRequest(records: group.images, initialID: record.id, database: database)
    }

    private static func normalizedHost(of urlString: String) -> String? {
        guard let raw = URL(string: urlString)?.host?.lowercased(), !raw.isEmpty else { return nil }
        return raw.hasPrefix("www.") ? String(raw.dropFirst(4)) : raw
    }

    @MainActor
    private func load() async {
        let summaries = await SessionStore.list()
        var found: [HostSessionImages] = []
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let records = await database.records()
            let tagsByImage = await database.allImageTags()
            let formatsByImage = await database.imageFormats()
            await database.close()
            let matching = records.filter { HostImagesView.normalizedHost(of: $0.url) == host }
            if !matching.isEmpty {
                found.append(HostSessionImages(summary: summary, images: matching, tagsByImage: tagsByImage, formatsByImage: formatsByImage))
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
        if let selectedSessionID, !found.contains(where: { $0.summary.id == selectedSessionID }) {
            self.selectedSessionID = nil
        }
        if let selectedFormat, !found.contains(where: { group in
            group.images.contains { (group.formatsByImage[$0.id] ?? "Other") == selectedFormat }
        }) {
            self.selectedFormat = nil
        }
        isLoading = false
    }
}
