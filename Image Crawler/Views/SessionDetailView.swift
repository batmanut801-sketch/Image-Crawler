//
//  SessionDetailView.swift
//  Image Crawler
//

import SwiftUI

struct SessionDetailView: View {
    let summary: SessionSummary

    @State private var records: [ImageRecord] = []
    @State private var database: SessionDatabase?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var selected: ImageRecord?

    private let columns = [GridItem(.adaptive(minimum: 108), spacing: 4, alignment: .top)]

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            content
        }
        .navigationTitle(summary.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $selected) { record in
            if let database {
                ImageViewer(record: record, database: database)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView()
        } else if let loadError {
            ContentUnavailableView("Could not open session", systemImage: "exclamationmark.triangle", description: Text(loadError))
        } else if records.isEmpty {
            ContentUnavailableView("No images", systemImage: "photo.on.rectangle", description: Text("This crawl did not save any images."))
        } else {
            ScrollView {
                header
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(records) { record in
                        Button {
                            selected = record
                        } label: {
                            GalleryThumb(record: record)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 12)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !summary.startURL.isEmpty {
                Text(summary.startURL)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            Text("\(records.count) images · \(summary.pageCount) pages · \(summary.createdAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func load() async {
        do {
            let session = try await SessionStore.openExisting(id: summary.id)
            database = session.database
            records = await session.database.records()
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}
