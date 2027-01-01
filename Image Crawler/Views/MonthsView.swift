//
//  MonthsView.swift
//  Image Crawler
//
//  Crawls started per month over the last year.
//

import SwiftUI

struct MonthsView: View {
    private struct ActivityMonth: Identifiable, Hashable {
        let month: Date
        let sessionCount: Int
        let imageCount: Int

        var id: Date { month }
    }

    @Environment(\.appAccentColor) private var accent

    @State private var months: [ActivityMonth] = []
    @State private var isLoading = true
    @State private var selectedMonth: ActivityMonth?
    @State private var sharePayload: SharePayload?
    @State private var copiedNotice: String?
    @State private var compareBase: MonthComparisonStats?
    @State private var pendingComparison: MonthComparison?
    @State private var monthComparison: MonthComparison?
    @State private var showingYears = false

    private var totalSessions: Int {
        months.reduce(0) { $0 + $1.sessionCount }
    }

    private var totalImages: Int {
        months.reduce(0) { $0 + $1.imageCount }
    }

    private var busiestSessionCount: Int {
        months.map { $0.sessionCount }.max() ?? 0
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if months.isEmpty {
                ContentUnavailableView {
                    Label("No activity", systemImage: "calendar")
                } description: {
                    Text("No crawls were started in the last twelve months.")
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        Text(summaryLine)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(months) { month in
                            monthCard(month)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Months")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Years") {
                    showingYears = true
                }
            }
            if !isLoading && !months.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareMonths()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share months")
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
        .navigationDestination(item: $selectedMonth) { month in
            SessionsView(initialMonth: month.month)
        }
        .navigationDestination(item: $monthComparison) { pair in
            CompareMonthsView(first: pair.first, second: pair.second)
        }
        .navigationDestination(isPresented: $showingYears) {
            YearsView()
        }
        .sheet(item: $compareBase, onDismiss: {
            if let pending = pendingComparison {
                pendingComparison = nil
                monthComparison = pending
            }
        }) { base in
            CompareMonthsPicker(base: base, months: comparisonStats) { other in
                pendingComparison = MonthComparison(first: base, second: other)
                compareBase = nil
            }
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
        .task { await load() }
    }

    private func shareMonths() {
        let listed = months
        guard !listed.isEmpty else { return }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("months.txt")
        do {
            try breakdownText().write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func copyBreakdown() {
        let listed = months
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
        var lines: [String] = ["Image Crawler — months", ""]
        for month in months {
            let name = month.month.formatted(.dateTime.month(.wide).year())
            let sessions = "\(month.sessionCount) \(month.sessionCount == 1 ? "session" : "sessions")"
            let images = "\(month.imageCount) \(month.imageCount == 1 ? "image" : "images")"
            lines.append("\(name)\t\(sessions)\t\(images)")
        }
        return lines.joined(separator: "\n").appending("\n")
    }

    private var summaryLine: String {
        let sessions = "\(totalSessions) \(totalSessions == 1 ? "session" : "sessions")"
        let images = "\(totalImages) \(totalImages == 1 ? "image" : "images")"
        return "\(sessions) started · \(images) added in the last 12 months"
    }

    private func monthCard(_ month: ActivityMonth) -> some View {
        Button {
            selectedMonth = month
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(month.month.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(month.sessionCount == 1 ? "1 session started" : "\(month.sessionCount) sessions started")
                        Text(month.imageCount == 1 ? "1 image added" : "\(month.imageCount) images added")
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
                                .frame(width: max(6, proxy.size.width * CGFloat(month.sessionCount) / CGFloat(max(busiestSessionCount, 1))))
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
                compareBase = comparisonStats(for: month)
            } label: {
                Label("Compare with…", systemImage: "rectangle.split.2x1")
            }
        }
    }

    private var comparisonStats: [MonthComparisonStats] {
        let calendar = Calendar.current
        let currentMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
        return (0..<12).compactMap { offset in
            guard let month = calendar.date(byAdding: .month, value: -offset, to: currentMonth),
                  let start = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) else { return nil }
            let entry = months.first { $0.month == start }
            return MonthComparisonStats(month: start, sessions: entry?.sessionCount ?? 0, images: entry?.imageCount ?? 0)
        }
    }

    private func comparisonStats(for month: ActivityMonth) -> MonthComparisonStats {
        MonthComparisonStats(month: month.month, sessions: month.sessionCount, images: month.imageCount)
    }

    private func load() async {
        let summaries = await SessionStore.list()
        let calendar = Calendar.current
        let currentMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
        var counts: [Date: (sessions: Int, images: Int)] = [:]
        for summary in summaries {
            guard let month = calendar.date(from: calendar.dateComponents([.year, .month], from: summary.createdAt)) else { continue }
            guard let monthDelta = calendar.dateComponents([.month], from: month, to: currentMonth).month,
                  monthDelta >= 0, monthDelta < 12 else { continue }
            var entry = counts[month] ?? (0, 0)
            entry.sessions += 1
            entry.images += summary.imageCount
            counts[month] = entry
        }
        months = counts.keys
            .sorted(by: >)
            .map { month in
                let entry = counts[month] ?? (0, 0)
                return ActivityMonth(month: month, sessionCount: entry.sessions, imageCount: entry.images)
            }
        isLoading = false
    }
}
