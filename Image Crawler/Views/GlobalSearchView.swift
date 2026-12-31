//
//  GlobalSearchView.swift
//  Image Crawler
//
//  Searches every saved session at once and groups the matches per session.
//

import SwiftUI

struct SessionSearchResult: Identifiable {
    let summary: SessionSummary
    let images: [ImageRecord]
    let pages: [PageRecord]

    var id: String { summary.id }

    var matchCount: Int { images.count + pages.count }
}

struct GlobalSearchView: View {
    @State private var searchText = ""
    @State private var results: [SessionSearchResult] = []
    @State private var isSearching = false

    private let thumbColumns = [GridItem(.adaptive(minimum: 84), spacing: 4, alignment: .top)]

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            content
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search images, tags and pages")
        .task(id: searchText) {
            await runSearch()
        }
    }

    @ViewBuilder
    private var content: some View {
        if query.isEmpty {
            ContentUnavailableView {
                Label("Search all sessions", systemImage: "magnifyingglass")
            } description: {
                Text("Find images by their address, source page or tags, and pages by their title or address.")
            }
        } else if isSearching && results.isEmpty {
            ProgressView()
        } else if results.isEmpty {
            ContentUnavailableView {
                Label("No matches", systemImage: "magnifyingglass")
            } description: {
                Text("Nothing in any session matches “\(query)”. Try another word or part of an address.")
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(results) { result in
                        sessionCard(result)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    private func sessionCard(_ result: SessionSearchResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(result.summary.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(result.matchCount) \(result.matchCount == 1 ? "match" : "matches")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if !result.pages.isEmpty {
                VStack(spacing: 8) {
                    ForEach(result.pages) { page in
                        NavigationLink {
                            SessionDetailView(summary: result.summary)
                        } label: {
                            pageMatchRow(page)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !result.images.isEmpty {
                LazyVGrid(columns: thumbColumns, spacing: 4) {
                    ForEach(result.images) { record in
                        NavigationLink {
                            SessionDetailView(summary: result.summary)
                        } label: {
                            GalleryThumb(record: record)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func pageMatchRow(_ page: PageRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(page.displayTitle)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            if page.hasTitle {
                Text(page.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func runSearch() async {
        let text = query
        guard !text.isEmpty else {
            results = []
            isSearching = false
            return
        }
        isSearching = true
        try? await Task.sleep(nanoseconds: 250_000_000)
        if Task.isCancelled { return }

        let summaries = await SessionStore.list()
        var found: [SessionSearchResult] = []
        for summary in summaries {
            if Task.isCancelled { return }
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let images = await database.searchImages(query: text)
            let pages = await database.searchPages(query: text)
            await database.close()
            if !images.isEmpty || !pages.isEmpty {
                found.append(SessionSearchResult(summary: summary, images: images, pages: pages))
            }
        }
        if Task.isCancelled { return }
        results = found
        isSearching = false
    }
}
