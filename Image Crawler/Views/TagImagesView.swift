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

struct TagImagesView: View {
    let tag: String

    @State private var groups: [TagSessionImages] = []
    @State private var isLoading = true
    @State private var searchText = ""
    @State private var viewerRequest: ViewerRequest?
    @State private var copiedNotice: String?
    @State private var isSavingToAlbum = false
    @State private var albumMessage = ""
    @State private var showingAlbumAlert = false
    @State private var galleryFilter = GalleryFilter()
    @State private var showingFilterSheet = false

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
        groups.compactMap { group in
            let matched = group.images.filter { record in
                guard galleryFilter.matches(record, formatLabel: group.formatsByImage[record.id]) else { return false }
                guard !query.isEmpty else { return true }
                if record.url.lowercased().contains(query) { return true }
                return (group.tagsByImage[record.id] ?? []).contains { $0.lowercased().contains(query) }
            }
            guard !matched.isEmpty else { return nil }
            return TagSessionImages(summary: group.summary, images: matched, tagsByImage: group.tagsByImage, formatsByImage: group.formatsByImage)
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
        .navigationTitle(tag)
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
                    Button("Save to album") {
                        saveToAlbum()
                    }
                    .disabled(isSavingToAlbum)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copyLinks()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy links")
                }
            }
        }
        .alert("Save to album", isPresented: $showingAlbumAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(albumMessage)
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
                        open(record, in: group)
                    } label: {
                        GalleryThumb(record: record)
                    }
                    .buttonStyle(.plain)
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

    private func open(_ record: ImageRecord, in group: TagSessionImages) {
        let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        viewerRequest = ViewerRequest(records: group.images, initialID: record.id, database: database)
    }

    @MainActor
    private func load() async {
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
        isLoading = false
    }
}
