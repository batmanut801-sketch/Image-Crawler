//
//  PageDetailView.swift
//  Image Crawler
//

import SwiftUI

struct PageDetailView: View {
    let page: PageRecord
    let database: SessionDatabase

    @State private var records: [ImageRecord] = []
    @State private var isLoading = true
    @State private var selected: ImageRecord?
    @State private var browserTarget: BrowserTarget?

    private let columns = [GridItem(.adaptive(minimum: 108), spacing: 4, alignment: .top)]

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            content
        }
        .navigationTitle("Page images")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if let url = URL(string: page.url) {
                        browserTarget = BrowserTarget(url: url)
                    }
                } label: {
                    Image(systemName: "globe")
                }
                .accessibilityLabel("Open in browser")
            }
        }
        .task { await load() }
        .sheet(item: $selected) { record in
            ImageViewer(records: records, initialID: record.id, database: database)
        }
        .sheet(item: $browserTarget) { target in
            SafariView(url: target.url)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView()
        } else if records.isEmpty {
            ContentUnavailableView("No images", systemImage: "photo.on.rectangle", description: Text("No images were saved from this page."))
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
        VStack(alignment: .leading, spacing: 8) {
            if page.hasTitle, let title = page.title {
                Text(title)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                Text(page.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
            } else {
                Text(page.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
            }
            HStack(spacing: 6) {
                chip(icon: "arrow.down.right", text: "Depth \(page.depth)")
                chip(icon: "number", text: page.status == 0 ? "No response" : "HTTP \(page.status)")
                chip(icon: "photo", text: "\(records.count) images")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func chip(icon: String, text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(.tertiarySystemFill), in: Capsule())
    }

    private func load() async {
        records = await database.images(sourcePage: page.url)
        isLoading = false
    }
}
