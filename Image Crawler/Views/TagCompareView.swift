//
//  TagCompareView.swift
//  Image Crawler
//
//  Two tags' images compared: what only the first tag carries, what only the
//  second carries, and what carries both, with the two tags pickable at the top.
//

import SwiftUI
import UIKit

struct TagCompareRequest: Identifiable, Hashable {
    let firstTag: String
    let secondTag: String

    var id: String { "\(firstTag)|\(secondTag)" }
}

struct TagCompareBase: Identifiable {
    let tag: String

    var id: String { tag }
}

struct TagComparePicker: View {
    let baseTag: String
    let tags: [(tag: String, count: Int)]
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var tagColors = TagColorStore.shared
    @State private var searchText = ""

    private var candidates: [(tag: String, count: Int)] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let others = tags.filter { $0.tag != baseTag }
        guard !query.isEmpty else { return others }
        return others.filter { $0.tag.lowercased().contains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if candidates.isEmpty {
                    Text("No other tag to compare with yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(candidates, id: \.tag) { option in
                        Button {
                            onPick(option.tag)
                        } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(tagColors.color(for: option.tag)?.color ?? accent)
                                    .frame(width: 10, height: 10)
                                Text(option.tag)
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
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search tags")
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

struct TagCompareView: View {
    @State private var firstTag: String
    @State private var secondTag: String

    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var tagColors = TagColorStore.shared

    @State private var imagesByTag: [String: [TagImageEntry]] = [:]
    @State private var tagCounts: [String: Int] = [:]
    @State private var onlyFirst: [ImageRecord] = []
    @State private var onlySecond: [ImageRecord] = []
    @State private var both: [ImageRecord] = []
    @State private var bothEntries: [TagImageEntry] = []
    @State private var isLoading = true
    @State private var pickerSlot: PickerSlot?
    @State private var sharePayload: SharePayload?
    @State private var slideshowRequest: SlideshowRequest?
    @State private var copiedNotice: String?

    private struct TagImageEntry {
        let key: String
        let sessionID: String
        let record: ImageRecord
    }

    private enum PickerSlot: String, Identifiable {
        case first
        case second

        var id: String { rawValue }
    }

    init(firstTag: String, secondTag: String) {
        _firstTag = State(initialValue: firstTag)
        _secondTag = State(initialValue: secondTag)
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
                            sectionCard(title: "In both", records: both, emptyText: "Shared by neither tag")
                        }
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Compare tags")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isLoading {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        startSlideshow()
                    } label: {
                        Image(systemName: "play.rectangle")
                    }
                    .disabled(bothEntries.isEmpty)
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
                        shareComparison()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share comparison")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            exportCSV()
                        } label: {
                            Label("Export CSV", systemImage: "tablecells")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More actions")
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
        .task {
            await tagColors.loadIfNeeded()
            await loadAll()
        }
        .sheet(item: $pickerSlot) { slot in
            let base = slot == .first ? secondTag : firstTag
            TagComparePicker(baseTag: base, tags: tagOptions) { picked in
                if slot == .first {
                    firstTag = picked
                } else {
                    secondTag = picked
                }
                pickerSlot = nil
                compute()
            }
        }
    }

    private var tagOptions: [(tag: String, count: Int)] {
        tagCounts
            .map { (tag: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
            }
    }

    // MARK: - Picker cards

    private var pickerRow: some View {
        HStack(spacing: 12) {
            pickerCard(label: "Tag A", tag: firstTag) {
                pickerSlot = .first
            }
            pickerCard(label: "Tag B", tag: secondTag) {
                pickerSlot = .second
            }
        }
    }

    private func pickerCard(label: String, tag: String, action: @escaping () -> Void) -> some View {
        let color = tagColors.color(for: tag)?.color ?? accent
        let count = imagesByTag[tag]?.count ?? 0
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
                HStack(spacing: 6) {
                    Circle()
                        .fill(color)
                        .frame(width: 10, height: 10)
                    Text(tag)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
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
            Text("Both tags carry the same images")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("\(both.count) \(both.count == 1 ? "image is" : "images are") shared and neither tag carries one the other does not.")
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
                ForEach(Array(records.enumerated()), id: \.offset) { index, record in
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
                Text(sourceHost(of: record))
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

    private func sourceHost(of record: ImageRecord) -> String {
        if let host = URL(string: record.url)?.host, !host.isEmpty {
            return host
        }
        if let host = URL(string: record.sourcePage)?.host, !host.isEmpty {
            return host
        }
        return record.url
    }

    // MARK: - Loading

    private func loadAll() async {
        let summaries = await SessionStore.list()
        var byTag: [String: [TagImageEntry]] = [:]
        var counts: [String: Int] = [:]
        for summary in summaries {
            let url = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: url) else { continue }
            let records = await database.records()
            let tagsByImage = await database.allImageTags()
            await database.close()
            for record in records {
                guard let tags = tagsByImage[record.id], !tags.isEmpty else { continue }
                let entry = TagImageEntry(key: "\(summary.id)-\(record.id)", sessionID: summary.id, record: record)
                for tag in Set(tags) {
                    byTag[tag, default: []].append(entry)
                    counts[tag, default: 0] += 1
                }
            }
        }
        imagesByTag = byTag
        tagCounts = counts
        isLoading = false
        compute()
    }

    private func comparisonText() -> String {
        let firstCount = imagesByTag[firstTag]?.count ?? 0
        let secondCount = imagesByTag[secondTag]?.count ?? 0
        let lines: [String] = [
            "Image Crawler — tag comparison",
            "",
            "Tag A: \(firstTag) (\(firstCount) \(firstCount == 1 ? "image" : "images"))",
            "Tag B: \(secondTag) (\(secondCount) \(secondCount == 1 ? "image" : "images"))",
            "",
            "Only in A: \(onlyFirst.count)",
            "Only in B: \(onlySecond.count)",
            "In both: \(both.count)"
        ]
        return lines.joined(separator: "\n") + "\n"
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
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("tag-comparison.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func exportCSV() {
        var rows: [[String]] = [["Section", "Tag", "Width", "Height", "File size bytes", "URL"]]
        for record in onlyFirst {
            rows.append(csvRow(section: "Only in A", tag: firstTag, record: record))
        }
        for record in onlySecond {
            rows.append(csvRow(section: "Only in B", tag: secondTag, record: record))
        }
        let bothTag = "\(firstTag) + \(secondTag)"
        for record in both {
            rows.append(csvRow(section: "In both", tag: bothTag, record: record))
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("tag-comparison.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func csvRow(section: String, tag: String, record: ImageRecord) -> [String] {
        [section, tag, "\(record.width)", "\(record.height)", "\(record.byteSize)", record.url]
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func startSlideshow() {
        let items = bothEntries.map { SlideshowItem(sessionID: $0.sessionID, imageID: $0.record.id) }
        guard !items.isEmpty else { return }
        slideshowRequest = SlideshowRequest(title: "\(firstTag) + \(secondTag)", items: items)
    }

    private func compute() {
        let firstEntries = imagesByTag[firstTag] ?? []
        let secondEntries = imagesByTag[secondTag] ?? []
        let secondKeys = Set(secondEntries.map { $0.key })
        let firstKeys = Set(firstEntries.map { $0.key })
        onlyFirst = firstEntries.filter { !secondKeys.contains($0.key) }.map { $0.record }
        onlySecond = secondEntries.filter { !firstKeys.contains($0.key) }.map { $0.record }
        bothEntries = firstEntries.filter { secondKeys.contains($0.key) }
        both = bothEntries.map { $0.record }
    }
}
