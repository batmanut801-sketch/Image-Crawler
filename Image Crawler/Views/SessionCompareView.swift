//
//  SessionCompareView.swift
//  Image Crawler
//
//  Two saved sessions compared side by side, one card per metric with the
//  larger value highlighted.
//

import SwiftUI

struct SessionComparison: Identifiable, Hashable {
    let first: SessionSummary
    let second: SessionSummary

    var id: String { "\(first.id)-\(second.id)" }
}

struct CompareSessionPicker: View {
    let base: SessionSummary
    let sessions: [SessionSummary]
    let onPick: (SessionSummary) -> Void

    @Environment(\.dismiss) private var dismiss

    private var candidates: [SessionSummary] {
        sessions.filter { $0.id != base.id }
    }

    var body: some View {
        NavigationStack {
            List {
                if candidates.isEmpty {
                    Text("Save another session to compare with this one.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(candidates) { session in
                        Button {
                            onPick(session)
                        } label: {
                            SessionRow(summary: session)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Compare with")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct SessionCompareView: View {
    let first: SessionSummary
    let second: SessionSummary

    @Environment(\.appAccentColor) private var accent

    @State private var firstStats: SessionStats?
    @State private var secondStats: SessionStats?
    @State private var firstPagesWithImages = 0
    @State private var secondPagesWithImages = 0
    @State private var isLoading = true

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if let firstStats, let secondStats {
                ScrollView {
                    VStack(spacing: 12) {
                        headerRow
                        metricCard("Images", first: firstStats.imageCount, second: secondStats.imageCount) {
                            "\($0)"
                        }
                        metricCard("Storage", first: firstStats.totalBytes, second: secondStats.totalBytes) {
                            ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
                        }
                        metricCard("Pages", first: firstStats.pageCount, second: secondStats.pageCount) {
                            "\($0)"
                        }
                        metricCard("Pages with 2xx success", first: firstStats.status2xx, second: secondStats.status2xx) {
                            "\($0)"
                        }
                        metricCard("Pages with 3xx redirect", first: firstStats.status3xx, second: secondStats.status3xx) {
                            "\($0)"
                        }
                        metricCard("Pages with 4xx client error", first: firstStats.status4xx, second: secondStats.status4xx) {
                            "\($0)"
                        }
                        metricCard("Pages with 5xx server error", first: firstStats.status5xx, second: secondStats.status5xx) {
                            "\($0)"
                        }
                        metricCard("Pages with no response", first: firstStats.statusNone, second: secondStats.statusNone) {
                            "\($0)"
                        }
                        metricCard("Pages with images", first: firstPagesWithImages, second: secondPagesWithImages) {
                            "\($0)"
                        }
                        metricCard("Duplicates skipped", first: firstStats.duplicatesSkipped, second: secondStats.duplicatesSkipped) {
                            "\($0)"
                        }
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView("No data", systemImage: "chart.bar", description: Text("These sessions have no statistics yet."))
            }
        }
        .navigationTitle("Compare sessions")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            Text(first.name)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
            Text(second.name)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func metricCard(_ title: String, first firstValue: Int, second secondValue: Int, format: (Int) -> String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                valueText(format(firstValue), isHigher: firstValue > secondValue)
                valueText(format(secondValue), isHigher: secondValue > firstValue)
            }
            if firstValue == secondValue {
                Text("Equal in both sessions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func valueText(_ text: String, isHigher: Bool) -> some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(isHigher ? accent : Color.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
    }

    private func load() async {
        if let database = try? SessionDatabase(fileURL: SessionStore.directory(for: first.id).appendingPathComponent(SessionStore.databaseFileName)) {
            firstStats = await database.stats()
            firstPagesWithImages = await database.pages().filter { $0.imageCount > 0 }.count
            await database.close()
        }
        if let database = try? SessionDatabase(fileURL: SessionStore.directory(for: second.id).appendingPathComponent(SessionStore.databaseFileName)) {
            secondStats = await database.stats()
            secondPagesWithImages = await database.pages().filter { $0.imageCount > 0 }.count
            await database.close()
        }
        isLoading = false
    }
}
