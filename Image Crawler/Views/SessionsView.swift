//
//  SessionsView.swift
//  Image Crawler
//

import SwiftUI

struct SessionsView: View {
    enum SessionSort: String, CaseIterable, Identifiable {
        case newest = "Newest first"
        case oldest = "Oldest first"
        case name = "Name A–Z"
        case mostImages = "Most images"

        var id: String { rawValue }
    }

    @State private var sessions: [SessionSummary] = []
    @State private var sort: SessionSort = .newest
    @State private var isLoading = true
    @State private var showingNewCrawl = false

    private var sortedSessions: [SessionSummary] {
        let ordered: [SessionSummary]
        switch sort {
        case .newest:
            ordered = sessions.sorted { $0.createdAt > $1.createdAt }
        case .oldest:
            ordered = sessions.sorted { $0.createdAt < $1.createdAt }
        case .name:
            ordered = sessions.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .mostImages:
            ordered = sessions.sorted { $0.imageCount != $1.imageCount ? $0.imageCount > $1.imageCount : $0.createdAt > $1.createdAt }
        }
        return ordered.filter { $0.pinned } + ordered.filter { !$0.pinned }
    }

    var body: some View {
        List {
            if isLoading && sessions.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowBackground(Color.clear)
            } else if sessions.isEmpty {
                ContentUnavailableView {
                    Label("No crawls yet", systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text("Start a crawl with the plus button. Every session is stored in its own database, so you can come back to its images anytime.")
                } actions: {
                    Button("New Crawl") {
                        showingNewCrawl = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                ForEach(sortedSessions) { session in
                    NavigationLink(value: session) {
                        SessionRow(summary: session)
                    }
                    .contextMenu {
                        Button {
                            Task { await togglePinned(session) }
                        } label: {
                            Label(session.pinned ? "Unpin" : "Pin", systemImage: session.pinned ? "pin.slash" : "pin")
                        }
                    }
                }
                .onDelete(perform: deleteSessions)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Crawls")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    GlobalSearchView()
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel("Search")
            }
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    FavouritesView()
                } label: {
                    Image(systemName: "star")
                }
                .accessibilityLabel("Favourites")
            }
            if !sessions.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(SessionSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort crawls")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingNewCrawl = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New crawl")
            }
        }
        .navigationDestination(for: SessionSummary.self) { summary in
            SessionDetailView(summary: summary)
        }
        .sheet(isPresented: $showingNewCrawl, onDismiss: {
            Task { await reload() }
        }) {
            NewCrawlView()
        }
        .onAppear {
            Task { await reload() }
        }
        .refreshable {
            await reload()
        }
    }

    @MainActor
    private func reload() async {
        sessions = await SessionStore.list()
        isLoading = false
    }

    @MainActor
    private func togglePinned(_ session: SessionSummary) async {
        await SessionStore.setPinned(id: session.id, pinned: !session.pinned)
        await reload()
    }

    private func deleteSessions(at offsets: IndexSet) {
        let ordered = sortedSessions
        let ids = offsets.map { ordered[$0].id }
        for id in ids {
            SessionStore.delete(id: id)
        }
        let removed = Set(ids)
        sessions.removeAll { removed.contains($0.id) }
    }
}

struct SessionRow: View {
    let summary: SessionSummary

    var body: some View {
        HStack(spacing: 12) {
            cover
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if summary.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Pinned")
                    }
                    Text(summary.name)
                        .font(.headline)
                        .lineLimit(1)
                }
                Text(summary.host)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Label("\(summary.imageCount) images", systemImage: "photo")
                    Text("·")
                    Text(summary.createdAt, style: .date)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var cover: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(0.12))
            if let data = summary.coverThumb, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
