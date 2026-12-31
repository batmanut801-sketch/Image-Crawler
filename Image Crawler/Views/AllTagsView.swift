//
//  AllTagsView.swift
//  Image Crawler
//
//  Every tag carried by images in any saved session, with the sessions that use it.
//

import SwiftUI

struct GlobalTagSession: Identifiable {
    let summary: SessionSummary
    let count: Int

    var id: String { summary.id }
}

struct GlobalTagGroup: Identifiable {
    let tag: String
    let sessions: [GlobalTagSession]

    var id: String { tag }

    var totalImages: Int {
        sessions.reduce(0) { $0 + $1.count }
    }
}

struct AllTagsView: View {
    @State private var groups: [GlobalTagGroup] = []
    @State private var isLoading = true
    @State private var searchText = ""

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredGroups: [GlobalTagGroup] {
        guard !query.isEmpty else { return groups }
        return groups.filter { $0.tag.lowercased().contains(query) }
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
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    if filteredGroups.isEmpty {
                        VStack(spacing: 12) {
                            Text("No tag matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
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
                        Spacer(minLength: 0)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredGroups) { group in
                                    tagCard(group)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
                }
            }
        }
        .navigationTitle("All tags")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tag")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No tags yet")
                .font(.headline)
            Text("Tags added to images in any session are gathered here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search tags", text: $searchText)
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

    private func tagCard(_ group: GlobalTagGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.tag)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(group.totalImages) \(group.totalImages == 1 ? "image" : "images") · \(group.sessions.count) \(group.sessions.count == 1 ? "session" : "sessions")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ForEach(group.sessions) { entry in
                if entry.id != group.sessions.first?.id {
                    Divider()
                }
                NavigationLink(value: entry.summary) {
                    HStack(spacing: 8) {
                        Text(entry.summary.name)
                            .font(.subheadline)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text("\(entry.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func load() async {
        let summaries = await SessionStore.list()
        var byTag: [String: [GlobalTagSession]] = [:]
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let counts = await database.tagCounts()
            await database.close()
            for entry in counts where entry.count > 0 {
                byTag[entry.tag, default: []].append(GlobalTagSession(summary: summary, count: entry.count))
            }
        }
        let found = byTag.map { tag, sessions in
            GlobalTagGroup(
                tag: tag,
                sessions: sessions.sorted { lhs, rhs in
                    if lhs.count != rhs.count { return lhs.count > rhs.count }
                    return lhs.summary.name.localizedCaseInsensitiveCompare(rhs.summary.name) == .orderedAscending
                }
            )
        }
        groups = found.sorted { lhs, rhs in
            if lhs.totalImages != rhs.totalImages { return lhs.totalImages > rhs.totalImages }
            return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
        }
        isLoading = false
    }
}
