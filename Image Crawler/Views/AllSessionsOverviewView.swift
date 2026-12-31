//
//  AllSessionsOverviewView.swift
//  Image Crawler
//
//  Totals across every saved session.
//

import SwiftUI

struct AllSessionsOverview {
    let sessionCount: Int
    let totalImages: Int
    let totalBytes: Int
    let duplicatesSkipped: Int
    let rankedSessions: [SessionSummary]
    let topHosts: [SessionStats.HostCount]
}

struct AllSessionsOverviewView: View {
    @State private var overview: AllSessionsOverview?
    @State private var isLoading = true

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if let overview, overview.sessionCount > 0 {
                ScrollView {
                    VStack(spacing: 16) {
                        summaryCard(overview)
                        sessionsCard(overview)
                        hostsCard(overview)
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView {
                    Label("No sessions yet", systemImage: "chart.bar.xaxis")
                } description: {
                    Text("Start a crawl and its totals will show up here.")
                }
            }
        }
        .navigationTitle("All sessions")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func summaryCard(_ overview: AllSessionsOverview) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                statColumn(title: "Sessions", value: "\(overview.sessionCount)")
                columnDivider
                statColumn(title: "Images", value: "\(overview.totalImages)")
                columnDivider
                statColumn(title: "Storage", value: byteText(overview.totalBytes))
            }
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "square.on.square")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Duplicates skipped")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("\(overview.duplicatesSkipped)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private func sessionsCard(_ overview: AllSessionsOverview) -> some View {
        card(title: "Sessions by images") {
            if overview.rankedSessions.isEmpty {
                Text("No sessions saved yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let maxCount = overview.rankedSessions.map { $0.imageCount }.max() ?? 1
                ForEach(overview.rankedSessions) { summary in
                    HostBarRow(host: summary.name, count: summary.imageCount, maxCount: max(maxCount, 1))
                }
            }
        }
    }

    private func hostsCard(_ overview: AllSessionsOverview) -> some View {
        card(title: "Top image hosts") {
            if overview.topHosts.isEmpty {
                Text("No images downloaded yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let maxCount = overview.topHosts.map { $0.imageCount }.max() ?? 1
                ForEach(overview.topHosts) { entry in
                    HostBarRow(host: entry.host, count: entry.imageCount, maxCount: max(maxCount, 1))
                }
            }
        }
    }

    private var columnDivider: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(width: 1, height: 36)
    }

    private func statColumn(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func card<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func load() async {
        let summaries = await SessionStore.list()
        var totalImages = 0
        var totalBytes = 0
        var duplicates = 0
        var hosts: [String: Int] = [:]

        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let stats = await database.stats()
            let sessionHosts = await database.hostCounts()
            await database.close()
            totalImages += stats.imageCount
            totalBytes += stats.totalBytes
            duplicates += stats.duplicatesSkipped
            for (host, count) in sessionHosts {
                hosts[host, default: 0] += count
            }
        }

        let ranked = summaries.sorted { $0.imageCount != $1.imageCount ? $0.imageCount > $1.imageCount : $0.createdAt > $1.createdAt }
        let topHosts = hosts
            .map { SessionStats.HostCount(host: $0.key, imageCount: $0.value) }
            .sorted { $0.imageCount != $1.imageCount ? $0.imageCount > $1.imageCount : $0.host < $1.host }
            .prefix(5)

        overview = AllSessionsOverview(
            sessionCount: summaries.count,
            totalImages: totalImages,
            totalBytes: totalBytes,
            duplicatesSkipped: duplicates,
            rankedSessions: ranked,
            topHosts: Array(topHosts)
        )
        isLoading = false
    }
}
