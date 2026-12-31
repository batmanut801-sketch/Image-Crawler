//
//  CompareHostsView.swift
//  Image Crawler
//
//  Two image hosts compared side by side, one card per metric with the
//  larger value highlighted.
//

import SwiftUI

struct HostComparisonStats: Identifiable, Hashable {
    let host: String
    let images: Int
    let bytes: Int
    let sessions: Int

    var id: String { host }
}

struct HostComparison: Identifiable, Hashable {
    let first: HostComparisonStats
    let second: HostComparisonStats

    var id: String { "\(first.host)-\(second.host)" }
}

struct CompareHostPicker: View {
    let base: HostComparisonStats
    let hosts: [HostComparisonStats]
    let onPick: (HostComparisonStats) -> Void

    @Environment(\.dismiss) private var dismiss

    private var candidates: [HostComparisonStats] {
        hosts.filter { $0.host != base.host }
    }

    var body: some View {
        NavigationStack {
            List {
                if candidates.isEmpty {
                    Text("Crawl images from another host to compare with this one.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(candidates) { host in
                        Button {
                            onPick(host)
                        } label: {
                            HStack(spacing: 8) {
                                Text(host.host)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 8)
                                Text("\(host.images) \(host.images == 1 ? "image" : "images")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .contentShape(Rectangle())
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

struct CompareHostsView: View {
    let first: HostComparisonStats
    let second: HostComparisonStats

    @Environment(\.appAccentColor) private var accent

    @State private var shareFile: SharePayload?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    headerRow
                    metricCard("Images", first: first.images, second: second.images) {
                        "\($0)"
                    }
                    metricCard("Storage", first: first.bytes, second: second.bytes) {
                        ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
                    }
                    metricCard("Sessions", first: first.sessions, second: second.sessions) {
                        "\($0)"
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle("Compare hosts")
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
        }
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
    }

    private func shareComparison() {
        let lines: [String] = [
            "Image Crawler — host comparison",
            "",
            "Metric\t\(first.host)\t\(second.host)",
            "Images\t\(first.images)\t\(second.images)",
            "Storage\t\(byteText(first.bytes))\t\(byteText(second.bytes))",
            "Sessions\t\(first.sessions)\t\(second.sessions)"
        ]
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("host-comparison.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            hostHeader(first.host)
            hostHeader(second.host)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func hostHeader(_ host: String) -> some View {
        NavigationLink {
            HostImagesView(host: host)
        } label: {
            Text(host)
                .font(.headline)
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                Text("Equal for both hosts")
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
}
