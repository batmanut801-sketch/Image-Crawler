//
//  AutoTagRulePreviewView.swift
//  Image Crawler
//
//  Lists the images across every session a tag rule matches and would label,
//  grouped by session, with each row opening the image in the viewer.
//

import SwiftUI
import UIKit

enum AutoTagRulePreviewSort: String, CaseIterable, Identifiable {
    case newest = "Newest"
    case largestFile = "Largest file"
    case largestDimensions = "Largest dimensions"

    var id: String { rawValue }
}

struct AutoTagRulePreviewView: View {
    let rule: AutoTagRule

    private struct SessionMatch: Identifiable {
        let summary: SessionSummary
        let images: [ImageRecord]

        var id: String { summary.id }
    }

    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var tagColors = TagColorStore.shared

    @State private var groups: [SessionMatch] = []
    @State private var isLoading = true
    @State private var viewerRequest: ViewerRequest?
    @State private var searchText = ""
    @State private var copiedNotice: String?
    @State private var sharePayload: SharePayload?
    @State private var slideshowRequest: SlideshowRequest?
    @State private var browserTarget: BrowserTarget?
    @State private var selectedSessionID: String?
    @State private var sort: AutoTagRulePreviewSort = .newest

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var sessionChoices: [(id: String, name: String)] {
        groups.map { group in
            let trimmed = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return (id: group.summary.id, name: trimmed.isEmpty ? "Untitled crawl" : trimmed)
        }
    }

    private var activeSessionID: String? {
        guard let selectedSessionID, groups.contains(where: { $0.summary.id == selectedSessionID }) else {
            return nil
        }
        return selectedSessionID
    }

    private var selectedSessionName: String? {
        guard let activeSessionID else { return nil }
        return sessionChoices.first { $0.id == activeSessionID }?.name
    }

    private var sessionScopedGroups: [SessionMatch] {
        guard let activeSessionID else { return groups }
        return groups.filter { $0.summary.id == activeSessionID }
    }

    private var filteredGroups: [SessionMatch] {
        let base = sessionScopedGroups
        let matched: [SessionMatch]
        if query.isEmpty {
            matched = base
        } else {
            matched = base.compactMap { group -> SessionMatch? in
                if group.summary.name.lowercased().contains(query) {
                    return group
                }
                let hits = group.images.filter { $0.url.lowercased().contains(query) }
                guard !hits.isEmpty else { return nil }
                return SessionMatch(summary: group.summary, images: hits)
            }
        }
        return matched.map { SessionMatch(summary: $0.summary, images: sortedImages($0.images)) }
    }

    private func sortedImages(_ images: [ImageRecord]) -> [ImageRecord] {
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

    private var totalCount: Int {
        filteredGroups.reduce(0) { $0 + $1.images.count }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Checking matching images…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if groups.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                    if let selectedSessionName {
                        filterChip(selectedSessionName)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }
                    headerCard
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    if filteredGroups.isEmpty {
                        noMatchCard
                            .padding(.horizontal, 16)
                        Spacer(minLength: 0)
                    } else {
                        List {
                            ForEach(filteredGroups) { group in
                                sessionCard(group)
                                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }
                        }
                        .listStyle(.insetGrouped)
                        .scrollContentBackground(.hidden)
                    }
                }
            }
        }
        .navigationTitle(AutoTagMatcher.summary(for: rule))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("All sessions") {
                        selectedSessionID = nil
                    }
                    ForEach(sessionChoices, id: \.id) { choice in
                        Button(choice.name) {
                            selectedSessionID = choice.id
                        }
                    }
                } label: {
                    Image(systemName: activeSessionID == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
                .disabled(groups.isEmpty)
                .accessibilityLabel("Filter by session")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(AutoTagRulePreviewSort.allCases) { option in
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
                Button {
                    tagShownImages()
                } label: {
                    Image(systemName: "wand.and.stars")
                }
                .disabled(filteredGroups.isEmpty || rule.tags.isEmpty)
                .accessibilityLabel("Tag shown images")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    startSlideshow()
                } label: {
                    Image(systemName: "play.rectangle")
                }
                .disabled(filteredGroups.isEmpty)
                .accessibilityLabel("Play slideshow")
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
                    shareSummary()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(filteredGroups.isEmpty)
                .accessibilityLabel("Share list")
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
        .sheet(item: $viewerRequest) { request in
            ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $browserTarget) { target in
            InAppBrowserView(url: target.url)
        }
        .fullScreenCover(item: $slideshowRequest) { request in
            SlideshowView(title: request.title, items: request.items)
        }
        .task {
            await tagColors.loadIfNeeded()
            await load()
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
            .accessibilityLabel("Remove session filter")
            Spacer(minLength: 0)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search images or sessions", text: $searchText)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var noMatchCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No image matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Clear search") {
                searchText = ""
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No image matches this rule yet", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text("Images that fit this rule show up here with the labels it gives them.")
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Matches")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(totalCount == 1 ? "1 image" : "\(totalCount) images")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
            }
            Text("Labels this rule gives")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(rule.tags, id: \.self) { tag in
                        let color = tagColors.color(for: tag)?.color ?? accent
                        Text(tag)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(color)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(color.opacity(0.14), in: Capsule())
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func sessionCard(_ group: SessionMatch) -> some View {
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
                    .accessibilityLabel("\(group.images.count) \(group.images.count == 1 ? "matching image" : "matching images")")
            }
            ForEach(Array(group.images.enumerated()), id: \.element.id) { index, record in
                if index > 0 {
                    Divider()
                }
                HStack(spacing: 8) {
                    Button {
                        open(record, in: group)
                    } label: {
                        row(record)
                    }
                    .buttonStyle(.plain)
                    Button {
                        openInBrowser(record)
                    } label: {
                        Image(systemName: "globe")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(accent)
                            .frame(width: 34, height: 34)
                            .background(accent.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open image in browser")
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

    private func shareSummary() {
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
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("rule-preview.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func tagShownImages() {
        let targets = filteredGroups
        let labels = rule.tags
        guard !targets.isEmpty, !labels.isEmpty else { return }
        Task {
            var tagged = 0
            for group in targets {
                let url = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: url) else { continue }
                let existing = await database.allImageTags()
                for record in group.images {
                    let current = existing[record.id] ?? []
                    let missing = labels.filter { !current.contains($0) }
                    guard !missing.isEmpty else { continue }
                    await database.setTags(ids: [record.id], tags: current + missing)
                    tagged += 1
                }
                await database.close()
            }
            showNotice(tagged == 1 ? "Tagged 1 image" : "Tagged \(tagged) images")
            await load()
        }
    }

    private func showNotice(_ message: String) {
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func startSlideshow() {
        var items: [SlideshowItem] = []
        for group in filteredGroups {
            for record in group.images {
                items.append(SlideshowItem(sessionID: group.summary.id, imageID: record.id))
            }
        }
        guard !items.isEmpty else { return }
        slideshowRequest = SlideshowRequest(title: AutoTagMatcher.summary(for: rule), items: items)
    }

    private func exportCSV() {
        let listed = filteredGroups
        guard !listed.isEmpty else { return }
        var lines: [[String]] = [["Session", "Width", "Height", "File size bytes", "URL"]]
        for group in listed {
            let trimmedName = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let sessionName = trimmedName.isEmpty ? "Untitled crawl" : trimmedName
            for record in group.images {
                lines.append([
                    sessionName,
                    "\(record.width)",
                    "\(record.height)",
                    "\(record.byteSize)",
                    record.url
                ])
            }
        }
        guard lines.count > 1 else { return }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("rule-preview.csv")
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

    private func openInBrowser(_ record: ImageRecord) {
        let trimmed = record.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil else { return }
        browserTarget = BrowserTarget(url: url)
    }

    private func open(_ record: ImageRecord, in group: SessionMatch) {
        let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        viewerRequest = ViewerRequest(records: group.images, initialID: record.id, database: database)
    }

    @MainActor
    private func load() async {
        let summaries = await SessionStore.list()
        var found: [SessionMatch] = []
        for summary in summaries {
            let url = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: url) else { continue }
            let records = await database.records()
            let formats = await database.imageFormats()
            let tags = await database.allImageTags()
            await database.close()
            let matched = records.filter { record in
                guard AutoTagMatcher.matches(rule, url: record.url, width: record.width, formatLabel: formats[record.id]) else {
                    return false
                }
                let existing = tags[record.id] ?? []
                return rule.tags.contains(where: { !existing.contains($0) })
            }
            if !matched.isEmpty {
                found.append(SessionMatch(summary: summary, images: matched))
            }
        }
        guard !Task.isCancelled else { return }
        groups = found
        isLoading = false
    }
}
