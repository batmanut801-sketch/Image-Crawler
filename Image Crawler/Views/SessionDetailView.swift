//
//  SessionDetailView.swift
//  Image Crawler
//

import SwiftUI

struct SessionDetailView: View {
    enum ViewMode: String, CaseIterable, Identifiable {
        case images = "Images"
        case pages = "Pages"

        var id: String { rawValue }
    }

    let summary: SessionSummary

    @State private var records: [ImageRecord] = []
    @State private var pages: [PageRecord] = []
    @State private var database: SessionDatabase?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var mode: ViewMode = .images
    @State private var selected: ImageRecord?
    @State private var selectedPage: PageRecord?
    @State private var browserTarget: BrowserTarget?

    private let columns = [GridItem(.adaptive(minimum: 108), spacing: 4, alignment: .top)]

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            content
        }
        .navigationTitle(summary.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .navigationDestination(item: $selectedPage) { page in
            if let database {
                PageDetailView(page: page, database: database)
            }
        }
        .sheet(item: $selected) { record in
            if let database {
                ImageViewer(record: record, database: database)
            }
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
        } else if let loadError {
            ContentUnavailableView("Could not open session", systemImage: "exclamationmark.triangle", description: Text(loadError))
        } else if records.isEmpty && pages.isEmpty {
            ContentUnavailableView("Nothing saved", systemImage: "photo.on.rectangle", description: Text("This crawl did not save any pages or images."))
        } else {
            VStack(spacing: 0) {
                header
                Picker("View", selection: $mode) {
                    ForEach(ViewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                switch mode {
                case .images:
                    if records.isEmpty {
                        ContentUnavailableView("No images", systemImage: "photo.on.rectangle", description: Text("This crawl did not save any images."))
                    } else {
                        imagesTab
                    }
                case .pages:
                    if pages.isEmpty {
                        ContentUnavailableView("No pages", systemImage: "doc.text", description: Text("This crawl did not record any pages."))
                    } else {
                        pagesTab
                    }
                }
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
            Text("\(records.count) images · \(pages.count) pages · \(summary.createdAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var imagesTab: some View {
        ScrollView {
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

    private var pagesTab: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(pages) { page in
                    Button {
                        open(page)
                    } label: {
                        PageRow(page: page)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
    }

    private func open(_ page: PageRecord) {
        guard let url = URL(string: page.url) else { return }
        if page.imageCount > 0 {
            selectedPage = page
        } else {
            browserTarget = BrowserTarget(url: url)
        }
    }

    private func load() async {
        do {
            let session = try await SessionStore.openExisting(id: summary.id)
            database = session.database
            records = await session.database.records()
            pages = await session.database.pages()
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}

struct PageRow: View {
    let page: PageRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(page.url)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.leading)
            HStack(spacing: 6) {
                badge(icon: "arrow.down.right", text: "Depth \(page.depth)", color: Color.secondary)
                badge(icon: "number", text: page.status == 0 ? "No response" : "HTTP \(page.status)", color: statusColor)
                badge(icon: "photo", text: "\(page.imageCount)", color: page.imageCount > 0 ? Color.accentColor : Color.secondary)
                Spacer(minLength: 0)
                Image(systemName: page.imageCount > 0 ? "chevron.right" : "globe")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var statusColor: Color {
        switch page.status {
        case 200..<300: return Color.green
        case 300..<400: return Color.orange
        case 400..<600: return Color.red
        default: return Color.secondary
        }
    }

    private func badge(icon: String, text: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}
