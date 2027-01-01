//
//  UntaggedImagesView.swift
//  Image Crawler
//
//  Lists the images with no tags across every session, grouped by session,
//  with each row opening its session.
//

import SwiftUI
import UIKit

struct UntaggedImagesView: View {
    private struct SessionUntagged: Identifiable {
        let summary: SessionSummary
        let images: [ImageRecord]

        var id: String { summary.id }
    }

    @State private var groups: [SessionUntagged] = []
    @State private var isLoading = true
    @State private var openSession: SessionSummary?
    @State private var searchText = ""

    private var totalCount: Int {
        groups.reduce(0) { $0 + $1.images.count }
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredGroups: [SessionUntagged] {
        guard !query.isEmpty else { return groups }
        return groups.compactMap { group -> SessionUntagged? in
            if group.summary.name.lowercased().contains(query) {
                return group
            }
            let matched = group.images.filter { $0.url.lowercased().contains(query) }
            guard !matched.isEmpty else { return nil }
            return SessionUntagged(summary: group.summary, images: matched)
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
                    headerCard
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                    List {
                        if filteredGroups.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        } else {
                            ForEach(filteredGroups) { group in
                                sessionCard(group)
                                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
        }
        .navigationTitle("Untagged images")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search images or sessions")
        .navigationDestination(item: $openSession) { summary in
            SessionDetailView(summary: summary)
        }
        .task { await load() }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Every image has a tag", systemImage: "tag")
        } description: {
            Text("Images with no tags show up here so they can be reviewed and given tags.")
        }
    }

    private var headerCard: some View {
        HStack(spacing: 16) {
            headerStat(title: "Untagged", value: "\(totalCount)")
            Divider()
                .frame(height: 34)
            headerStat(title: "Sessions", value: "\(groups.count)")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func headerStat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sessionCard(_ group: SessionUntagged) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(group.summary.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(group.images.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                    .accessibilityLabel("\(group.images.count) \(group.images.count == 1 ? "untagged image" : "untagged images")")
            }
            ForEach(Array(group.images.enumerated()), id: \.element.id) { index, record in
                if index > 0 {
                    Divider()
                }
                Button {
                    openSession = group.summary
                } label: {
                    row(record)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func row(_ record: ImageRecord) -> some View {
        HStack(spacing: 12) {
            thumbnail(for: record)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(record.width) × \(record.height)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                if let host = hostText(record) {
                    Text(host)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(record.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private func hostText(_ record: ImageRecord) -> String? {
        guard let host = URL(string: record.url)?.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private func thumbnail(for record: ImageRecord) -> some View {
        Group {
            if !record.thumbData.isEmpty, let image = UIImage(data: record.thumbData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(.tertiarySystemFill)
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @MainActor
    private func load() async {
        let summaries = await SessionStore.list()
        var found: [SessionUntagged] = []
        for summary in summaries {
            let url = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: url) else { continue }
            let records = await database.records()
            let tags = await database.allImageTags()
            await database.close()
            let untagged = records.filter { (tags[$0.id] ?? []).isEmpty }
            if !untagged.isEmpty {
                found.append(SessionUntagged(summary: summary, images: untagged))
            }
        }
        groups = found
        isLoading = false
    }
}
