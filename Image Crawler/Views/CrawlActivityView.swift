//
//  CrawlActivityView.swift
//  Image Crawler
//
//  Crawls started per day over the last two weeks.
//

import SwiftUI

struct CrawlActivityView: View {
    private struct ActivityDay: Identifiable, Hashable {
        let date: Date
        let sessionCount: Int
        let imageCount: Int

        var id: Date { date }
    }

    @Environment(\.appAccentColor) private var accent

    @State private var days: [ActivityDay] = []
    @State private var isLoading = true
    @State private var selectedDay: ActivityDay?
    @State private var sharePayload: SharePayload?
    @State private var copiedNotice: String?
    @State private var showingMonths = false

    private var totalSessions: Int {
        days.reduce(0) { $0 + $1.sessionCount }
    }

    private var totalImages: Int {
        days.reduce(0) { $0 + $1.imageCount }
    }

    private var busiestSessionCount: Int {
        days.map { $0.sessionCount }.max() ?? 0
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if days.isEmpty {
                ContentUnavailableView {
                    Label("No activity", systemImage: "calendar")
                } description: {
                    Text("No crawls were started in the last fourteen days.")
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        Text(summaryLine)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(days) { day in
                            dayCard(day)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Months") {
                    showingMonths = true
                }
            }
            if !isLoading && !days.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareActivity()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share activity")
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
        .navigationDestination(item: $selectedDay) { day in
            SessionsView(initialDay: day.date)
        }
        .navigationDestination(isPresented: $showingMonths) {
            MonthsView()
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

    private func shareActivity() {
        let listed = days
        guard !listed.isEmpty else { return }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("activity.txt")
        do {
            try breakdownText().write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func copyBreakdown() {
        let listed = days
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
        var lines: [String] = ["Image Crawler — activity", ""]
        for day in days {
            let date = day.date.formatted(date: .abbreviated, time: .omitted)
            let sessions = "\(day.sessionCount) \(day.sessionCount == 1 ? "session" : "sessions")"
            let images = "\(day.imageCount) \(day.imageCount == 1 ? "image" : "images")"
            lines.append("\(date)\t\(sessions)\t\(images)")
        }
        return lines.joined(separator: "\n").appending("\n")
    }

    private var summaryLine: String {
        let sessions = "\(totalSessions) \(totalSessions == 1 ? "session" : "sessions")"
        let images = "\(totalImages) \(totalImages == 1 ? "image" : "images")"
        return "\(sessions) started · \(images) added in the last 14 days"
    }

    private func dayCard(_ day: ActivityDay) -> some View {
        Button {
            selectedDay = day
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(day.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.headline)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.sessionCount == 1 ? "1 session started" : "\(day.sessionCount) sessions started")
                        Text(day.imageCount == 1 ? "1 image added" : "\(day.imageCount) images added")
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
                                .frame(width: max(6, proxy.size.width * CGFloat(day.sessionCount) / CGFloat(max(busiestSessionCount, 1))))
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
    }

    private func load() async {
        let summaries = await SessionStore.list()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var counts: [Date: (sessions: Int, images: Int)] = [:]
        for summary in summaries {
            let day = calendar.startOfDay(for: summary.createdAt)
            guard let dayDelta = calendar.dateComponents([.day], from: day, to: today).day,
                  dayDelta >= 0, dayDelta < 14 else { continue }
            var entry = counts[day] ?? (0, 0)
            entry.sessions += 1
            entry.images += summary.imageCount
            counts[day] = entry
        }
        days = counts.keys
            .sorted(by: >)
            .map { date in
                let entry = counts[date] ?? (0, 0)
                return ActivityDay(date: date, sessionCount: entry.sessions, imageCount: entry.images)
            }
        isLoading = false
    }
}
