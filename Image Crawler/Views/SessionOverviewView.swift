//
//  SessionOverviewView.swift
//  Image Crawler
//

import SwiftUI

struct SessionOverviewView: View {
    let summary: SessionSummary
    let database: SessionDatabase

    @State private var stats: SessionStats?
    @State private var isLoading = true

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if let stats {
                ScrollView {
                    VStack(spacing: 16) {
                        summaryCard(stats)
                        statusCard(stats)
                        depthCard(stats)
                        hostsCard(stats)
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView("No data", systemImage: "chart.bar", description: Text("This session has no statistics yet."))
            }
        }
        .navigationTitle("Overview")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    // MARK: - Cards

    private func summaryCard(_ stats: SessionStats) -> some View {
        HStack(spacing: 0) {
            statColumn(title: "Images", value: "\(stats.imageCount)")
            columnDivider
            statColumn(title: "Storage", value: byteText(stats.totalBytes))
            columnDivider
            statColumn(title: "Pages", value: "\(stats.pageCount)")
        }
        .padding(.vertical, 16)
        .background(cardBackground)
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

    private func statusCard(_ stats: SessionStats) -> some View {
        card(title: "Page results") {
            statusRow(label: "2xx success", count: stats.status2xx, color: Color.green)
            statusRow(label: "3xx redirect", count: stats.status3xx, color: Color.blue)
            statusRow(label: "4xx client error", count: stats.status4xx, color: Color.orange)
            statusRow(label: "5xx server error", count: stats.status5xx, color: Color.red)
            statusRow(label: "No response", count: stats.statusNone, color: Color.gray)
        }
    }

    private func statusRow(label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.subheadline)
            Spacer()
            Text("\(count)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(count == 0 ? Color.secondary : Color.primary)
        }
    }

    private func depthCard(_ stats: SessionStats) -> some View {
        card(title: "By link depth") {
            HStack {
                Text("Depth")
                    .frame(width: 56, alignment: .leading)
                Spacer()
                Text("Pages")
                    .frame(width: 64, alignment: .trailing)
                Text("Images")
                    .frame(width: 64, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            if stats.depthRows.isEmpty {
                Text("No pages crawled yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(stats.depthRows) { row in
                    HStack {
                        Text("\(row.depth)")
                            .frame(width: 56, alignment: .leading)
                        Spacer()
                        Text("\(row.pageCount)")
                            .frame(width: 64, alignment: .trailing)
                        Text("\(row.imageCount)")
                            .frame(width: 64, alignment: .trailing)
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                }
            }
        }
    }

    private func hostsCard(_ stats: SessionStats) -> some View {
        card(title: "Top image hosts") {
            if stats.topHosts.isEmpty {
                Text("No images downloaded yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let maxCount = stats.topHosts.map { $0.imageCount }.max() ?? 1
                ForEach(stats.topHosts) { entry in
                    HostBarRow(host: entry.host, count: entry.imageCount, maxCount: maxCount)
                }
            }
        }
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
        stats = await database.stats()
        isLoading = false
    }
}

struct HostBarRow: View {
    let host: String
    let count: Int
    let maxCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(host)
                    .font(.footnote)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text("\(count)")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(.tertiarySystemFill))
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: max(6, proxy.size.width * CGFloat(count) / CGFloat(max(maxCount, 1))))
                }
            }
            .frame(height: 6)
        }
    }
}
