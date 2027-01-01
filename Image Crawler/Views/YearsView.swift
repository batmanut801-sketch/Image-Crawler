//
//  YearsView.swift
//  Image Crawler
//
//  Crawls started per year over the last five years.
//

import SwiftUI

struct YearsView: View {
    private struct ActivityYear: Identifiable, Hashable {
        let year: Int
        let sessionCount: Int
        let imageCount: Int

        var id: Int { year }
    }

    @Environment(\.appAccentColor) private var accent

    @State private var years: [ActivityYear] = []
    @State private var isLoading = true
    @State private var selectedYear: ActivityYear?
    @State private var sharePayload: SharePayload?
    @State private var copiedNotice: String?
    @State private var compareBase: YearComparisonStats?
    @State private var pendingComparison: YearComparison?
    @State private var yearComparison: YearComparison?

    private var totalSessions: Int {
        years.reduce(0) { $0 + $1.sessionCount }
    }

    private var totalImages: Int {
        years.reduce(0) { $0 + $1.imageCount }
    }

    private var busiestSessionCount: Int {
        years.map { $0.sessionCount }.max() ?? 0
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if years.isEmpty {
                ContentUnavailableView {
                    Label("No activity", systemImage: "calendar")
                } description: {
                    Text("No crawls were started in the last five years.")
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        Text(summaryLine)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(years) { year in
                            yearCard(year)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Years")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isLoading && !years.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareYears()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share years")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            copyBreakdown()
                        } label: {
                            Label("Copy breakdown", systemImage: "doc.on.doc")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More actions")
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .overlay(alignment: .bottom) {
            if let copiedNotice {
                Text(copiedNotice)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .navigationDestination(item: $selectedYear) { year in
            SessionsView(initialYear: year.year)
        }
        .navigationDestination(item: $yearComparison) { pair in
            CompareYearsView(first: pair.first, second: pair.second)
        }
        .sheet(item: $compareBase, onDismiss: {
            if let pending = pendingComparison {
                pendingComparison = nil
                yearComparison = pending
            }
        }) { base in
            CompareYearsPicker(base: base, years: comparisonStats) { other in
                pendingComparison = YearComparison(first: base, second: other)
                compareBase = nil
            }
        }
        .task { await load() }
    }

    private func shareYears() {
        let listed = years
        guard !listed.isEmpty else { return }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("years.txt")
        do {
            try breakdownText().write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func copyBreakdown() {
        let listed = years
        guard !listed.isEmpty else { return }
        UIPasteboard.general.string = breakdownText()
        let message = "Breakdown copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func breakdownText() -> String {
        var lines: [String] = ["Image Crawler — years", ""]
        for year in years {
            let sessions = "\(year.sessionCount) \(year.sessionCount == 1 ? "session" : "sessions")"
            let images = "\(year.imageCount) \(year.imageCount == 1 ? "image" : "images")"
            lines.append("\(String(year.year))\t\(sessions)\t\(images)")
        }
        return lines.joined(separator: "\n").appending("\n")
    }

    private var summaryLine: String {
        let sessions = "\(totalSessions) \(totalSessions == 1 ? "session" : "sessions")"
        let images = "\(totalImages) \(totalImages == 1 ? "image" : "images")"
        return "\(sessions) started · \(images) added in the last 5 years"
    }

    private func yearCard(_ year: ActivityYear) -> some View {
        Button {
            selectedYear = year
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(String(year.year))
                    .font(.headline)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(year.sessionCount == 1 ? "1 session started" : "\(year.sessionCount) sessions started")
                        Text(year.imageCount == 1 ? "1 image added" : "\(year.imageCount) images added")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    Spacer(minLength: 8)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color(.tertiarySystemFill))
                            Capsule()
                                .fill(accent)
                                .frame(width: max(6, proxy.size.width * CGFloat(year.sessionCount) / CGFloat(max(busiestSessionCount, 1))))
                        }
                    }
                    .frame(width: 90, height: 6)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                compareBase = comparisonStats(for: year)
            } label: {
                Label("Compare with…", systemImage: "rectangle.split.2x1")
            }
        }
    }

    private var comparisonStats: [YearComparisonStats] {
        let currentYear = Calendar.current.component(.year, from: Date())
        return (0..<5).compactMap { offset in
            let year = currentYear - offset
            let entry = years.first { $0.year == year }
            return YearComparisonStats(year: year, sessions: entry?.sessionCount ?? 0, images: entry?.imageCount ?? 0)
        }
    }

    private func comparisonStats(for year: ActivityYear) -> YearComparisonStats {
        YearComparisonStats(year: year.year, sessions: year.sessionCount, images: year.imageCount)
    }

    private func load() async {
        let summaries = await SessionStore.list()
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        var counts: [Int: (sessions: Int, images: Int)] = [:]
        for summary in summaries {
            let year = calendar.component(.year, from: summary.createdAt)
            guard year <= currentYear, year > currentYear - 5 else { continue }
            var entry = counts[year] ?? (0, 0)
            entry.sessions += 1
            entry.images += summary.imageCount
            counts[year] = entry
        }
        years = counts.keys
            .sorted(by: >)
            .map { year in
                let entry = counts[year] ?? (0, 0)
                return ActivityYear(year: year, sessionCount: entry.sessions, imageCount: entry.images)
            }
        isLoading = false
    }
}
