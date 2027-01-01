//
//  CompareMonthsView.swift
//  Image Crawler
//
//  Two months of activity compared side by side, one card per metric with the
//  larger value highlighted.
//

import SwiftUI

struct MonthComparisonStats: Identifiable, Hashable {
    let month: Date
    let sessions: Int
    let images: Int

    var id: Date { month }

    var name: String {
        month.formatted(.dateTime.month(.wide).year())
    }

    var averageImages: Double {
        sessions > 0 ? Double(images) / Double(sessions) : 0
    }
}

struct MonthComparison: Identifiable, Hashable {
    let first: MonthComparisonStats
    let second: MonthComparisonStats

    var id: String { "\(first.month.timeIntervalSince1970)-\(second.month.timeIntervalSince1970)" }
}

struct CompareMonthsPicker: View {
    let base: MonthComparisonStats
    let months: [MonthComparisonStats]
    let onPick: (MonthComparisonStats) -> Void

    @Environment(\.dismiss) private var dismiss

    private var candidates: [MonthComparisonStats] {
        months.filter { $0.month != base.month }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(candidates) { month in
                    Button {
                        onPick(month)
                    } label: {
                        HStack(spacing: 8) {
                            Text(month.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(month.sessions == 1 ? "1 session" : "\(month.sessions) sessions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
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

struct CompareMonthsView: View {
    let first: MonthComparisonStats
    let second: MonthComparisonStats

    @Environment(\.appAccentColor) private var accent

    @State private var shareFile: SharePayload?
    @State private var copiedNotice: String?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    headerRow
                    metricCard("Sessions started", first: first.sessions, second: second.sessions) { "\($0)" }
                    metricCard("Images added", first: first.images, second: second.images) { "\($0)" }
                    averageCard
                }
                .padding(16)
            }
        }
        .navigationTitle("Compare months")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    shareComparison()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share comparison")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        copyComparison()
                    } label: {
                        Label("Copy comparison", systemImage: "doc.on.doc")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More actions")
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
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
    }

    private func comparisonText() -> String {
        let lines: [String] = [
            "Image Crawler — month comparison",
            "",
            "Metric\t\(first.name)\t\(second.name)",
            "Sessions started\t\(first.sessions)\t\(second.sessions)",
            "Images added\t\(first.images)\t\(second.images)",
            "Average images per session\t\(averageText(roundedAverage(first)))\t\(averageText(roundedAverage(second)))"
        ]
        return lines.joined(separator: "\n").appending("\n")
    }

    private func shareComparison() {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("month-comparison.txt")
        do {
            try comparisonText().write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    private func copyComparison() {
        UIPasteboard.general.string = comparisonText()
        let message = "Comparison copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            monthHeader(first)
            monthHeader(second)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func monthHeader(_ month: MonthComparisonStats) -> some View {
        NavigationLink {
            SessionsView(initialMonth: month.month)
        } label: {
            Text(month.name)
                .font(.headline)
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var averageCard: some View {
        let firstAverage = roundedAverage(first)
        let secondAverage = roundedAverage(second)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Average images per session")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                valueText(averageText(firstAverage), isHigher: firstAverage > secondAverage)
                valueText(averageText(secondAverage), isHigher: secondAverage > firstAverage)
            }
            if firstAverage == secondAverage {
                Text("Equal for both months")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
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
                Text("Equal for both months")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func roundedAverage(_ month: MonthComparisonStats) -> Double {
        (month.averageImages * 10).rounded() / 10
    }

    private func averageText(_ value: Double) -> String {
        String(format: "%.1f", value)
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
}
