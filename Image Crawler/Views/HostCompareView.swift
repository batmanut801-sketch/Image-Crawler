//
//  HostCompareView.swift
//  Image Crawler
//
//  Two image hosts of a session compared: images only the first host has,
//  images only the second has and images both hold, with the hosts pickable
//  at the top.
//

import SwiftUI
import UIKit

struct HostCompareRequest: Identifiable, Hashable {
    let firstHost: String
    let secondHost: String

    var id: String { "\(firstHost)|\(secondHost)" }
}

struct HostCompareBase: Identifiable {
    let host: String

    var id: String { host }
}

struct HostComparePicker: View {
    let baseHost: String
    let hosts: [(host: String, count: Int)]
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var candidates: [(host: String, count: Int)] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let others = hosts.filter { $0.host != baseHost }
        guard !query.isEmpty else { return others }
        return others.filter { $0.host.lowercased().contains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if candidates.isEmpty {
                    Text("No other host to compare with yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(candidates, id: \.host) { option in
                        Button {
                            onPick(option.host)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "globe")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Text(option.host)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text("\(option.count)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search hosts")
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

struct HostCompareView: View {
    let summary: SessionSummary
    let database: SessionDatabase
    let hosts: [(host: String, count: Int)]

    @Environment(\.appAccentColor) private var accent

    @State private var firstHost: String
    @State private var secondHost: String
    @State private var imagesByHost: [String: [HostImageEntry]] = [:]
    @State private var onlyFirst: [ImageRecord] = []
    @State private var onlySecond: [ImageRecord] = []
    @State private var both: [ImageRecord] = []
    @State private var isLoading = true
    @State private var pickerSlot: PickerSlot?
    @State private var slideshowRequest: SlideshowRequest?
    @State private var sharePayload: SharePayload?
    @State private var copiedNotice: String?

    private struct HostImageEntry {
        let record: ImageRecord
        let hash: String?
    }

    private enum PickerSlot: String, Identifiable {
        case first
        case second

        var id: String { rawValue }
    }

    init(summary: SessionSummary, database: SessionDatabase, hosts: [(host: String, count: Int)], firstHost: String, secondHost: String) {
        self.summary = summary
        self.database = database
        self.hosts = hosts
        _firstHost = State(initialValue: firstHost)
        _secondHost = State(initialValue: secondHost)
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        pickerRow
                        if onlyFirst.isEmpty && onlySecond.isEmpty {
                            sameImagesCard
                        } else {
                            sectionCard(title: "Only in A", records: onlyFirst, emptyText: "Nothing only in A")
                            sectionCard(title: "Only in B", records: onlySecond, emptyText: "Nothing only in B")
                            sectionCard(title: "In both", records: both, emptyText: "Shared by neither host")
                        }
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Compare hosts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isLoading {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        startSlideshow()
                    } label: {
                        Image(systemName: "play.rectangle")
                    }
                    .disabled(both.isEmpty)
                    .accessibilityLabel("Play slideshow")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copyComparison()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportCSV()
                    } label: {
                        Image(systemName: "tablecells")
                    }
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareComparison()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share comparison")
                }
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
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .fullScreenCover(item: $slideshowRequest) { request in
            SlideshowView(title: request.title, items: request.items)
        }
        .task { await loadAll() }
        .sheet(item: $pickerSlot) { slot in
            let base = slot == .first ? secondHost : firstHost
            HostComparePicker(baseHost: base, hosts: hosts) { picked in
                if slot == .first {
                    firstHost = picked
                } else {
                    secondHost = picked
                }
                pickerSlot = nil
                compute()
            }
        }
    }

    // MARK: - Picker cards

    private var pickerRow: some View {
        HStack(spacing: 12) {
            pickerCard(label: "Host A", host: firstHost) {
                pickerSlot = .first
            }
            pickerCard(label: "Host B", host: secondHost) {
                pickerSlot = .second
            }
        }
    }

    private func pickerCard(label: String, host: String, action: @escaping () -> Void) -> some View {
        let count = imagesByHost[host]?.count ?? 0
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(label.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(host)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(count) \(count == 1 ? "image" : "images")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sections

    private var sameImagesCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Both hosts hold the same images")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("\(both.count) \(both.count == 1 ? "image is" : "images are") shared and neither host has one the other does not.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func sectionCard(title: String, records: [ImageRecord], emptyText: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer(minLength: 8)
                Text("\(records.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.15), in: Capsule())
            }
            if records.isEmpty {
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                    if index > 0 {
                        Divider()
                    }
                    row(for: record)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func row(for record: ImageRecord) -> some View {
        HStack(spacing: 12) {
            thumbnail(for: record)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(record.width) × \(record.height)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Text(sourcePageText(of: record))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private func thumbnail(for record: ImageRecord) -> some View {
        Group {
            if !record.thumbData.isEmpty, let image = UIImage(data: record.thumbData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(.tertiarySystemFill)
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func sourcePageText(of record: ImageRecord) -> String {
        if !record.sourcePage.isEmpty {
            return record.sourcePage
        }
        if let host = URL(string: record.url)?.host, !host.isEmpty {
            return host
        }
        return record.url
    }

    // MARK: - Loading

    private func loadAll() async {
        let records = await database.records()
        var hashByID: [Int64: String] = [:]
        for hashed in await database.hashedImages() {
            hashByID[hashed.record.id] = hashed.hash
        }
        var grouped: [String: [HostImageEntry]] = [:]
        for record in records {
            let host = HostCompareView.normalizedHost(ofImageURL: record.url)
            guard !host.isEmpty else { continue }
            grouped[host, default: []].append(HostImageEntry(record: record, hash: hashByID[record.id]))
        }
        imagesByHost = grouped
        isLoading = false
        compute()
    }

    private func comparisonText() -> String {
        let firstCount = imagesByHost[firstHost]?.count ?? 0
        let secondCount = imagesByHost[secondHost]?.count ?? 0
        let lines: [String] = [
            "Image Crawler — host comparison",
            "",
            "Host A: \(firstHost) (\(firstCount) \(firstCount == 1 ? "image" : "images"))",
            "Host B: \(secondHost) (\(secondCount) \(secondCount == 1 ? "image" : "images"))",
            "",
            "Only in A: \(onlyFirst.count)",
            "Only in B: \(onlySecond.count)",
            "In both: \(both.count)"
        ]
        return lines.joined(separator: "\n").appending("\n")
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

    private func shareComparison() {
        let text = comparisonText()
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("host-comparison.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func exportCSV() {
        var lines: [[String]] = [["Section", "Host", "Width", "Height", "File size bytes", "URL"]]
        for record in onlyFirst {
            lines.append(csvRow(section: "Only in A", host: firstHost, record: record))
        }
        for record in onlySecond {
            lines.append(csvRow(section: "Only in B", host: secondHost, record: record))
        }
        for record in both {
            lines.append(csvRow(section: "In both", host: firstHost, record: record))
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("host-comparison.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func csvRow(section: String, host: String, record: ImageRecord) -> [String] {
        [section, host, "\(record.width)", "\(record.height)", "\(record.byteSize)", record.url]
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func startSlideshow() {
        let items = both.map { SlideshowItem(sessionID: summary.id, imageID: $0.id) }
        guard !items.isEmpty else { return }
        slideshowRequest = SlideshowRequest(title: "\(firstHost) + \(secondHost)", items: items)
    }

    private func compute() {
        let firstEntries = imagesByHost[firstHost] ?? []
        let secondEntries = imagesByHost[secondHost] ?? []
        let secondURLs = Set(secondEntries.map { $0.record.url })
        let secondHashes = Set(secondEntries.compactMap { $0.hash })
        var matchedURLs = Set<String>()
        var matchedHashes = Set<String>()
        var shared: [ImageRecord] = []
        var onlyA: [ImageRecord] = []

        for entry in firstEntries {
            let sameURL = secondURLs.contains(entry.record.url)
            let sameHash = entry.hash.map { secondHashes.contains($0) } ?? false
            if sameURL || sameHash {
                shared.append(entry.record)
                matchedURLs.insert(entry.record.url)
                if let hash = entry.hash {
                    matchedHashes.insert(hash)
                }
            } else {
                onlyA.append(entry.record)
            }
        }

        let onlyB = secondEntries.filter { entry in
            if matchedURLs.contains(entry.record.url) { return false }
            if let hash = entry.hash, matchedHashes.contains(hash) { return false }
            return true
        }.map { $0.record }

        onlyFirst = onlyA
        onlySecond = onlyB
        both = shared
    }

    private static func normalizedHost(ofImageURL urlString: String) -> String {
        guard let host = URL(string: urlString)?.host?.lowercased(), !host.isEmpty else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
