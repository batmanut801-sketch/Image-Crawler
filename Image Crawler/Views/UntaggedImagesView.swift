//
//  UntaggedImagesView.swift
//  Image Crawler
//
//  Lists the images with no tags across every session, grouped by session,
//  with each row opening its session.
//

import SwiftUI
import UIKit

enum UntaggedImagesSort: String, CaseIterable, Identifiable {
    case newest = "Newest"
    case largestFile = "Largest file"
    case largestDimensions = "Largest dimensions"

    var id: String { rawValue }
}

struct UntaggedImagesView: View {
    private struct SessionUntagged: Identifiable {
        let summary: SessionSummary
        let images: [ImageRecord]

        var id: String { summary.id }
    }

    private struct TagTarget: Identifiable {
        let sessionID: String
        let record: ImageRecord

        var id: String { "\(sessionID)-\(record.id)" }
    }

    @Environment(\.appAccentColor) private var accent

    @State private var groups: [SessionUntagged] = []
    @State private var isLoading = true
    @State private var openSession: SessionSummary?
    @State private var searchText = ""
    @State private var tagTarget: TagTarget?
    @State private var tagText = ""
    @State private var sharePayload: SharePayload?
    @State private var copiedNotice: String?
    @State private var selectedSessionID: String?
    @State private var sort: UntaggedImagesSort = .newest

    private var totalCount: Int {
        groups.reduce(0) { $0 + $1.images.count }
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var selectedSessionName: String? {
        guard let selectedSessionID else { return nil }
        return groups.first { $0.summary.id == selectedSessionID }?.summary.name
    }

    private var scopedGroups: [SessionUntagged] {
        guard let selectedSessionID else { return groups }
        return groups.filter { $0.summary.id == selectedSessionID }
    }

    private var filteredGroups: [SessionUntagged] {
        let base = scopedGroups
        let matched: [SessionUntagged]
        if query.isEmpty {
            matched = base
        } else {
            matched = base.compactMap { group -> SessionUntagged? in
                if group.summary.name.lowercased().contains(query) {
                    return group
                }
                let hits = group.images.filter { $0.url.lowercased().contains(query) }
                guard !hits.isEmpty else { return nil }
                return SessionUntagged(summary: group.summary, images: hits)
            }
        }
        guard sort != .newest else { return matched }
        return matched.map { group in
            SessionUntagged(summary: group.summary, images: sorted(group.images))
        }
    }

    private func sorted(_ images: [ImageRecord]) -> [ImageRecord] {
        switch sort {
        case .newest:
            return images
        case .largestFile:
            return images.sorted { $0.byteSize != $1.byteSize ? $0.byteSize > $1.byteSize : $0.id > $1.id }
        case .largestDimensions:
            return images.sorted { lhs, rhs in
                let leftArea = lhs.width * lhs.height
                let rightArea = rhs.width * rhs.height
                return leftArea != rightArea ? leftArea > rightArea : lhs.id > rhs.id
            }
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if groups.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    headerCard
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                    if let selectedSessionName {
                        filterChip(selectedSessionName)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }
                    List {
                        if filteredGroups.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        } else {
                            ForEach(filteredGroups) { group in
                                sessionCard(group)
                                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
        }
        .navigationTitle("Untagged images")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(UntaggedImagesSort.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .disabled(groups.isEmpty)
                .accessibilityLabel("Sort images")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("All sessions") {
                        selectedSessionID = nil
                    }
                    ForEach(groups) { group in
                        Button(group.summary.name) {
                            selectedSessionID = group.summary.id
                        }
                    }
                } label: {
                    Image(systemName: selectedSessionID == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
                .disabled(groups.isEmpty)
                .accessibilityLabel("Filter by session")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    copySummary()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .disabled(filteredGroups.isEmpty)
                .accessibilityLabel("Copy summary")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    exportCSV()
                } label: {
                    Image(systemName: "tablecells")
                }
                .disabled(filteredGroups.isEmpty)
                .accessibilityLabel("Export CSV")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    shareList()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(filteredGroups.isEmpty)
                .accessibilityLabel("Share untagged images")
            }
        }
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search images or sessions")
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(isPresented: Binding(
            get: { tagTarget != nil },
            set: { isOn in
                if !isOn { tagTarget = nil }
            }
        )) {
            TagEntrySheet(
                title: "Tag image",
                message: "Labels are stored with the image in its session.",
                text: $tagText
            ) {
                saveTags()
            }
        }
        .navigationDestination(item: $openSession) { summary in
            SessionDetailView(summary: summary)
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

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Every image has a tag", systemImage: "tag")
        } description: {
            Text("Images with no tags show up here so they can be reviewed and given tags.")
        }
    }

    private func filterChip(_ name: String) -> some View {
        HStack {
            Button {
                selectedSessionID = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .font(.caption2)
                    Text(name)
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(name) filter")
            Spacer(minLength: 0)
        }
    }

    private var headerCard: some View {
        HStack(spacing: 16) {
            headerStat(title: "Untagged", value: "\(totalCount)")
            Divider()
                .frame(height: 34)
            headerStat(title: "Sessions", value: "\(groups.count)")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func headerStat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sessionCard(_ group: SessionUntagged) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(group.summary.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(group.images.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                    .accessibilityLabel("\(group.images.count) \(group.images.count == 1 ? "untagged image" : "untagged images")")
            }
            ForEach(Array(group.images.enumerated()), id: \.element.id) { index, record in
                if index > 0 {
                    Divider()
                }
                HStack(spacing: 8) {
                    Button {
                        openSession = group.summary
                    } label: {
                        row(record)
                    }
                    .buttonStyle(.plain)
                    Button {
                        openTagPrompt(for: record, in: group)
                    } label: {
                        Image(systemName: "tag")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(8)
                            .background(Color(.tertiarySystemFill), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tag image")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func row(_ record: ImageRecord) -> some View {
        HStack(spacing: 12) {
            thumbnail(for: record)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(record.width) × \(record.height)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                if let host = hostText(record) {
                    Text(host)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(record.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private func hostText(_ record: ImageRecord) -> String? {
        guard let host = URL(string: record.url)?.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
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

    private func copySummary() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        var lines: [String] = []
        for group in listed {
            let trimmedName = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let sessionName = trimmedName.isEmpty ? "Untitled crawl" : trimmedName
            for record in group.images {
                lines.append("\(sessionName) — \(record.width)×\(record.height) px — \(record.url)")
            }
        }
        guard !lines.isEmpty else { return }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        let message = lines.count == 1 ? "Copied 1 image" : "Copied \(lines.count) images"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func shareList() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        var lines: [String] = []
        for group in listed {
            let trimmedName = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let sessionName = trimmedName.isEmpty ? "Untitled crawl" : trimmedName
            for record in group.images {
                lines.append("\(sessionName) — \(record.width)×\(record.height) px — \(record.url)")
            }
        }
        guard !lines.isEmpty else { return }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("untagged-images.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func exportCSV() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        var lines: [[String]] = [["Session", "Width", "Height", "File size bytes", "URL"]]
        for group in listed {
            let sessionName = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            for record in group.images {
                lines.append([
                    sessionName.isEmpty ? "Untitled crawl" : sessionName,
                    "\(record.width)",
                    "\(record.height)",
                    "\(record.byteSize)",
                    record.url
                ])
            }
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("untagged-images.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func openTagPrompt(for record: ImageRecord, in group: SessionUntagged) {
        let sessionID = group.summary.id
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
            let existing = await database.tags(for: record.id)
            await database.close()
            tagText = existing.joined(separator: ", ")
            tagTarget = TagTarget(sessionID: sessionID, record: record)
        }
    }

    private func saveTags() {
        guard let target = tagTarget else { return }
        let tags = CrawlSettings.terms(from: tagText)
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: target.sessionID).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
            await database.setTags(ids: [target.record.id], tags: tags)
            await database.close()
            await load()
        }
    }

    @MainActor
    private func load() async {
        let summaries = await SessionStore.list()
        var found: [SessionUntagged] = []
        for summary in summaries {
            let url = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: url) else { continue }
            let records = await database.records()
            let tags = await database.allImageTags()
            await database.close()
            let untagged = records.filter { (tags[$0.id] ?? []).isEmpty }
            if !untagged.isEmpty {
                found.append(SessionUntagged(summary: summary, images: untagged))
            }
        }
        groups = found
        if let selected = selectedSessionID, !found.contains(where: { $0.summary.id == selected }) {
            selectedSessionID = nil
        }
        isLoading = false
    }
}
