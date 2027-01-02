//
//  FavouritesView.swift
//  Image Crawler
//
//  Every starred image across all saved sessions, grouped by session.
//

import SwiftUI
import Photos

struct FavouriteGroup: Identifiable {
    let summary: SessionSummary
    let images: [ImageRecord]
    let tagsByImage: [Int64: [String]]
    let formatsByImage: [Int64: String]

    var id: String { summary.id }
}

struct ViewerRequest: Identifiable {
    let id = UUID()
    let records: [ImageRecord]
    let initialID: Int64
    let database: SessionDatabase
}

struct FavouritesView: View {
    enum FavouritesSort: String, CaseIterable, Identifiable {
        case newest = "Newest first"
        case name = "Name A–Z"
        case mostStarred = "Most starred"
        case mostStorage = "Most storage"

        var id: String { rawValue }
    }

    private static let albumName = "Image Crawler Favourites"
    private static let sizeOptions: [FavouriteSizeOption] = [
        FavouriteSizeOption(kilobytes: 0, label: "Any size"),
        FavouriteSizeOption(kilobytes: 100, label: "100 KB"),
        FavouriteSizeOption(kilobytes: 500, label: "500 KB"),
        FavouriteSizeOption(kilobytes: 1024, label: "1 MB")
    ]

    private struct FavouriteSizeOption: Identifiable {
        let kilobytes: Int
        let label: String

        var id: Int { kilobytes }
    }

    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var tagColors = TagColorStore.shared

    private struct FavouriteTagCount: Identifiable {
        let tag: String
        let count: Int

        var id: String { tag }
    }

    private struct FavouriteHostCount: Identifiable {
        let host: String
        let count: Int

        var id: String { host }
    }

    private struct FavouriteFormatCount: Identifiable {
        let format: String
        let count: Int

        var id: String { format }
    }

    private struct TagTarget: Identifiable {
        let record: ImageRecord
        let group: FavouriteGroup

        var id: Int64 { record.id }
    }

    private struct SelectionKey: Hashable {
        let sessionID: String
        let imageID: Int64
    }

    @State private var groups: [FavouriteGroup] = []
    @State private var isLoading = true
    @State private var viewerRequest: ViewerRequest?
    @State private var openSessionSummary: SessionSummary?
    @State private var isSelecting = false
    @State private var selection: Set<SelectionKey> = []
    @State private var confirmingUnfavourite = false
    @State private var confirmingClearSelectionTags = false
    @State private var confirmingDeleteSelection = false
    @State private var searchText = ""
    @State private var selectedTag: String?
    @State private var untaggedOnly = false
    @State private var selectedHost: String?
    @State private var selectedFormat: String?
    @State private var minSizeKB = 0
    @State private var selectedOrientation: SessionDetailView.OrientationFilter = .all
    @State private var selectedSessionID: String?
    @State private var sort: FavouritesSort = .newest

    @State private var isSavingToAlbum = false
    @State private var albumMessage = ""
    @State private var showingAlbumAlert = false
    @State private var isSavingSelection = false
    @State private var photosMessage = ""
    @State private var showingPhotosAlert = false
    @State private var sharePayload: SharePayload?
    @State private var isExportingArchive = false
    @State private var archiveError: String?
    @State private var isExportingContactSheet = false
    @State private var contactSheetError: String?
    @State private var showingContactSheetOptions = false
    @State private var copiedNotice: String?
    @State private var tagTarget: TagTarget?
    @State private var tagText = ""
    @State private var showingSelectionTagPrompt = false
    @State private var selectionTagText = ""
    @State private var showingShownTagPrompt = false
    @State private var shownTagText = ""
    @State private var galleryFilter = GalleryFilter()
    @State private var showingFilterSheet = false
    @State private var slideshowRequest: SlideshowRequest?
    @State private var showingTrimSheet = false

    private let thumbColumns = [GridItem(.adaptive(minimum: 84), spacing: 4, alignment: .top)]

    private var filterKey: String {
        "favourites"
    }

    var body: some View {
        navigationContent
            .task {
                await tagColors.loadIfNeeded()
                await load()
            }
            .onAppear {
                let stored = GalleryFilterStore.shared.filter(for: filterKey)
                if stored != galleryFilter {
                    galleryFilter = stored
                }
            }
            .onChange(of: galleryFilter) { _, newValue in
                GalleryFilterStore.shared.set(newValue, for: filterKey)
            }
            .sheet(isPresented: $showingFilterSheet) {
                GalleryFilterSheet(filter: $galleryFilter)
            }
            .sheet(isPresented: $showingContactSheetOptions) {
                ContactSheetOptionsSheet { layout in
                    exportContactSheet(layout: layout)
                }
            }
            .sheet(item: $viewerRequest, onDismiss: {
                Task { await load() }
            }) { request in
                ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
            }
            .fullScreenCover(item: $slideshowRequest) { request in
                SlideshowView(title: request.title, items: request.items)
            }
            .navigationDestination(item: $openSessionSummary) { summary in
                SessionDetailView(summary: summary)
            }
    }

    private var navigationContent: some View {
        dialogContent
            .navigationTitle("Favourites")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search favourites")
            .toolbar {
                if !groups.isEmpty && !isSelecting {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingFilterSheet = true
                        } label: {
                            Image(systemName: galleryFilter.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        }
                        .accessibilityLabel("Filter images")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Sort", selection: $sort) {
                                ForEach(FavouritesSort.allCases) { option in
                                    Text(option.rawValue).tag(option)
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        .accessibilityLabel("Sort favourites")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            shareFavourites()
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .disabled(displayedGroups.isEmpty)
                        .accessibilityLabel("Share favourites")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            copySummary()
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .disabled(displayedGroups.isEmpty)
                        .accessibilityLabel("Copy summary")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            exportCSV()
                        } label: {
                            Image(systemName: "tablecells")
                        }
                        .disabled(displayedGroups.isEmpty)
                        .accessibilityLabel("Export CSV")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            exportFavouritesArchive()
                        } label: {
                            Image(systemName: "doc.zipper")
                        }
                        .disabled(displayedGroups.isEmpty || isExportingArchive)
                        .accessibilityLabel("Export archive")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingContactSheetOptions = true
                        } label: {
                            Image(systemName: "doc.richtext")
                        }
                        .disabled(displayedGroups.isEmpty || isExportingContactSheet)
                        .accessibilityLabel("Export contact sheet")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            startSlideshow()
                        } label: {
                            Image(systemName: "play.rectangle")
                        }
                        .disabled(displayedGroups.isEmpty)
                        .accessibilityLabel("Play slideshow")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            shownTagText = ""
                            showingShownTagPrompt = true
                        } label: {
                            Image(systemName: "tag")
                        }
                        .disabled(displayedGroups.isEmpty)
                        .accessibilityLabel("Tag shown images")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                showingTrimSheet = true
                            } label: {
                                Label("Trim small images", systemImage: "scissors")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("More actions")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if isSavingToAlbum {
                            ProgressView()
                        } else {
                            Button("Save to album") {
                                saveToAlbum()
                            }
                            .disabled(displayedGroups.isEmpty || isSavingToAlbum)
                        }
                    }
                }
                if !groups.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(isSelecting ? "Done" : "Select") {
                            endOrStartSelecting()
                        }
                    }
                }
            }
    }

    private var dialogContent: some View {
        listContent
            .sheet(isPresented: $showingTrimSheet) {
                TrimSmallImagesSheet(sources: groups.map { group in
                    TrimSource(id: group.summary.id, name: group.summary.name, records: group.images)
                }) { results in
                    trimImages(results)
                }
            }
            .sheet(item: $sharePayload) { payload in
                ActivityView(items: payload.urls)
            }
            .alert("Save to album", isPresented: $showingAlbumAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(albumMessage)
            }
            .alert("Save to Photos", isPresented: $showingPhotosAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(photosMessage)
            }
            .alert("Export archive", isPresented: Binding(
                get: { archiveError != nil },
                set: { isOn in
                    if !isOn { archiveError = nil }
                }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(archiveError ?? "")
            }
            .alert("Contact sheet", isPresented: Binding(
                get: { contactSheetError != nil },
                set: { isOn in
                    if !isOn { contactSheetError = nil }
                }
            )) {
                Button("OK", role: .cancel) {
                    contactSheetError = nil
                }
            } message: {
                Text(contactSheetError ?? "")
            }
            .sheet(isPresented: Binding(
                get: { tagTarget != nil },
                set: { isOn in
                    if !isOn { tagTarget = nil }
                }
            )) {
                TagEntrySheet(
                    title: "Tag image",
                    message: "Labels are stored with the image in its session. Leave empty to remove tags.",
                    text: $tagText
                ) {
                    saveTags()
                }
            }
            .sheet(isPresented: $showingSelectionTagPrompt) {
                TagEntrySheet(
                    title: selection.count == 1 ? "Tag selected image" : "Tag \(selection.count) selected images",
                    message: "Labels are added to each chosen image in its own session, keeping the tags it already has.",
                    text: $selectionTagText
                ) {
                    applyTagsToSelection()
                }
            }
            .sheet(isPresented: $showingShownTagPrompt) {
                TagEntrySheet(
                    title: "Tag shown images",
                    message: "Labels are added to each shown starred image in its own session, keeping the tags it already has.",
                    text: $shownTagText
                ) {
                    applyTagsToShown()
                }
            }
            .confirmationDialog(
                selection.count == 1 ? "Unfavourite 1 image?" : "Unfavourite \(selection.count) images?",
                isPresented: $confirmingUnfavourite,
                titleVisibility: .visible
            ) {
                Button("Unfavourite", role: .destructive) {
                    performUnfavourite()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Their star will be removed in their own sessions.")
            }
            .confirmationDialog(
                selection.count == 1 ? "Delete 1 image?" : "Delete \(selection.count) images?",
                isPresented: $confirmingDeleteSelection,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    performDeleteSelection()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("They are removed from their sessions and kept in each session's recently deleted list.")
            }
            .confirmationDialog(
                selection.count == 1 ? "Clear tags from 1 image?" : "Clear tags from \(selection.count) images?",
                isPresented: $confirmingClearSelectionTags,
                titleVisibility: .visible
            ) {
                Button("Clear tags", role: .destructive) {
                    clearTagsFromSelection()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(selection.count == 1 ? "1 image will lose all its tags." : "\(selection.count) images will lose all their tags.")
            }
    }

    private var listContent: some View {
        mainContent
            .overlay(alignment: .bottom) {
                copiedNoticeOverlay
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting && !groups.isEmpty {
                    selectionBar
                }
            }
    }

    private var mainContent: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if groups.isEmpty {
                ContentUnavailableView {
                    Label("No favourites yet", systemImage: "star")
                } description: {
                    Text("Star an image in the full-screen viewer or from selection mode and it will show up here.")
                }
            } else {
                VStack(spacing: 0) {
                    sessionFilterBar
                    if totalFavouriteCount > 0 {
                        summaryLine
                    }
                    if !hostCounts.isEmpty {
                        hostFilterBar
                    }
                    if !formatCounts.isEmpty {
                        formatFilterBar
                    }
                    sizeFilterBar
                    if !tagCounts.isEmpty || untaggedCount > 0 {
                        tagFilterBar
                    }
                    orientationFilterBar
                    if !galleryFilter.isEmpty {
                        GalleryFilterChipBar(filter: $galleryFilter)
                    }
                    if displayedGroups.isEmpty {
                        emptyResults
                    } else {
                        groupsList
                    }
                }
            }
            if isExportingArchive || isExportingContactSheet {
                packingOverlay
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isExportingArchive)
        .animation(.easeInOut(duration: 0.2), value: isExportingContactSheet)
    }

    private var isShowingOnlySessionWithoutFilters: Bool {
        activeSessionID != nil
            && query.isEmpty
            && selectedTag == nil
            && !untaggedOnly
            && selectedHost == nil
            && selectedFormat == nil
            && minSizeKB == 0
            && selectedOrientation == .all
            && galleryFilter.isEmpty
    }

    private var emptyResults: some View {
        ContentUnavailableView {
            Label("No matches", systemImage: "star")
        } description: {
            Text(emptyResultsMessage)
        } actions: {
            if isShowingOnlySessionWithoutFilters {
                Button("Show all sessions") {
                    selectedSessionID = nil
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Clear filters") {
                    searchText = ""
                    selectedTag = nil
                    untaggedOnly = false
                    selectedHost = nil
                    selectedFormat = nil
                    minSizeKB = 0
                    selectedOrientation = .all
                    galleryFilter = GalleryFilter()
                }
                .buttonStyle(.borderedProminent)
                if activeSessionID != nil {
                    Button("Show all sessions") {
                        selectedSessionID = nil
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var groupsList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(displayedGroups) { group in
                    sessionCard(group)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var packingOverlay: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(isExportingContactSheet ? "Building contact sheet…" : "Packing archive…")
                    .font(.subheadline.weight(.medium))
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var copiedNoticeOverlay: some View {
        Group {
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
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var totalFavouriteCount: Int {
        groups.reduce(0) { $0 + $1.images.count }
    }

    private var totalFavouriteBytes: Int {
        groups.reduce(0) { total, group in
            total + group.images.reduce(0) { $0 + $1.byteSize }
        }
    }

    private var activeSessionID: String? {
        guard let selectedSessionID, groups.contains(where: { $0.summary.id == selectedSessionID }) else { return nil }
        return selectedSessionID
    }

    private var selectedSessionName: String? {
        guard let activeSessionID else { return nil }
        return groups.first { $0.summary.id == activeSessionID }?.summary.name
    }

    private var sessionFilterBar: some View {
        HStack {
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
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.footnote)
                    Text(selectedSessionName ?? "All sessions")
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .accessibilityLabel("Filter by session")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var summaryLine: some View {
        let count = totalFavouriteCount
        let sizeText = ByteCountFormatter.string(fromByteCount: Int64(totalFavouriteBytes), countStyle: .file)
        return HStack(spacing: 6) {
            Image(systemName: "star.fill")
                .font(.caption)
                .foregroundStyle(accent)
            Text("\(count) starred \(count == 1 ? "image" : "images") · \(sizeText)")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var tagCounts: [FavouriteTagCount] {
        var counts: [String: Int] = [:]
        for group in groups {
            for record in group.images {
                for tag in group.tagsByImage[record.id] ?? [] {
                    counts[tag, default: 0] += 1
                }
            }
        }
        return counts
            .map { FavouriteTagCount(tag: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag < $1.tag }
    }

    private var untaggedCount: Int {
        var total = 0
        for group in groups {
            for record in group.images where (group.tagsByImage[record.id] ?? []).isEmpty {
                total += 1
            }
        }
        return total
    }

    private var hostCounts: [FavouriteHostCount] {
        var counts: [String: Int] = [:]
        for group in groups {
            for record in group.images {
                guard let host = host(of: record.url) else { continue }
                counts[host, default: 0] += 1
            }
        }
        return counts
            .map { FavouriteHostCount(host: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.host < $1.host }
    }

    private var formatCounts: [FavouriteFormatCount] {
        var counts: [String: Int] = [:]
        for group in groups {
            for record in group.images {
                let format = group.formatsByImage[record.id] ?? "Other"
                counts[format, default: 0] += 1
            }
        }
        return counts
            .map { FavouriteFormatCount(format: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.format < $1.format }
    }

    private func host(of urlString: String) -> String? {
        guard let host = URL(string: urlString)?.host?.lowercased(), !host.isEmpty else { return nil }
        return host
    }

    private var emptyResultsMessage: String {
        let scope = selectedSessionName.map { " in “\($0)”" } ?? ""
        let hasFilter = selectedHost != nil || selectedFormat != nil || minSizeKB > 0 || selectedTag != nil || untaggedOnly || selectedOrientation != .all || !galleryFilter.isEmpty
        if !query.isEmpty && hasFilter {
            return "No starred image\(scope) matches the current filters and “\(query)”."
        }
        if !query.isEmpty {
            return "No starred image\(scope) matches “\(query)”."
        }
        if let selectedHost {
            return "No starred image\(scope) came from the host “\(selectedHost)”."
        }
        if let selectedFormat {
            return "No starred image\(scope) is \(selectedFormat)."
        }
        if minSizeKB > 0 {
            return minSizeKB >= 512
                ? "No starred image\(scope) is 1 MB or larger."
                : "No starred image\(scope) is \(minSizeKB) KB or larger."
        }
        if selectedOrientation != .all {
            return selectedOrientation == .portrait
                ? "No starred image\(scope) is taller than wide."
                : "No starred image\(scope) is wider than tall."
        }
        if !galleryFilter.isEmpty {
            return "No starred image\(scope) matches the filters."
        }
        if untaggedOnly {
            return "No starred image\(scope) is untagged."
        }
        if let selectedTag {
            return "No starred image\(scope) carries the tag “\(selectedTag)”."
        }
        return "No starred image\(scope) matches."
    }

    private var hostFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    selectedHost = nil
                } label: {
                    tagChip("All hosts", isSelected: selectedHost == nil)
                }
                .buttonStyle(.plain)
                ForEach(hostCounts) { item in
                    Button {
                        selectedHost = item.host
                    } label: {
                        tagChip("\(item.host) (\(item.count))", isSelected: selectedHost == item.host)
                    }
                    .buttonStyle(.plain)
                }
                if selectedHost != nil || selectedFormat != nil || minSizeKB > 0 || selectedTag != nil || untaggedOnly || selectedOrientation != .all || !query.isEmpty {
                    Button {
                        searchText = ""
                        selectedTag = nil
                        untaggedOnly = false
                        selectedHost = nil
                        selectedFormat = nil
                        minSizeKB = 0
                        selectedOrientation = .all
                    } label: {
                        tagChip("Clear", isSelected: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear filters")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var formatFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    selectedFormat = nil
                } label: {
                    tagChip("All formats", isSelected: selectedFormat == nil)
                }
                .buttonStyle(.plain)
                ForEach(formatCounts) { item in
                    Button {
                        selectedFormat = item.format
                    } label: {
                        tagChip("\(item.format) (\(item.count))", isSelected: selectedFormat == item.format)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var sizeFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FavouritesView.sizeOptions) { option in
                    Button {
                        minSizeKB = option.kilobytes
                    } label: {
                        tagChip(option.label, isSelected: minSizeKB == option.kilobytes)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var tagFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    selectedTag = nil
                    untaggedOnly = false
                } label: {
                    tagChip("All favourites", isSelected: selectedTag == nil && !untaggedOnly)
                }
                .buttonStyle(.plain)
                if untaggedCount > 0 {
                    Button {
                        selectedTag = nil
                        untaggedOnly = true
                    } label: {
                        tagChip("Untagged (\(untaggedCount))", isSelected: untaggedOnly)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(tagCounts) { item in
                    Button {
                        selectedTag = item.tag
                        untaggedOnly = false
                    } label: {
                        tagChip("\(item.tag) (\(item.count))", isSelected: selectedTag == item.tag, tagColor: tagColors.color(for: item.tag)?.color)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var orientationFilterBar: some View {
        HStack(spacing: 8) {
            ForEach(SessionDetailView.OrientationFilter.allCases) { option in
                Button {
                    selectedOrientation = option
                } label: {
                    tagChip(option.rawValue, isSelected: selectedOrientation == option)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show \(option.rawValue.lowercased()) favourites")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func tagChip(_ text: String, isSelected: Bool, tagColor: Color? = nil) -> some View {
        let fill = tagColor ?? accent
        return Text(text)
            .font(.footnote.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? Color.white : (tagColor ?? Color.primary))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(isSelected ? fill : (tagColor.map { $0.opacity(0.16) } ?? Color(.tertiarySystemFill)))
            )
    }

    private var displayedGroups: [FavouriteGroup] {
        let sessionScoped: [FavouriteGroup]
        if let activeSessionID {
            sessionScoped = groups.filter { $0.summary.id == activeSessionID }
        } else {
            sessionScoped = groups
        }
        let matching: [FavouriteGroup]
        if query.isEmpty && selectedTag == nil && !untaggedOnly && selectedHost == nil && selectedFormat == nil && minSizeKB == 0 && selectedOrientation == .all && galleryFilter.isEmpty {
            matching = sessionScoped
        } else {
            matching = sessionScoped.compactMap { group in
                let matched = group.images.filter { matches($0, in: group) }
                guard !matched.isEmpty else { return nil }
                return FavouriteGroup(summary: group.summary, images: matched, tagsByImage: group.tagsByImage, formatsByImage: group.formatsByImage)
            }
        }
        switch sort {
        case .newest:
            return matching
        case .name:
            return matching.sorted { $0.summary.name.localizedCaseInsensitiveCompare($1.summary.name) == .orderedAscending }
        case .mostStarred:
            return matching.sorted { lhs, rhs in
                if lhs.images.count != rhs.images.count { return lhs.images.count > rhs.images.count }
                return lhs.summary.name.localizedCaseInsensitiveCompare(rhs.summary.name) == .orderedAscending
            }
        case .mostStorage:
            return matching.sorted { lhs, rhs in
                let leftStorage = lhs.images.reduce(0) { $0 + $1.byteSize }
                let rightStorage = rhs.images.reduce(0) { $0 + $1.byteSize }
                if leftStorage != rightStorage { return leftStorage > rightStorage }
                if lhs.images.count != rhs.images.count { return lhs.images.count > rhs.images.count }
                return lhs.summary.name.localizedCaseInsensitiveCompare(rhs.summary.name) == .orderedAscending
            }
        }
    }

    private func matchesOrientation(_ record: ImageRecord) -> Bool {
        switch selectedOrientation {
        case .all: return true
        case .portrait: return record.height > record.width
        case .landscape: return record.width > record.height
        }
    }

    private func matches(_ record: ImageRecord, in group: FavouriteGroup) -> Bool {
        guard matchesOrientation(record) else { return false }
        guard galleryFilter.matches(record, formatLabel: group.formatsByImage[record.id]) else { return false }
        if let selectedHost {
            guard host(of: record.url) == selectedHost else { return false }
        }
        if let selectedFormat {
            guard (group.formatsByImage[record.id] ?? "Other") == selectedFormat else { return false }
        }
        if minSizeKB > 0 && record.byteSize < minSizeKB * 1024 { return false }
        if untaggedOnly {
            guard (group.tagsByImage[record.id] ?? []).isEmpty else { return false }
        }
        if let selectedTag {
            guard (group.tagsByImage[record.id] ?? []).contains(selectedTag) else { return false }
        }
        guard !query.isEmpty else { return true }
        if group.summary.name.lowercased().contains(query) { return true }
        if record.url.lowercased().contains(query) { return true }
        if record.sourcePage.lowercased().contains(query) { return true }
        if (group.tagsByImage[record.id] ?? []).contains(where: { $0.lowercased().contains(query) }) { return true }
        return false
    }

    private func sessionCard(_ group: FavouriteGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.summary.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(group.images.count) starred")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            LazyVGrid(columns: thumbColumns, spacing: 4) {
                ForEach(group.images) { record in
                    Button {
                        if isSelecting {
                            toggleSelection(record, in: group)
                        } else {
                            open(record, in: group)
                        }
                    } label: {
                        GalleryThumb(record: record)
                            .overlay(alignment: .topTrailing) {
                                if isSelecting {
                                    selectionBadge(isOn: selection.contains(SelectionKey(sessionID: group.summary.id, imageID: record.id)))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            openTagPrompt(record, in: group)
                        } label: {
                            Label("Tag image", systemImage: "tag")
                        }
                        Button {
                            openSessionSummary = group.summary
                        } label: {
                            Label("Open session", systemImage: "photo.on.rectangle")
                        }
                        Button {
                            copyImageLink(record)
                        } label: {
                            Label("Copy link", systemImage: "link")
                        }
                        Button(role: .destructive) {
                            Task { await unfavourite(record, in: group) }
                        } label: {
                            Label("Unfavourite", systemImage: "star.slash")
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var selectionSizeText: String {
        let chosen = selection
        var bytes = 0
        for group in groups {
            for record in group.images where chosen.contains(SelectionKey(sessionID: group.summary.id, imageID: record.id)) {
                bytes += record.byteSize
            }
        }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private var selectionBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button("Select All") {
                    selection = Set(displayedGroups.flatMap { group in
                        group.images.map { SelectionKey(sessionID: group.summary.id, imageID: $0.id) }
                    })
                }
                .buttonStyle(.bordered)
                .disabled(displayedGroups.isEmpty)

                Button("Clear") {
                    selection.removeAll()
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty)

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(selection.count) selected")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if !selection.isEmpty {
                        Text(selectionSizeText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }

            HStack(spacing: 8) {
                Button(role: .destructive) {
                    confirmingUnfavourite = true
                } label: {
                    Label("Unfavourite", systemImage: "star.slash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty)

                Button {
                    saveSelectedToPhotos()
                } label: {
                    Group {
                        if isSavingSelection {
                            ProgressView()
                        } else {
                            Label("Save to Photos", systemImage: "square.and.arrow.down")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty || isSavingSelection)
                .accessibilityLabel("Save selected favourites to Photos")

                Button {
                    selectionTagText = ""
                    showingSelectionTagPrompt = true
                } label: {
                    Image(systemName: "tag")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty)
                .accessibilityLabel("Tag selected favourites")

                Button {
                    confirmingClearSelectionTags = true
                } label: {
                    Image(systemName: "tag.slash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty)
                .accessibilityLabel("Clear tags from selected favourites")

                Button {
                    copySelectedLinks()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty)
                .accessibilityLabel("Copy links")

                Button {
                    shareSelectedLinks()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty)
                .accessibilityLabel("Share links")

                Button {
                    exportSelectedArchive()
                } label: {
                    Image(systemName: "doc.zipper")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty || isExportingArchive)
                .accessibilityLabel("Export archive")

                Button(role: .destructive) {
                    confirmingDeleteSelection = true
                } label: {
                    Image(systemName: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty)
                .accessibilityLabel("Delete selected images")
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func selectionBadge(isOn: Bool) -> some View {
        ZStack {
            if isOn {
                Circle()
                    .fill(accent)
                    .frame(width: 24, height: 24)
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            } else {
                Circle()
                    .strokeBorder(Color.white, lineWidth: 2)
                    .background(Circle().fill(Color.black.opacity(0.2)))
                    .frame(width: 22, height: 22)
            }
        }
        .padding(6)
    }

    private func copyImageLink(_ record: ImageRecord) {
        UIPasteboard.general.string = record.url
        showNotice("Link copied")
    }

    private func copySelectedLinks() {
        let chosen = selection
        guard !chosen.isEmpty else { return }
        var urls: [String] = []
        for group in groups {
            for record in group.images where chosen.contains(SelectionKey(sessionID: group.summary.id, imageID: record.id)) {
                urls.append(record.url)
            }
        }
        guard !urls.isEmpty else { return }
        UIPasteboard.general.string = urls.joined(separator: "\n")
        showNotice("Copied \(urls.count) \(urls.count == 1 ? "link" : "links")")
    }

    private func shareSelectedLinks() {
        let chosen = selection
        guard !chosen.isEmpty else { return }
        var blocks: [String] = []
        for group in groups {
            let urls = group.images
                .filter { chosen.contains(SelectionKey(sessionID: group.summary.id, imageID: $0.id)) }
                .map { $0.url }
            guard !urls.isEmpty else { continue }
            blocks.append(([group.summary.name] + urls).joined(separator: "\n"))
        }
        guard !blocks.isEmpty else { return }
        let text = blocks.joined(separator: "\n\n")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("favourite-links.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func endOrStartSelecting() {
        isSelecting.toggle()
        if !isSelecting {
            selection.removeAll()
        }
    }

    private func toggleSelection(_ record: ImageRecord, in group: FavouriteGroup) {
        let key = SelectionKey(sessionID: group.summary.id, imageID: record.id)
        if selection.contains(key) {
            selection.remove(key)
        } else {
            selection.insert(key)
        }
    }

    private func performUnfavourite() {
        let chosen = selection
        guard !chosen.isEmpty else { return }
        selection.removeAll()
        Task { @MainActor in
            let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
            for (sessionID, keys) in bySession {
                let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                await database.setFavourite(ids: keys.map { $0.imageID }, value: false)
                await database.close()
            }
            showNotice(chosen.count == 1 ? "Removed 1 from favourites" : "Removed \(chosen.count) from favourites")
            await load()
            if groups.isEmpty {
                isSelecting = false
            }
        }
    }

    private func performDeleteSelection() {
        let chosen = selection
        guard !chosen.isEmpty else { return }
        selection.removeAll()
        Task { @MainActor in
            var removed = 0
            let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
            for (sessionID, keys) in bySession {
                let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                removed += await database.deleteImages(ids: keys.map { $0.imageID })
                await database.close()
            }
            showNotice(removed == 1 ? "Deleted 1 image" : "Deleted \(removed) images")
            await load()
            if groups.isEmpty {
                isSelecting = false
            }
        }
    }

    private func open(_ record: ImageRecord, in group: FavouriteGroup) {
        let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        viewerRequest = ViewerRequest(records: group.images, initialID: record.id, database: database)
    }

    private func unfavourite(_ record: ImageRecord, in group: FavouriteGroup) async {
        let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
        await database.setFavourite(ids: [record.id], value: false)
        await database.close()

        groups = groups.compactMap { existing in
            guard existing.id == group.id else { return existing }
            let remaining = existing.images.filter { $0.id != record.id }
            guard !remaining.isEmpty else { return nil }
            return FavouriteGroup(summary: existing.summary, images: remaining, tagsByImage: existing.tagsByImage, formatsByImage: existing.formatsByImage)
        }
        showNotice("Removed from favourites")
        await load()
    }

    private func openTagPrompt(_ record: ImageRecord, in group: FavouriteGroup) {
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
            let existing = await database.tags(for: record.id)
            await database.close()
            tagText = existing.joined(separator: ", ")
            tagTarget = TagTarget(record: record, group: group)
        }
    }

    private func applyTagsToSelection() {
        let chosen = selection
        let tags = CrawlSettings.terms(from: selectionTagText)
        guard !chosen.isEmpty, !tags.isEmpty else { return }
        let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
        Task { @MainActor in
            for (sessionID, keys) in bySession {
                let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                let existing = await database.allImageTags()
                var idsByExisting: [[String]: [Int64]] = [:]
                for key in keys {
                    let current = existing[key.imageID] ?? []
                    idsByExisting[current, default: []].append(key.imageID)
                }
                for (current, ids) in idsByExisting {
                    await database.setTags(ids: ids, tags: current + tags)
                }
                await database.close()
            }
            showNotice(chosen.count == 1 ? "Tagged 1 image" : "Tagged \(chosen.count) images")
            await load()
        }
    }

    private func applyTagsToShown() {
        let targets = displayedGroups
        let tags = CrawlSettings.terms(from: shownTagText)
        guard !targets.isEmpty, !tags.isEmpty else { return }
        Task { @MainActor in
            var tagged = 0
            for group in targets {
                let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                let existing = await database.allImageTags()
                for record in group.images {
                    let current = existing[record.id] ?? []
                    let missing = tags.filter { !current.contains($0) }
                    guard !missing.isEmpty else { continue }
                    await database.setTags(ids: [record.id], tags: current + missing)
                    tagged += 1
                }
                await database.close()
            }
            showNotice(tagged == 0 ? "The shown images already carry those tags" : (tagged == 1 ? "Tagged 1 image" : "Tagged \(tagged) images"))
            await load()
        }
    }

    private func clearTagsFromSelection() {
        let chosen = selection
        guard !chosen.isEmpty else { return }
        let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
        Task { @MainActor in
            for (sessionID, keys) in bySession {
                let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                await database.setTags(ids: keys.map { $0.imageID }, tags: [])
                await database.close()
            }
            showNotice(chosen.count == 1 ? "Cleared tags from 1 image" : "Cleared tags from \(chosen.count) images")
            await load()
        }
    }

    private func saveTags() {
        guard let target = tagTarget else { return }
        let tags = CrawlSettings.terms(from: tagText)
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: target.group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
            await database.setTags(ids: [target.record.id], tags: tags)
            await database.close()
            showNotice(tags.isEmpty ? "Removed tags" : "Saved tags")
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

    private func load() async {
        let summaries = await SessionStore.list()
        var found: [FavouriteGroup] = []
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let starred = await database.favouriteImages()
            let tagsByImage = await database.allImageTags()
            let formatsByImage = await database.imageFormats()
            await database.close()
            if !starred.isEmpty {
                found.append(FavouriteGroup(summary: summary, images: starred, tagsByImage: tagsByImage, formatsByImage: formatsByImage))
            }
        }
        groups = found
        let validKeys = Set(found.flatMap { group in
            group.images.map { SelectionKey(sessionID: group.summary.id, imageID: $0.id) }
        })
        selection = selection.intersection(validKeys)
        if found.isEmpty {
            isSelecting = false
            selection.removeAll()
        }
        if let selectedTag {
            let stillPresent = found.contains { group in
                group.images.contains { (group.tagsByImage[$0.id] ?? []).contains(selectedTag) }
            }
            if !stillPresent {
                self.selectedTag = nil
            }
        }
        if untaggedOnly {
            let stillPresent = found.contains { group in
                group.images.contains { (group.tagsByImage[$0.id] ?? []).isEmpty }
            }
            if !stillPresent {
                self.untaggedOnly = false
            }
        }
        if let selectedHost {
            let stillPresent = found.contains { group in
                group.images.contains { host(of: $0.url) == selectedHost }
            }
            if !stillPresent {
                self.selectedHost = nil
            }
        }
        if let selectedFormat {
            let stillPresent = found.contains { group in
                group.images.contains { (group.formatsByImage[$0.id] ?? "Other") == selectedFormat }
            }
            if !stillPresent {
                self.selectedFormat = nil
            }
        }
        if minSizeKB > 0 {
            let stillPresent = found.contains { group in
                group.images.contains { $0.byteSize >= minSizeKB * 1024 }
            }
            if !stillPresent {
                self.minSizeKB = 0
            }
        }
        if selectedOrientation != .all {
            let stillPresent = found.contains { group in
                group.images.contains { matchesOrientation($0) }
            }
            if !stillPresent {
                self.selectedOrientation = .all
            }
        }
        isLoading = false
    }

    // MARK: - Share as a link list

    private func shareFavourites() {
        let listed = displayedGroups
        guard !listed.isEmpty else { return }
        var blocks: [String] = []
        for group in listed {
            let urls = group.images.map { $0.url }.joined(separator: "\n")
            blocks.append("\(group.summary.name)\n\(urls)")
        }
        let text = blocks.joined(separator: "\n\n")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("favourites-links.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func copySummary() {
        let listed = displayedGroups
        guard !listed.isEmpty else { return }
        var lines: [String] = []
        for group in listed {
            let trimmedName = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let sessionName = trimmedName.isEmpty ? "Untitled crawl" : trimmedName
            for record in group.images {
                let size = ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file)
                lines.append("\(sessionName) · \(record.width) × \(record.height) · \(size)")
            }
        }
        guard !lines.isEmpty else { return }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        showNotice(lines.count == 1 ? "Copied 1 image" : "Copied \(lines.count) images")
    }

    private func exportCSV() {
        let listed = displayedGroups
        guard !listed.isEmpty else { return }
        var rows: [[String]] = [["Session", "Width", "Height", "File size bytes", "URL"]]
        for group in listed {
            let trimmedName = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let sessionName = trimmedName.isEmpty ? "Untitled crawl" : trimmedName
            for record in group.images {
                rows.append([
                    sessionName,
                    "\(record.width)",
                    "\(record.height)",
                    "\(record.byteSize)",
                    record.url
                ])
            }
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("favourites.csv")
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

    // MARK: - Export as a zip archive

    private func exportFavouritesArchive() {
        let listed = displayedGroups
        guard !listed.isEmpty, !isExportingArchive else { return }
        let sources = listed.map { group in
            SelectedFavouriteArchiveSource(
                sessionID: group.summary.id,
                sessionName: group.summary.name,
                imageIDs: group.images.map { $0.id }
            )
        }
        isExportingArchive = true
        archiveError = nil
        Task { @MainActor in
            do {
                let archiveURL = try await SessionArchiveExporter.exportSelectedFavourites(sessions: sources)
                isExportingArchive = false
                sharePayload = SharePayload(urls: [archiveURL])
            } catch {
                isExportingArchive = false
                archiveError = error.localizedDescription
            }
        }
    }

    private func trimImages(_ results: [(sessionID: String, ids: [Int64])]) {
        let total = results.reduce(0) { $0 + $1.ids.count }
        guard total > 0 else { return }
        Task { @MainActor in
            var moved = 0
            for result in results {
                let databaseURL = SessionStore.directory(for: result.sessionID).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                moved += await database.deleteImages(ids: result.ids)
                await database.close()
            }
            showNotice(moved > 0 ? "Moved \(moved) \(moved == 1 ? "image" : "images") to recently deleted" : "Nothing was trimmed")
            await load()
        }
    }

    private func startSlideshow() {
        let listed = displayedGroups
        let items = listed.flatMap { group in
            group.images.map { record in
                SlideshowItem(sessionID: group.summary.id, imageID: record.id)
            }
        }
        guard !items.isEmpty else { return }
        slideshowRequest = SlideshowRequest(title: "Favourites", items: items)
    }

    private func exportContactSheet(layout: ContactSheetLayout) {
        let listed = displayedGroups
        guard !listed.isEmpty, !isExportingContactSheet else { return }
        let sections = listed.map { group in
            ContactSheetSection(
                sessionID: group.summary.id,
                sessionName: group.summary.name,
                sessionDate: group.summary.createdAt,
                records: group.images
            )
        }
        isExportingContactSheet = true
        contactSheetError = nil
        Task { @MainActor in
            do {
                let pdfURL = try await ContactSheetExporter.export(sections: sections, documentTitle: "favourites", filePrefix: "contact-sheet", layout: layout)
                isExportingContactSheet = false
                sharePayload = SharePayload(urls: [pdfURL])
            } catch {
                isExportingContactSheet = false
                contactSheetError = error.localizedDescription
            }
        }
    }

    private func exportSelectedArchive() {
        let chosen = selection
        guard !chosen.isEmpty, !isExportingArchive else { return }
        let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
        var sources: [SelectedFavouriteArchiveSource] = []
        for group in groups {
            guard let keys = bySession[group.summary.id], !keys.isEmpty else { continue }
            sources.append(SelectedFavouriteArchiveSource(
                sessionID: group.summary.id,
                sessionName: group.summary.name,
                imageIDs: keys.map { $0.imageID }.sorted()
            ))
        }
        guard !sources.isEmpty else { return }
        isExportingArchive = true
        archiveError = nil
        Task { @MainActor in
            do {
                let archiveURL = try await SessionArchiveExporter.exportSelectedFavourites(sessions: sources)
                isExportingArchive = false
                sharePayload = SharePayload(urls: [archiveURL])
            } catch {
                isExportingArchive = false
                archiveError = error.localizedDescription
            }
        }
    }

    // MARK: - Save to Photos album

    private func saveToAlbum() {
        let currentGroups = displayedGroups
        guard !currentGroups.isEmpty, !isSavingToAlbum else { return }
        isSavingToAlbum = true
        Task { @MainActor in
            let status = await requestPhotoAccess()
            guard status == .authorized || status == .limited else {
                isSavingToAlbum = false
                albumMessage = "Photos access is off. Allow it in Settings to save favourites to an album."
                showingAlbumAlert = true
                return
            }

            var payloads: [Data] = []
            for group in currentGroups {
                let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                for record in group.images {
                    if let data = await database.imageData(id: record.id) {
                        payloads.append(data)
                    }
                }
                await database.close()
            }
            guard !payloads.isEmpty else {
                isSavingToAlbum = false
                albumMessage = "Could not load the starred images."
                showingAlbumAlert = true
                return
            }

            do {
                let saved = try await saveToAlbum(payloads: payloads)
                albumMessage = "Saved \(saved) \(saved == 1 ? "image" : "images") to the album \(FavouritesView.albumName)."
            } catch {
                albumMessage = "Could not save to the album: \(error.localizedDescription)"
            }
            isSavingToAlbum = false
            showingAlbumAlert = true
        }
    }

    private func saveSelectedToPhotos() {
        let chosen = selection
        guard !chosen.isEmpty, !isSavingSelection else { return }
        isSavingSelection = true
        Task { @MainActor in
            let status = await requestAddPhotoAccess()
            guard status == .authorized || status == .limited else {
                isSavingSelection = false
                photosMessage = "Photos access is off. Allow it in Settings to save favourites to Photos."
                showingPhotosAlert = true
                return
            }
            let bySession = Dictionary(grouping: chosen, by: { $0.sessionID })
            var payloads: [Data] = []
            for (sessionID, keys) in bySession {
                let databaseURL = SessionStore.directory(for: sessionID).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                for key in keys {
                    if let data = await database.imageData(id: key.imageID) {
                        payloads.append(data)
                    }
                }
                await database.close()
            }
            guard !payloads.isEmpty else {
                isSavingSelection = false
                photosMessage = "Could not load the chosen images."
                showingPhotosAlert = true
                return
            }
            do {
                try await performPhotoLibraryChanges(payloads: payloads)
                photosMessage = "Saved \(payloads.count) \(payloads.count == 1 ? "image" : "images") to Photos."
            } catch {
                photosMessage = "Could not save to Photos: \(error.localizedDescription)"
            }
            isSavingSelection = false
            showingPhotosAlert = true
        }
    }

    private func requestAddPhotoAccess() async -> PHAuthorizationStatus {
        await withCheckedContinuation { (continuation: CheckedContinuation<PHAuthorizationStatus, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func performPhotoLibraryChanges(payloads: [Data]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                for data in payloads {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, data: data, options: nil)
                }
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    let failure = error ?? NSError(domain: "ImageCrawler", code: 4, userInfo: [NSLocalizedDescriptionKey: "The photo library refused the images."])
                    continuation.resume(throwing: failure)
                }
            })
        }
    }

    private func requestPhotoAccess() async -> PHAuthorizationStatus {
        await withCheckedContinuation { (continuation: CheckedContinuation<PHAuthorizationStatus, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func saveToAlbum(payloads: [Data]) async throws -> Int {
        let albumID = try await albumIdentifier()
        guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject else {
            return 0
        }
        var added = 0
        let albumName = FavouritesView.albumName
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                guard let albumRequest = PHAssetCollectionChangeRequest(for: collection) else { return }
                var placeholders: [PHObjectPlaceholder] = []
                for data in payloads {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, data: data, options: nil)
                    if let placeholder = request.placeholderForCreatedAsset {
                        placeholders.append(placeholder)
                    }
                }
                added = placeholders.count
                albumRequest.addAssets(placeholders as NSArray)
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    let failure = error ?? NSError(domain: "ImageCrawler", code: 1, userInfo: [NSLocalizedDescriptionKey: "The photo library refused the images for \(albumName)."])
                    continuation.resume(throwing: failure)
                }
            })
        }
        return added
    }

    private func albumIdentifier() async throws -> String {
        if let existing = findAlbum()?.localIdentifier {
            return existing
        }
        var createdID: String?
        let albumName = FavouritesView.albumName
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
                createdID = request.placeholderForCreatedAssetCollection.localIdentifier
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    let failure = error ?? NSError(domain: "ImageCrawler", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not create the album \(albumName)."])
                    continuation.resume(throwing: failure)
                }
            })
        }
        guard let createdID else {
            throw NSError(domain: "ImageCrawler", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not create the album."])
        }
        return createdID
    }

    private func findAlbum() -> PHAssetCollection? {
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var found: PHAssetCollection?
        collections.enumerateObjects { collection, _, stop in
            if collection.localizedTitle == FavouritesView.albumName {
                found = collection
                stop.pointee = true
            }
        }
        return found
    }
}
