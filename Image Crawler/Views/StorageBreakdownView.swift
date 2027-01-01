//
//  StorageBreakdownView.swift
//  Image Crawler
//
//  Shows how much space the app uses: the total across all sessions, then
//  each session sorted by size with its share and captions.
//

import SwiftUI

struct StorageBreakdownView: View {
    @Environment(\.appAccentColor) private var accent

    @State private var sessions: [SessionSummary] = []
    @State private var isLoading = true

    private struct Row: Identifiable {
        let summary: SessionSummary
        let totalBytes: Int

        var id: String { summary.id }
    }

    private var rows: [Row] {
        sessions
            .map { Row(summary: $0, totalBytes: max(0, $0.storageBytes) + max(0, $0.deletedBytes)) }
            .sorted { lhs, rhs in
                if lhs.totalBytes != rhs.totalBytes { return lhs.totalBytes > rhs.totalBytes }
                return lhs.summary.createdAt > rhs.summary.createdAt
            }
    }

    private var totalBytes: Int {
        rows.reduce(0) { $0 + $1.totalBytes }
    }

    private var totalImages: Int {
        sessions.reduce(0) { $0 + $1.imageCount }
    }

    private var totalDeleted: Int {
        sessions.reduce(0) { $0 + $1.deletedCount }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if rows.isEmpty {
                ContentUnavailableView {
                    Label("No sessions yet", systemImage: "internaldrive")
                } description: {
                    Text("Sessions you crawl are stored here, and their size shows up on this screen once there are some.")
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        headerCard
                        ForEach(rows) { row in
                            sessionCard(row)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Total storage")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(byteText(totalBytes))
                .font(.system(size: 34, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(breakdownText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var breakdownText: String {
        "\(totalImages) \(totalImages == 1 ? "image" : "images") · \(totalDeleted) recently deleted · \(sessions.count) \(sessions.count == 1 ? "session" : "sessions")"
    }

    private func sessionCard(_ row: Row) -> some View {
        NavigationLink {
            SessionDetailView(summary: row.summary)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(row.summary.name)
                        .font(.headline)
                        .lineLimit(1)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color(.tertiarySystemFill))
                            Capsule()
                                .fill(accent)
                                .frame(width: barWidth(share: share(of: row), in: proxy.size.width))
                        }
                    }
                    .frame(height: 5)
                    Text(captionText(row))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(row.summary.name), \(byteText(row.totalBytes)), \(row.summary.imageCount) \(row.summary.imageCount == 1 ? "image" : "images")")
    }

    private func share(of row: Row) -> Double {
        guard totalBytes > 0 else { return 0 }
        return Double(row.totalBytes) / Double(totalBytes)
    }

    private func barWidth(share: Double, in width: CGFloat) -> CGFloat {
        guard width > 0, share > 0 else { return 0 }
        return max(4, min(width, width * CGFloat(share)))
    }

    private func captionText(_ row: Row) -> String {
        var parts: [String] = []
        parts.append("\(row.summary.imageCount) \(row.summary.imageCount == 1 ? "image" : "images")")
        parts.append(byteText(row.summary.storageBytes))
        if row.summary.deletedBytes > 0 {
            parts.append("\(byteText(row.summary.deletedBytes)) recently deleted")
        }
        return parts.joined(separator: " · ")
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    @MainActor
    private func load() async {
        sessions = await SessionStore.list()
        isLoading = false
    }
}
