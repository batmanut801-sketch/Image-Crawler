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
            if isExportingArchive {
                packingOverlay
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isExportingArchive)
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
        .toolbar {
            if !groups.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingFilterSheet = true
                    } label: {
                        Image(systemName: galleryFilter.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filter images")
                }
            }
            if !filteredGroups.isEmpty {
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
            }
        }
        .alert("Save to album", isPresented: $showingAlbumAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(albumMessage)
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
        .alert("Tag image", isPresented: Binding(
            get: { tagTarget != nil },
            set: { isOn in
                if !isOn { tagTarget = nil }
            }
        )) {
            TextField("Comma separated labels", text: $tagText)
            Button("Save") {
                saveTags()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Labels are stored with the image in its session. Leave empty to remove tags.")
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
        .sheet(item: $viewerRequest, onDismiss: {
            Task { await load() }
        }) { request in
            ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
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
                Text("Packing archive…")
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
                        open(record, in: group)
                    } label: {
                        GalleryThumb(record: record)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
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
