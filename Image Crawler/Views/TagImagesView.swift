//
//  TagImagesView.swift
//  Image Crawler
//
//  Every image that carries one tag, grouped by the session it lives in.
//

import SwiftUI
import UIKit

struct TagSessionImages: Identifiable {
    let summary: SessionSummary
    let images: [ImageRecord]
    let tagsByImage: [Int64: [String]]

    var id: String { summary.id }
}

struct TagImagesView: View {
    let tag: String

    @State private var groups: [TagSessionImages] = []
    @State private var isLoading = true
    @State private var searchText = ""
    @State private var viewerRequest: ViewerRequest?
    @State private var copiedNotice: String?

    private let thumbColumns = [GridItem(.adaptive(minimum: 84), spacing: 4, alignment: .top)]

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
        guard !query.isEmpty else { return groups }
        return groups.compactMap { group in
            let matched = group.images.filter { record in
                if record.url.lowercased().contains(query) { return true }
                return (group.tagsByImage[record.id] ?? []).contains { $0.lowercased().contains(query) }
            }
            guard !matched.isEmpty else { return nil }
            return TagSessionImages(summary: group.summary, images: matched, tagsByImage: group.tagsByImage)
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
                    .transition(.opacity)
            }
        }
        .navigationTitle(tag)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !filteredGroups.isEmpty {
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
        .task { await load() }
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
            Text("No image tagged “\(tag)” matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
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
        .frame(maxWidth: .infinity, alignment: .top)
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
            await database.close()
            let tagged = records.filter { (tagsByImage[$0.id] ?? []).contains(tag) }
            if !tagged.isEmpty {
                found.append(TagSessionImages(summary: summary, images: tagged, tagsByImage: tagsByImage))
            }
        }
        groups = found
        isLoading = false
    }
}
