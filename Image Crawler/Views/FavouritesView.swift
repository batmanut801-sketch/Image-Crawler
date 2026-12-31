//
//  FavouritesView.swift
//  Image Crawler
//
//  Every starred image across all saved sessions, grouped by session.
//

import SwiftUI

struct FavouriteGroup: Identifiable {
    let summary: SessionSummary
    let images: [ImageRecord]

    var id: String { summary.id }
}

struct ViewerRequest: Identifiable {
    let id = UUID()
    let records: [ImageRecord]
    let initialID: Int64
    let database: SessionDatabase
}

struct FavouritesView: View {
    @State private var groups: [FavouriteGroup] = []
    @State private var isLoading = true
    @State private var viewerRequest: ViewerRequest?

    private let thumbColumns = [GridItem(.adaptive(minimum: 84), spacing: 4, alignment: .top)]

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if groups.isEmpty {
                ContentUnavailableView {
                    Label("No favourites yet", systemImage: "star")
                } description: {
                    Text("Star an image in the full-screen viewer or from selection mode and it will show up here.")
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(groups) { group in
                            sessionCard(group)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
        }
        .navigationTitle("Favourites")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $viewerRequest, onDismiss: {
            Task { await load() }
        }) { request in
            ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
        }
    }

    private func sessionCard(_ group: FavouriteGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.summary.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(group.images.count) starred")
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

    private func open(_ record: ImageRecord, in group: FavouriteGroup) {
        let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        viewerRequest = ViewerRequest(records: group.images, initialID: record.id, database: database)
    }

    private func load() async {
        let summaries = await SessionStore.list()
        var found: [FavouriteGroup] = []
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let starred = await database.favouriteImages()
            await database.close()
            if !starred.isEmpty {
                found.append(FavouriteGroup(summary: summary, images: starred))
            }
        }
        groups = found
        isLoading = false
    }
}
