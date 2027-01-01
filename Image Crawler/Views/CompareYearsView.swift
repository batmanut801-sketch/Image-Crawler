//
//  CompareYearsView.swift
//  Image Crawler
//
//  Two years of activity compared side by side, one card per metric with the
//  larger value highlighted.
//

import SwiftUI

struct YearComparisonStats: Identifiable, Hashable {
    let year: Int
    let sessions: Int
    let images: Int

    var id: Int { year }

    var name: String { String(year) }

    var averageImages: Double {
        sessions > 0 ? Double(images) / Double(sessions) : 0
    }
}

struct YearComparison: Identifiable, Hashable {
    let first: YearComparisonStats
    let second: YearComparisonStats

    var id: String { "\(first.year)-\(second.year)" }
}

struct CompareYearsPicker: View {
    let base: YearComparisonStats
    let years: [YearComparisonStats]
    let onPick: (YearComparisonStats) -> Void

    @Environment(\.dismiss) private var dismiss

    private var candidates: [YearComparisonStats] {
        years.filter { $0.year != base.year }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(candidates) { year in
                    Button {
                        onPick(year)
                    } label: {
                        HStack(spacing: 8) {
                            Text(year.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(year.sessions == 1 ? "1 session" : "\(year.sessions) sessions")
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

struct CompareYearsView: View {
    let first: YearComparisonStats
    let second: YearComparisonStats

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
        .navigationTitle("Compare years")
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
            "Image Crawler — year comparison",
            "",
            "Metric\t\(first.name)\t\(second.name)",
            "Sessions started\t\(first.sessions)\t\(second.sessions)",
            "Images added\t\(first.images)\t\(second.images)",
            "Average images per session\t\(averageText(roundedAverage(first)))\t\(averageText(roundedAverage(second)))"
        ]
        return lines.joined(separator: "\n").appending("\n")
    }

    private func shareComparison() {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("year-comparison.txt")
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
            yearHeader(first)
            yearHeader(second)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func yearHeader(_ year: YearComparisonStats) -> some View {
        NavigationLink {
            SessionsView(initialYear: year.year)
        } label: {
            Text(year.name)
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
                Text("Equal for both years")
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
                Text("Equal for both years")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func roundedAverage(_ year: YearComparisonStats) -> Double {
        (year.averageImages * 10).rounded() / 10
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
