//
//  SessionsView.swift
//  Image Crawler
//

import SwiftUI

struct SessionsView: View {
    @State private var sessions: [SessionSummary] = []
    @State private var isLoading = true
    @State private var showingNewCrawl = false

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
                ForEach(sessions) { session in
                    NavigationLink(value: session) {
                        SessionRow(summary: session)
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

    private func deleteSessions(at offsets: IndexSet) {
        for index in offsets {
            SessionStore.delete(id: sessions[index].id)
        }
        sessions.remove(atOffsets: offsets)
    }
}

struct SessionRow: View {
    let summary: SessionSummary

    var body: some View {
        HStack(spacing: 12) {
            cover
            VStack(alignment: .leading, spacing: 4) {
                Text(summary.name)
                    .font(.headline)
                    .lineLimit(1)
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
