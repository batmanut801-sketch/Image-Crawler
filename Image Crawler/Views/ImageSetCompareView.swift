//
//  ImageSetCompareView.swift
//  Image Crawler
//
//  Two sessions' images compared: what only the first holds, what only the
//  second holds, and what both hold, with the two sessions pickable at the top.
//

import SwiftUI
import UIKit

struct ImageComparisonRequest: Identifiable, Hashable {
    let first: SessionSummary
    let second: SessionSummary

    var id: String { "\(first.id)-\(second.id)" }
}

struct ImageSetCompareView: View {
    @State private var first: SessionSummary
    @State private var second: SessionSummary

    @Environment(\.appAccentColor) private var accent
    @State private var sessions: [SessionSummary] = []
    @State private var onlyFirst: [ImageRecord] = []
    @State private var onlySecond: [ImageRecord] = []
    @State private var both: [ImageRecord] = []
    @State private var isLoading = true
    @State private var pickerSlot: PickerSlot?

    private enum PickerSlot: String, Identifiable {
        case first
        case second

        var id: String { rawValue }
    }

    init(first: SessionSummary, second: SessionSummary) {
        _first = State(initialValue: first)
        _second = State(initialValue: second)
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
                            sectionCard(title: "In both", records: both, emptyText: "Shared by neither session")
                        }
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Compare images")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadAll() }
        .sheet(item: $pickerSlot) { slot in
            let base = slot == .first ? second : first
            CompareSessionPicker(base: base, sessions: sessions, title: slot == .first ? "Choose session A" : "Choose session B") { picked in
                if slot == .first {
                    first = picked
                } else {
                    second = picked
                }
                pickerSlot = nil
            }
        }
    }

    // MARK: - Picker cards

    private var pickerRow: some View {
        HStack(spacing: 12) {
            pickerCard(label: "Session A", summary: first) {
                pickerSlot = .first
            }
            pickerCard(label: "Session B", summary: second) {
                pickerSlot = .second
            }
        }
    }

    private func pickerCard(label: String, summary: SessionSummary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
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
                Text(summary.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(summary.imageCount) \(summary.imageCount == 1 ? "image" : "images")")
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
            Text("Both sessions hold the same images")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("\(both.count) \(both.count == 1 ? "image is" : "images are") shared and neither session has one the other does not.")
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
        sessions = await SessionStore.list()
        await compare()
    }

    private func compare() async {
        isLoading = true
        let firstImages = await loadImages(sessionID: first.id)
        let secondImages = await loadImages(sessionID: second.id)

        let secondURLs = Set(secondImages.records.map { $0.url })
        let secondHashes = Set(secondImages.hashes.values)
        var matchedURLs = Set<String>()
        var matchedHashes = Set<String>()
        var shared: [ImageRecord] = []
        var onlyA: [ImageRecord] = []

        for record in firstImages.records {
            let hash = firstImages.hashes[record.id]
            let sameURL = secondURLs.contains(record.url)
            let sameHash = hash.map { secondHashes.contains($0) } ?? false
            if sameURL || sameHash {
                shared.append(record)
                matchedURLs.insert(record.url)
                if let hash {
                    matchedHashes.insert(hash)
                }
            } else {
                onlyA.append(record)
            }
        }

        let onlyB = secondImages.records.filter { record in
            if matchedURLs.contains(record.url) { return false }
            if let hash = secondImages.hashes[record.id], matchedHashes.contains(hash) { return false }
            return true
        }

        onlyFirst = onlyA
        onlySecond = onlyB
        both = shared
        isLoading = false
    }

    private func loadImages(sessionID: String) async -> (records: [ImageRecord], hashes: [Int64: String]) {
        let url = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: url) else {
            return ([], [:])
        }
        let records = await database.records()
        let hashed = await database.hashedImages()
        await database.close()
        var map: [Int64: String] = [:]
        for item in hashed {
            map[item.record.id] = item.hash
        }
        return (records, map)
    }
}
