//
//  SessionDetailView.swift
//  Image Crawler
//

import SwiftUI
import UIKit
import Photos
import PhotosUI
import LocalAuthentication

struct LiveRunSheet: Identifiable {
    let id = UUID()
    let run: CrawlRun
}

struct SessionDetailView: View {
    enum ViewMode: String, CaseIterable, Identifiable {
        case images = "Images"
        case pages = "Pages"

        var id: String { rawValue }
    }

    enum GallerySort: String, CaseIterable, Identifiable {
        case newest = "Newest"
        case oldest = "Oldest first"
        case largestFile = "Largest file"
        case largestDimensions = "Largest dimensions"

        var id: String { rawValue }
    }

    enum PageResultFilter: String, CaseIterable, Identifiable {
        case all = "All results"
        case success = "Success"
        case redirect = "Redirect"
        case error = "Error"
        case none = "No response"

        var id: String { rawValue }
    }

    enum PageSort: String, CaseIterable, Identifiable {
        case depth = "Depth"
        case title = "Title"
        case newest = "Newest"
        case mostImages = "Most images"

        var id: String { rawValue }
    }

    private struct PageHostCount: Identifiable {
        let host: String
        let count: Int

        var id: String { host }
    }

    private struct ImageHostCount: Identifiable {
        let host: String
        let count: Int

        var id: String { host }
    }

    private struct ImageFormatCount: Identifiable {
        let format: String
        let count: Int

        var id: String { format }
    }

    private struct SelectionTagCount: Identifiable {
        let tag: String
        let count: Int

        var id: String { tag }
    }

    enum ThumbnailSize: String, CaseIterable, Identifiable {
        case small = "Small"
        case medium = "Medium"
        case large = "Large"

        var id: String { rawValue }

        var minimumWidth: CGFloat {
            switch self {
            case .small: return 72
            case .medium: return 108
            case .large: return 164
            }
        }
    }

    private enum TagFilterOption: Hashable {
        case all
        case anyTag
        case untagged
        case tag(String)
    }

    enum OrientationFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case portrait = "Portrait"
        case landscape = "Landscape"

        var id: String { rawValue }
    }

    let summary: SessionSummary
    var initialMode: ViewMode = .images
    var initialOverview: Bool = false
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.appAccentColor) private var accent

    @State private var records: [ImageRecord] = []
    @State private var pages: [PageRecord] = []
    @State private var database: SessionDatabase?
    @State private var openSession: OpenSession?
    @State private var sessionSettingsOverride: CrawlSettings?
    @State private var liveRun: LiveRunSheet?
    @State private var isPreparingRun = false
    @State private var recrawlRequest: RecrawlRequest?
    @State private var firstPageRequest: FirstPageRequest?
    @State private var pendingRun: CrawlRun?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isLocked = false
    @State private var isUnlocked = false
    @State private var lockStatusMessage: String?
    @State private var isAuthenticating = false
    @State private var mode: ViewMode = .images
    @State private var selected: ImageRecord?
    @State private var selectedPage: PageRecord?
    @State private var comparePair: ComparePair?
    @State private var browserTarget: BrowserTarget?

    @State private var isSelecting = false
    @State private var searchText = ""
    @State private var isAdjustingGallery = false
    @State private var minWidth = 0
    @State private var minHeight = 0
    @State private var minSizeKB = 0
    @State private var favouritesOnly = false
    @State private var thumbnailSize: ThumbnailSize = GalleryThumbnailStore.load()
    @State private var pinchColumnWidth: CGFloat?
    @State private var gallerySort: GallerySort = .newest
    @State private var tagFilter: TagFilterOption = .all
    @State private var imageHostFilter: String?
    @State private var imageFormatFilter: String?
    @State private var imageOrientationFilter: OrientationFilter = .all
    @State private var formatsByImage: [Int64: String] = [:]
    @State private var tagsByImage: [Int64: [String]] = [:]
    @State private var availableTags: [String] = []
    @State private var showingSelectionTagPrompt = false
    @State private var selectionTagText = ""
    @State private var pendingTagRemoval: String?
    @State private var confirmingClearTags = false
    @State private var confirmingClearSessionTags = false
    @State private var isAdjustingPages = false
    @State private var pageResultFilter: PageResultFilter = .all
    @State private var maxPageDepth = 0
    @State private var minPageImages = 0
    @State private var pagesWithImagesOnly = false
    @State private var pageHostFilter: String?
    @State private var pageSort: PageSort = .depth
    @State private var pendingPageDeletion: PageRecord?
    @State private var confirmingPageDelete = false
    @State private var confirmingClearFailedPages = false
    @State private var selection = Set<Int64>()
    @State private var isWorking = false
    @State private var confirmingDelete = false
    @State private var showingRename = false
    @State private var renameText = ""
    @State private var currentName = ""
    @State private var showingNotePrompt = false
    @State private var noteText = ""
    @State private var sessionNote = ""
    @State private var showingRecentlyDeleted = false
    @State private var showingTags = false
    @State private var showingOverview = false
    @State private var didOpenInitialOverview = false
    @State private var showingHosts = false
    @State private var showingNewCrawl = false
    @State private var notice: String?
    @State private var sharePayload: SharePayload?
    @State private var isExportingArchive = false
    @State private var archiveError: String?
    @State private var isExportingContactSheet = false
    @State private var contactSheetError: String?
    @State private var showingContactSheetOptions = false
    @State private var contactSheetSelectionOnly = false
    @State private var showingPhotoPicker = false
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var showingAddFromLinks = false
    @State private var showingImportAddresses = false
    @State private var showingSavePresetPrompt = false
    @State private var presetNameText = ""
    @State private var showingTagSessionPrompt = false
    @State private var sessionTagText = ""
    @State private var showingTrimSheet = false
    @State private var showingDuplicates = false
    @State private var showingBrokenLinks = false
    @State private var slideshowRequest: SlideshowRequest?
    @State private var isSavingAlbum = false
    @State private var albumMessage = ""
    @State private var showingAlbumAlert = false
    @State private var linkNotice: String?
    @State private var galleryFilter = GalleryFilter()
    @State private var showingFilterSheet = false

    private var filterKey: String {
        "session:\(summary.id)"
    }

    @ViewBuilder
    private var linkNoticeBanner: some View {
        if let linkNotice {
            Text(linkNotice)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 16)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: pinchColumnWidth ?? thumbnailSize.minimumWidth), spacing: 4, alignment: .top)]
    }

    private func nearestThumbnailSize(to width: CGFloat) -> ThumbnailSize {
        ThumbnailSize.allCases.min { lhs, rhs in
            abs(lhs.minimumWidth - width) < abs(rhs.minimumWidth - width)
        } ?? .medium
    }

    var body: some View {
        runSheetLayer
    }

    private var baseLayer: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            content
            if isExportingArchive || isExportingContactSheet {
                packingOverlay
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isExportingArchive)
        .animation(.easeInOut(duration: 0.2), value: isExportingContactSheet)
        .overlay(alignment: .bottom) {
            linkNoticeBanner
        }
    }

    private var searchLayer: some View {
        AnyView(baseLayer)
        .navigationTitle(currentName.isEmpty ? summary.name : currentName)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search image and page URLs")
        .toolbar {
            if database != nil, !isSelecting, mode == .images {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingFilterSheet = true
                    } label: {
                        Image(systemName: galleryFilter.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("Filter images")
                }
            }
            if database != nil, !isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingOverview = true
                    } label: {
                        Image(systemName: "chart.bar")
                    }
                    .accessibilityLabel("Overview")
                }
            }
            if let database, !isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        NavigationLink {
                            SessionSettingsView(
                                database: database,
                                initialSettings: currentSessionSettings,
                                onSaved: { saved in
                                    sessionSettingsOverride = saved
                                }
                            )
                        } label: {
                            Label("Crawl settings", systemImage: "slider.horizontal.3")
                        }
                        Button {
                            showingNewCrawl = true
                        } label: {
                            Label("New crawl", systemImage: "plus.circle")
                        }
                        Button {
                            showingPhotoPicker = true
                        } label: {
                            Label("Add photos", systemImage: "photo.badge.plus")
                        }
                        .disabled(isWorking)
                        Button {
                            showingAddFromLinks = true
                        } label: {
                            Label("Add from links", systemImage: "link.badge.plus")
                        }
                        .disabled(isWorking)
                        Button {
                            showingImportAddresses = true
                        } label: {
                            Label("Import addresses", systemImage: "square.and.arrow.down")
                        }
                        .disabled(isWorking)
                        Button {
                            presetNameText = currentName.isEmpty ? summary.name : currentName
                            showingSavePresetPrompt = true
                        } label: {
                            Label("Save as preset", systemImage: "bookmark")
                        }
                        Button {
                            sessionTagText = ""
                            showingTagSessionPrompt = true
                        } label: {
                            Label("Tag whole session", systemImage: "tag.circle")
                        }
                        .disabled(records.isEmpty)
                        Button {
                            showingTrimSheet = true
                        } label: {
                            Label("Trim small images", systemImage: "scissors")
                        }
                        .disabled(records.isEmpty || isWorking)
                        Button {
                            showingBrokenLinks = true
                        } label: {
                            Label("Check image links", systemImage: "link")
                        }
                        .disabled(records.isEmpty || isWorking)
                        if canContinue {
                            Button {
                                recrawlRequest = RecrawlRequest(
                                    sessionID: summary.id,
                                    sessionName: currentName.isEmpty ? summary.name : currentName
                                )
                            } label: {
                                Label("Re-crawl for new images", systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                        Button {
                            renameText = currentName.isEmpty ? summary.name : currentName
                            showingRename = true
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        if hasFailedPages {
                            Button {
                                retryFailedPages()
                            } label: {
                                Label("Retry failed pages", systemImage: "arrow.triangle.2.circlepath")
                            }
                            Button(role: .destructive) {
                                confirmingClearFailedPages = true
                            } label: {
                                Label("Clear failed pages", systemImage: "trash")
                            }
                        }
                        Button {
                            toggleLock()
                        } label: {
                            Label(isLocked ? "Unlock session" : "Lock session", systemImage: isLocked ? "lock.open" : "lock")
                        }
                        Button {
                            noteText = sessionNote
                            showingNotePrompt = true
                        } label: {
                            Label("Note", systemImage: "note.text")
                        }
                        Button {
                            showingTags = true
                        } label: {
                            Label("Tags", systemImage: "tag")
                        }
                        Button {
                            confirmingClearSessionTags = true
                        } label: {
                            Label("Clear tags", systemImage: "tag.slash")
                        }
                        .disabled(taggedImageCount == 0)
                        Button {
                            applyAutoTagRules()
                        } label: {
                            Label("Apply tag rules", systemImage: "wand.and.stars")
                        }
                        .disabled(records.isEmpty)
                        Button {
                            showingHosts = true
                        } label: {
                            Label("Hosts", systemImage: "globe")
                        }
                        NavigationLink {
                            BlockedHostsView(sessionID: summary.id, sessionName: currentName.isEmpty ? summary.name : currentName)
                        } label: {
                            Label("Blocked hosts", systemImage: "shield")
                        }
                        Button {
                            exportArchive()
                        } label: {
                            Label("Export archive", systemImage: "doc.zipper")
                        }
                        Button {
                            contactSheetSelectionOnly = false
                            showingContactSheetOptions = true
                        } label: {
                            Label("Export contact sheet", systemImage: "doc.richtext")
                        }
                        .disabled(isExportingContactSheet || displayedRecords.isEmpty)
                        Button {
                            startSlideshow()
                        } label: {
                            Label("Play slideshow", systemImage: "play.rectangle")
                        }
                        .disabled(displayedRecords.isEmpty)
                        Button {
                            saveSessionToAlbum()
                        } label: {
                            Label("Save to album", systemImage: "photo.on.rectangle.angled")
                        }
                        .disabled(isSavingAlbum)
                        Button {
                            copyAllLinks()
                        } label: {
                            Label("Copy links", systemImage: "link")
                        }
                        Button {
                            exportAddresses()
                        } label: {
                            Label("Export addresses", systemImage: "doc.plaintext")
                        }
                        .disabled(displayedRecords.isEmpty)
                        Button {
                            showingRecentlyDeleted = true
                        } label: {
                            Label("Recently deleted", systemImage: "trash")
                        }
                        Button {
                            showingDuplicates = true
                        } label: {
                            Label("Duplicates", systemImage: "square.on.square")
                        }
                        .disabled(records.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Session actions")
                }
            }
            if canContinue && !isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        continueCrawl()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Continue crawl")
                }
            }
            if mode == .pages && !displayedPages.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copyPagesSummary()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportPagesCSV()
                    } label: {
                        Image(systemName: "tablecells")
                    }
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        sharePagesList()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share pages list")
                }
            }
            if mode == .images && !records.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isSelecting ? "Done" : "Select") {
                        endOrStartSelecting()
                    }
                }
            }
        }
    }

    private var lifecycleLayer: some View {
        AnyView(searchLayer)
        .safeAreaInset(edge: .bottom) {
            if isSelecting && mode == .images {
                selectionBar
            }
        }
        .task {
            if mode != initialMode {
                mode = initialMode
            }
            await load()
            openInitialOverviewIfNeeded()
        }
        .onChange(of: isUnlocked) { _, _ in
            openInitialOverviewIfNeeded()
        }
        .onChange(of: mode) { _, _ in
            isSelecting = false
            isAdjustingGallery = false
            isAdjustingPages = false
            selection.removeAll()
            notice = nil
        }
        .onChange(of: thumbnailSize) { _, newValue in
            GalleryThumbnailStore.save(newValue)
        }
        .onAppear {
            AppLog.log("Session screen appeared: “\(summary.name)”")
            let stored = GalleryFilterStore.shared.filter(for: filterKey)
            if stored != galleryFilter {
                galleryFilter = stored
            }
        }
        .onChange(of: galleryFilter) { _, newValue in
            GalleryFilterStore.shared.set(newValue, for: filterKey)
        }
    }

    private var destinationsLayerA: some View {
        AnyView(lifecycleLayer)
        .navigationDestination(item: $selectedPage) { page in
            if let database {
                PageDetailView(page: page, database: database)
            }
        }
        .navigationDestination(item: $comparePair) { pair in
            if let database {
                CompareView(first: pair.first, second: pair.second, database: database)
            }
        }
        .navigationDestination(isPresented: $showingRecentlyDeleted) {
            if let database {
                RecentlyDeletedView(database: database, onRestored: {
                    Task { await reloadRecords() }
                })
            }
        }
    }

    private var destinationsLayerB: some View {
        AnyView(destinationsLayerA)
        .navigationDestination(isPresented: $showingOverview) {
            if let database {
                SessionOverviewView(summary: summary, database: database, onOpenTag: { tag in
                    openGallery(tag: tag)
                })
            }
        }
        .navigationDestination(isPresented: $showingTags) {
            if let database {
                SessionTagsView(database: database, onChanged: {
                    Task { await reloadTags() }
                }, onOpenTag: { tag in
                    openGallery(tag: tag)
                })
            }
        }
        .navigationDestination(isPresented: $showingHosts) {
            if let database {
                SessionHostsView(summary: summary, database: database, onOpenHost: { host in
                    openImages(host: host)
                })
            }
        }
        .navigationDestination(isPresented: $showingDuplicates) {
            DuplicateImagesView(initialSessionID: summary.id)
        }
        .navigationDestination(isPresented: $showingBrokenLinks) {
            if let database {
                BrokenLinksView(summary: summary, database: database)
            }
        }
    }

    private var sheetsLayer: some View {
        AnyView(destinationsLayerB)
        .sheet(item: $selected, onDismiss: {
            Task { await reloadRecords() }
        }) { record in
            if let database {
                ImageViewer(records: records, initialID: record.id, database: database)
            }
        }
        .sheet(item: $browserTarget) { target in
            InAppBrowserView(url: target.url)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(isPresented: $showingNewCrawl) {
            NewCrawlView(initialSettings: currentSessionSettings)
        }
        .sheet(isPresented: $showingFilterSheet) {
            GalleryFilterSheet(filter: $galleryFilter)
        }
        .sheet(isPresented: $showingTagSessionPrompt) {
            TagEntrySheet(
                title: "Tag whole session",
                message: "Labels are added to every image in this session, keeping the tags each image already has.",
                text: $sessionTagText
            ) {
                applyTagsToWholeSession()
            }
        }
        .sheet(isPresented: $showingTrimSheet) {
            TrimSmallImagesSheet(sources: [
                TrimSource(id: summary.id, name: currentName.isEmpty ? summary.name : currentName, records: records)
            ]) { results in
                let ids = results.first?.ids ?? []
                trimImages(ids: ids)
            }
        }
        .sheet(isPresented: $showingAddFromLinks) {
            if let database {
                AddFromLinksSheet(database: database, userAgent: currentSessionSettings.userAgent) {
                    Task { await reloadRecords() }
                }
            }
        }
        .sheet(isPresented: $showingImportAddresses) {
            if let database {
                ImportAddressesSheet(database: database, userAgent: currentSessionSettings.userAgent) {
                    Task { await reloadRecords() }
                }
            }
        }
        .sheet(isPresented: $showingContactSheetOptions, onDismiss: {
            contactSheetSelectionOnly = false
        }) {
            ContactSheetOptionsSheet { layout in
                if contactSheetSelectionOnly {
                    contactSheetSelectionOnly = false
                    exportSelectedContactSheet(layout: layout)
                } else {
                    exportContactSheet(layout: layout)
                }
            }
        }
        .fullScreenCover(item: $slideshowRequest) { request in
            SlideshowView(title: request.title, items: request.items)
        }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoSelection, maxSelectionCount: 50, matching: .images, photoLibrary: .shared())
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            let picked = items
            photoSelection = []
            addPhotosFromLibrary(picked)
        }
    }

    private var dialogsLayerA: some View {
        AnyView(sheetsLayer)
        .confirmationDialog(
            "Clear tags?",
            isPresented: $confirmingClearTags,
            titleVisibility: .visible
        ) {
            Button("Clear tags", role: .destructive) {
                clearTagsFromSelection()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(selection.count == 1 ? "1 image will lose all its tags." : "\(selection.count) images will lose all their tags.")
        }
        .confirmationDialog(
            "Clear all tags?",
            isPresented: $confirmingClearSessionTags,
            titleVisibility: .visible
        ) {
            Button("Clear tags", role: .destructive) {
                clearAllSessionTags()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let count = taggedImageCount
            Text(count == 1 ? "1 image in this session carries tags. They will be removed from it." : "\(count) images in this session carry tags. They will all be removed.")
        }
        .confirmationDialog(
            selection.count == 1 ? "Delete 1 image?" : "Delete \(selection.count) images?",
            isPresented: $confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteSelected()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They will be removed from this session permanently.")
        }
    }

    private var dialogsLayerB: some View {
        AnyView(dialogsLayerA)
        .confirmationDialog(
            "Remove this page?",
            isPresented: $confirmingPageDelete,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let page = pendingPageDeletion {
                    deletePage(page)
                }
                pendingPageDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                pendingPageDeletion = nil
            }
        } message: {
            Text("Its row will be removed from this session. Its images stay in the session.")
        }
        .confirmationDialog(
            failedPageCount == 1 ? "Clear 1 failed page?" : "Clear \(failedPageCount) failed pages?",
            isPresented: $confirmingClearFailedPages,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) {
                clearFailedPages()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Their rows will be removed from this session. Their images stay in the session.")
        }
    }

    private var alertsLayerA: some View {
        AnyView(dialogsLayerB)
        .alert("Rename session", isPresented: $showingRename) {
            TextField("Session name", text: $renameText)
            Button("Save") {
                renameSession()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The new name is saved with this session.")
        }
        .sheet(isPresented: $showingSelectionTagPrompt) {
            TagEntrySheet(
                title: selection.count == 1 ? "Tag image" : "Tag \(selection.count) images",
                message: "Labels are stored with each chosen image in this session. Leave empty to remove tags.",
                text: $selectionTagText
            ) {
                applyTagsToSelection()
            }
        }
    }

    private var alertsLayerB: some View {
        AnyView(alertsLayerA)
        .alert(
            removeTagAlertTitle,
            isPresented: pendingTagRemovalBinding,
            presenting: pendingTagRemoval
        ) { tag in
            Button("Remove", role: .destructive) {
                removeTagFromSelection(tag)
            }
            Button("Cancel", role: .cancel) {
                pendingTagRemoval = nil
            }
        } message: { tag in
            let count = selectedTagCounts.first { $0.tag == tag }?.count ?? 0
            Text("“\(tag)” is removed from \(count) \(count == 1 ? "image" : "images") in this session.")
        }
        .alert("Session note", isPresented: $showingNotePrompt) {
            TextField("Short note", text: $noteText)
            Button("Save") {
                saveNote()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The note is shown at the top of the session overview. Leave empty to remove it.")
        }
    }

    private var alertsLayerC: some View {
        AnyView(alertsLayerB)
        .alert("Export failed", isPresented: archiveErrorBinding) {
            Button("OK", role: .cancel) {
                archiveError = nil
            }
        } message: {
            Text(archiveError ?? "")
        }
        .alert("Contact sheet", isPresented: contactSheetErrorBinding) {
            Button("OK", role: .cancel) {
                contactSheetError = nil
            }
        } message: {
            Text(contactSheetError ?? "")
        }
        .alert("Save to album", isPresented: $showingAlbumAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(albumMessage)
        }
        .alert("Save as preset", isPresented: $showingSavePresetPrompt) {
            TextField("Preset name", text: $presetNameText)
            Button("Save") {
                let name = presetNameText
                presetNameText = ""
                saveSessionAsPreset(named: name)
            }
            Button("Cancel", role: .cancel) {
                presetNameText = ""
            }
        } message: {
            Text("Saves this session's start addresses and crawl settings as a new preset.")
        }
    }

    private var runSheetLayer: some View {
        AnyView(alertsLayerC)
        .sheet(item: $firstPageRequest, onDismiss: {
            startPendingRun()
        }) { request in
            FirstPageBrowserView(request: request) { proceed in
                if !proceed {
                    pendingRun = nil
                    isPreparingRun = false
                }
                firstPageRequest = nil
            }
        }
        .sheet(item: $liveRun, onDismiss: {
            Task { await load() }
        }) { item in
            NavigationStack {
                LiveCrawlView(run: item.run, onDone: {
                    liveRun = nil
                })
            }
            .onDisappear {
                item.run.stop()
            }
        }
        .sheet(item: $recrawlRequest, onDismiss: {
            Task { await load() }
        }) { request in
            RecrawlFlowView(request: request)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView()
        } else if isLocked && !isUnlocked {
            lockedView
        } else if let loadError {
            ContentUnavailableView("Could not open session", systemImage: "exclamationmark.triangle", description: Text(loadError))
        } else if records.isEmpty && pages.isEmpty {
            ContentUnavailableView("Nothing saved", systemImage: "photo.on.rectangle", description: Text("This crawl did not save any pages or images."))
        } else {
            VStack(spacing: 0) {
                header
                Picker("View", selection: $mode) {
                    ForEach(ViewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                switch mode {
                case .images:
                    if records.isEmpty {
                        ContentUnavailableView("No images", systemImage: "photo.on.rectangle", description: Text("This crawl did not save any images."))
                    } else {
                        VStack(spacing: 0) {
                            galleryControls
                            if !galleryFilter.isEmpty {
                                GalleryFilterChipBar(filter: $galleryFilter)
                            }
                            if displayedRecords.isEmpty {
                                if filteredRecords.isEmpty {
                                    ContentUnavailableView.search(text: searchText)
                                } else {
                                    ContentUnavailableView("No images match the filters", systemImage: "slider.horizontal.3", description: Text("Try a smaller minimum width, height or file size."))
                                }
                            } else {
                                imagesTab
                            }
                        }
                    }
                case .pages:
                    if pages.isEmpty {
                        ContentUnavailableView("No pages", systemImage: "doc.text", description: Text("This crawl did not record any pages."))
                    } else {
                        VStack(spacing: 0) {
                            pageControls
                            if displayedPages.isEmpty {
                                if filteredPages.isEmpty {
                                    ContentUnavailableView.search(text: searchText)
                                } else {
                                    ContentUnavailableView("No pages match the filters", systemImage: "line.3.horizontal.decrease.circle", description: Text("Try another HTTP result, host or a greater max depth."))
                                }
                            } else {
                                pagesTab
                            }
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !summary.startURL.isEmpty {
                Text(summary.startURL)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            Text("\(records.count) images · \(pages.count) pages · \(summary.createdAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var normalizedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var pageTitleLookup: [String: String] {
        var lookup: [String: String] = [:]
        for page in pages {
            if page.hasTitle, let title = page.title {
                lookup[page.url] = title.lowercased()
            }
        }
        return lookup
    }

    private var filteredRecords: [ImageRecord] {
        let query = normalizedQuery
        guard !query.isEmpty else { return records }
        let titles = pageTitleLookup
        return records.filter { record in
            if record.url.lowercased().contains(query) || record.sourcePage.lowercased().contains(query) {
                return true
            }
            if let title = titles[record.sourcePage], title.contains(query) {
                return true
            }
            if (tagsByImage[record.id] ?? []).contains(where: { $0.contains(query) }) {
                return true
            }
            return false
        }
    }

    private var displayedRecords: [ImageRecord] {
        let items = filteredRecords.filter { record in
            if favouritesOnly && !record.favourite { return false }
            switch tagFilter {
            case .all:
                break
            case .anyTag:
                if (tagsByImage[record.id] ?? []).isEmpty { return false }
            case .untagged:
                if !(tagsByImage[record.id] ?? []).isEmpty { return false }
            case .tag(let tag):
                if !(tagsByImage[record.id] ?? []).contains(tag) { return false }
            }
            if minWidth > 0 && record.width < minWidth { return false }
            if minHeight > 0 && record.height < minHeight { return false }
            if minSizeKB > 0 && record.byteSize < minSizeKB * 1024 { return false }
            guard galleryFilter.matches(record, formatLabel: formatsByImage[record.id]) else { return false }
            if let imageHostFilter {
                guard SessionDetailView.host(of: record.url) == imageHostFilter else { return false }
            }
            if let imageFormatFilter {
                guard (formatsByImage[record.id] ?? "Other") == imageFormatFilter else { return false }
            }
            switch imageOrientationFilter {
            case .all:
                break
            case .portrait:
                guard record.height > record.width else { return false }
            case .landscape:
                guard record.width > record.height else { return false }
            }
            return true
        }
        switch gallerySort {
        case .newest:
            return items.sorted { $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id > $1.id }
        case .oldest:
            return items.sorted { $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.id < $1.id }
        case .largestFile:
            return items.sorted { $0.byteSize != $1.byteSize ? $0.byteSize > $1.byteSize : $0.id > $1.id }
        case .largestDimensions:
            return items.sorted { lhs, rhs in
                let leftArea = lhs.width * lhs.height
                let rightArea = rhs.width * rhs.height
                return leftArea != rightArea ? leftArea > rightArea : lhs.id > rhs.id
            }
        }
    }

    private var gallerySummary: String {
        var parts: [String] = [gallerySort.rawValue]
        if favouritesOnly {
            parts.append("Favourites")
        }
        switch tagFilter {
        case .all:
            break
        case .anyTag:
            parts.append("Any tag")
        case .untagged:
            parts.append("Untagged")
        case .tag(let tag):
            parts.append("#\(tag)")
        }
        if minWidth > 0 || minHeight > 0 {
            parts.append("≥ \(minWidth)×\(minHeight)")
        }
        if minSizeKB > 0 {
            parts.append("≥ \(minSizeKB) KB")
        }
        if let imageHostFilter {
            parts.append(imageHostFilter)
        }
        if let imageFormatFilter {
            parts.append(imageFormatFilter)
        }
        if imageOrientationFilter != .all {
            parts.append(imageOrientationFilter.rawValue)
        }
        return parts.joined(separator: " · ")
    }

    private var hasGalleryFiltersToClear: Bool {
        gallerySort != .newest || favouritesOnly || tagFilter != .all || imageHostFilter != nil || imageFormatFilter != nil || imageOrientationFilter != .all || minWidth > 0 || minHeight > 0 || minSizeKB > 0 || !galleryFilter.isEmpty
    }

    private func clearGalleryFilters() {
        gallerySort = .newest
        favouritesOnly = false
        tagFilter = .all
        imageHostFilter = nil
        imageFormatFilter = nil
        imageOrientationFilter = .all
        minWidth = 0
        minHeight = 0
        minSizeKB = 0
        galleryFilter = GalleryFilter()
    }

    private func openGallery(tag: String) {
        mode = .images
        isAdjustingGallery = false
        tagFilter = .tag(tag)
        showingTags = false
        showingOverview = false
    }

    private func openImages(host: String) {
        mode = .images
        isAdjustingGallery = false
        imageHostFilter = host
        showingHosts = false
    }

    private var imageHostCounts: [ImageHostCount] {
        var counts: [String: Int] = [:]
        for record in records {
            guard let host = SessionDetailView.host(of: record.url) else { continue }
            counts[host, default: 0] += 1
        }
        return counts
            .map { ImageHostCount(host: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.host < $1.host }
    }

    private var imageFormatCounts: [ImageFormatCount] {
        var counts: [String: Int] = [:]
        for record in records {
            counts[formatsByImage[record.id] ?? "Other", default: 0] += 1
        }
        return counts
            .map { ImageFormatCount(format: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.format < $1.format }
    }

    private var tagCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for record in records {
            for tag in tagsByImage[record.id] ?? [] {
                counts[tag, default: 0] += 1
            }
        }
        return counts
    }

    private var tagFilterPlaceholder: String {
        switch tagFilter {
        case .all: return "All images"
        case .anyTag: return "Any tag"
        case .untagged: return "Untagged"
        case .tag(let tag): return "#\(tag)"
        }
    }

    @ViewBuilder
    private var galleryControls: some View {
        if isAdjustingGallery {
            filterPanel
        } else {
            HStack {
                Button {
                    withAnimation(.snappy) {
                        isAdjustingGallery = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3")
                        Text(gallerySummary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                    }
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Filter and sort")
                if imageHostFilter != nil {
                    Button {
                        imageHostFilter = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear host filter")
                }
                if imageFormatFilter != nil {
                    Button {
                        imageFormatFilter = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear format filter")
                }
                if imageOrientationFilter != .all {
                    Button {
                        imageOrientationFilter = .all
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear orientation filter")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private var filterPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Filter and sort")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear filters") {
                    clearGalleryFilters()
                }
                .font(.footnote.weight(.semibold))
                .disabled(!hasGalleryFiltersToClear)
                Button("Done") {
                    withAnimation(.snappy) {
                        isAdjustingGallery = false
                    }
                }
                .font(.footnote.weight(.semibold))
            }

            HStack {
                Text("Sort by")
                Spacer()
                Picker("Sort by", selection: $gallerySort) {
                    ForEach(GallerySort.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.menu)
            }

            Toggle("Favourites only", isOn: $favouritesOnly)

            HStack {
                Text("Tag")
                Spacer()
                Menu {
                    Button("All images") {
                        tagFilter = .all
                    }
                    Button("Any tag") {
                        tagFilter = .anyTag
                    }
                    Button("Untagged") {
                        tagFilter = .untagged
                    }
                    ForEach(availableTags, id: \.self) { tag in
                        Button("\(tag) (\(tagCounts[tag] ?? 0))") {
                            tagFilter = .tag(tag)
                        }
                    }
                } label: {
                    Text(tagFilterPlaceholder)
                }
            }

            if !imageHostCounts.isEmpty {
                HStack {
                    Text("Host")
                    Spacer()
                    Picker("Host", selection: $imageHostFilter) {
                        Text("All hosts").tag(String?.none)
                        ForEach(imageHostCounts) { item in
                            Text("\(item.host) (\(item.count))").tag(String?.some(item.host))
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            if !imageFormatCounts.isEmpty {
                HStack {
                    Text("Format")
                    Spacer()
                    Picker("Format", selection: $imageFormatFilter) {
                        Text("All formats").tag(String?.none)
                        ForEach(imageFormatCounts) { item in
                            Text("\(item.format) (\(item.count))").tag(String?.some(item.format))
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            HStack {
                Text("Orientation")
                Spacer()
                Picker("Orientation", selection: $imageOrientationFilter) {
                    ForEach(OrientationFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack {
                Text("Thumbnails")
                Spacer()
                Picker("Thumbnail size", selection: $thumbnailSize) {
                    ForEach(ThumbnailSize.allCases) { size in
                        Text(size.rawValue).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 200)
            }

            Stepper(value: $minWidth, in: 0...8000, step: 100) {
                valueRow("Min width", value: minWidth == 0 ? "Off" : "\(minWidth) px")
            }
            Stepper(value: $minHeight, in: 0...8000, step: 100) {
                valueRow("Min height", value: minHeight == 0 ? "Off" : "\(minHeight) px")
            }
            Stepper(value: $minSizeKB, in: 0...20000, step: 50) {
                valueRow("Min file size", value: minSizeKB == 0 ? "Off" : "\(minSizeKB) KB")
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func valueRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var filteredPages: [PageRecord] {
        let query = normalizedQuery
        guard !query.isEmpty else { return pages }
        return pages.filter { page in
            page.url.lowercased().contains(query) || ((page.title ?? "").lowercased().contains(query))
        }
    }

    private var displayedPages: [PageRecord] {
        let items = filteredPages.filter { page in
            if !matchesPageResult(page) { return false }
            if maxPageDepth > 0 && page.depth > maxPageDepth { return false }
            if minPageImages > 0 && page.imageCount < minPageImages { return false }
            if pagesWithImagesOnly && page.imageCount == 0 { return false }
            if let pageHostFilter {
                guard SessionDetailView.host(of: page.url) == pageHostFilter else { return false }
            }
            return true
        }
        switch pageSort {
        case .depth:
            return items.sorted { $0.depth != $1.depth ? $0.depth < $1.depth : $0.crawledAt < $1.crawledAt }
        case .title:
            return items.sorted { $0.displayTitle.lowercased() < $1.displayTitle.lowercased() }
        case .newest:
            return items.sorted { $0.crawledAt > $1.crawledAt }
        case .mostImages:
            return items.sorted { lhs, rhs in
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                if lhs.depth != rhs.depth { return lhs.depth < rhs.depth }
                return lhs.crawledAt < rhs.crawledAt
            }
        }
    }

    private func matchesPageResult(_ page: PageRecord) -> Bool {
        switch pageResultFilter {
        case .all:
            return true
        case .success:
            return (200..<300).contains(page.status)
        case .redirect:
            return (300..<400).contains(page.status)
        case .error:
            return (400..<600).contains(page.status)
        case .none:
            return page.status == 0 || !(200..<600).contains(page.status)
        }
    }

    private var pageHostCounts: [PageHostCount] {
        var counts: [String: Int] = [:]
        for page in pages {
            guard let host = SessionDetailView.host(of: page.url) else { continue }
            counts[host, default: 0] += 1
        }
        return counts
            .map { PageHostCount(host: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.host < $1.host }
    }

    private static func host(of urlString: String) -> String? {
        guard let host = URL(string: urlString)?.host?.lowercased(), !host.isEmpty else { return nil }
        return host
    }

    private var pagesSummary: String {
        var parts: [String] = [pageSort.rawValue]
        if pageResultFilter != .all {
            parts.append(pageResultFilter.rawValue)
        }
        if maxPageDepth > 0 {
            parts.append("≤ depth \(maxPageDepth)")
        }
        if minPageImages > 0 {
            parts.append("≥ \(minPageImages) \(minPageImages == 1 ? "image" : "images")")
        }
        if pagesWithImagesOnly {
            parts.append("With images")
        }
        if let pageHostFilter {
            parts.append(pageHostFilter)
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var pageControls: some View {
        if isAdjustingPages {
            pageFilterPanel
        } else {
            HStack {
                Button {
                    withAnimation(.snappy) {
                        isAdjustingPages = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3")
                        Text(pagesSummary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                    }
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Filter and sort pages")
                if pageHostFilter != nil {
                    Button {
                        pageHostFilter = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear host filter")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private var hasPageFiltersToClear: Bool {
        pageSort != .depth || pageResultFilter != .all || maxPageDepth > 0 || minPageImages > 0 || pagesWithImagesOnly || pageHostFilter != nil
    }

    private func clearPageFilters() {
        pageSort = .depth
        pageResultFilter = .all
        maxPageDepth = 0
        minPageImages = 0
        pagesWithImagesOnly = false
        pageHostFilter = nil
    }

    private var pageFilterPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Filter and sort")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear filters") {
                    clearPageFilters()
                }
                .font(.footnote.weight(.semibold))
                .disabled(!hasPageFiltersToClear)
                Button("Done") {
                    withAnimation(.snappy) {
                        isAdjustingPages = false
                    }
                }
                .font(.footnote.weight(.semibold))
            }

            HStack {
                Text("Sort by")
                Spacer()
                Picker("Sort by", selection: $pageSort) {
                    ForEach(PageSort.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack {
                Text("HTTP result")
                Spacer()
                Picker("HTTP result", selection: $pageResultFilter) {
                    ForEach(PageResultFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.menu)
            }

            Stepper(value: $maxPageDepth, in: 0...20, step: 1) {
                valueRow("Max depth", value: maxPageDepth == 0 ? "Off" : "\(maxPageDepth)")
            }

            Stepper(value: $minPageImages, in: 0...100, step: 1) {
                valueRow("Min images", value: minPageImages == 0 ? "Off" : "\(minPageImages)")
            }

            Toggle("With images only", isOn: $pagesWithImagesOnly)

            if !pageHostCounts.isEmpty {
                HStack {
                    Text("Host")
                    Spacer()
                    Picker("Host", selection: $pageHostFilter) {
                        Text("All hosts").tag(String?.none)
                        ForEach(pageHostCounts) { item in
                            Text("\(item.host) (\(item.count))").tag(String?.some(item.host))
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var imagesTab: some View {
        ScrollView {
            LazyVGrid(columns: gridColumns, spacing: 4) {
                ForEach(displayedRecords) { record in
                    Button {
                        if isSelecting {
                            toggleSelection(record.id)
                        } else {
                            selected = record
                        }
                    } label: {
                        GalleryThumb(record: record)
                            .overlay(alignment: .topTrailing) {
                                if isSelecting {
                                    selectionBadge(isOn: selection.contains(record.id))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        let proposed = thumbnailSize.minimumWidth * value
                        pinchColumnWidth = min(max(proposed, ThumbnailSize.small.minimumWidth), ThumbnailSize.large.minimumWidth)
                    }
                    .onEnded { value in
                        let proposed = thumbnailSize.minimumWidth * value
                        thumbnailSize = nearestThumbnailSize(to: proposed)
                        pinchColumnWidth = nil
                    }
            )
        }
        .onAppear {
            AppLog.log("Gallery shown: \(displayedRecords.count) images, \(displayedPages.count) pages")
        }
    }

    private var pagesTab: some View {
        List {
            ForEach(displayedPages) { page in
                Button {
                    open(page)
                } label: {
                    PageRow(page: page)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        requestDeletePage(page)
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button {
                        crawlFrom(page)
                    } label: {
                        Label("Crawl from here", systemImage: "arrow.clockwise")
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var selectionBar: some View {
        VStack(spacing: 10) {
            if let notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 8) {
                Button(allSelected ? "Clear" : "Select All") {
                    if allSelected {
                        selection.removeAll()
                    } else {
                        selection = Set(records.map { $0.id })
                    }
                    notice = nil
                }
                .buttonStyle(.bordered)
                .disabled(isWorking)

                if filtersActive && !displayedRecords.isEmpty {
                    Button(allShownSelected ? "Clear Shown" : "Select Shown") {
                        if allShownSelected {
                            for record in displayedRecords {
                                selection.remove(record.id)
                            }
                        } else {
                            for record in displayedRecords {
                                selection.insert(record.id)
                            }
                        }
                        notice = nil
                    }
                    .buttonStyle(.bordered)
                    .disabled(isWorking)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(selection.count) selected")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if !selection.isEmpty {
                        Text(selectionTotalsText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }

            if isWorking {
                ProgressView()
            } else {
                HStack(spacing: 8) {
                    Button {
                        starSelected()
                    } label: {
                        Image(systemName: allSelectedStarred ? "star.fill" : "star")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel(allSelectedStarred ? "Remove star from selected images" : "Star selected images")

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
                        copySelectedImages()
                    } label: {
                        Image(systemName: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Copy images")

                    Button {
                        saveSelected()
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Save to Photos")

                    Button {
                        shareSelected()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Share")

                    Button {
                        exportSelectedArchive()
                    } label: {
                        Image(systemName: "doc.zipper")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Export archive")

                    Button {
                        contactSheetSelectionOnly = true
                        showingContactSheetOptions = true
                    } label: {
                        Image(systemName: "doc.richtext")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty || isExportingContactSheet)
                    .accessibilityLabel("Export contact sheet")

                    Button {
                        startCompare()
                    } label: {
                        Image(systemName: "rectangle.split.2x1")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.count != 2)
                    .accessibilityLabel("Compare selected images")

                    Button {
                        selectionTagText = ""
                        showingSelectionTagPrompt = true
                    } label: {
                        Image(systemName: "tag")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Tag selected images")

                    Menu {
                        ForEach(selectedTagCounts) { item in
                            Button("\(item.tag) (\(item.count))") {
                                pendingTagRemoval = item.tag
                            }
                        }
                    } label: {
                        Image(systemName: "tag.slash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty || selectedTagCounts.isEmpty)
                    .accessibilityLabel("Remove tag from selected images")

                    Button(role: .destructive) {
                        confirmingClearTags = true
                    } label: {
                        Image(systemName: "tag.slash.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Clear tags from selected images")

                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        Image(systemName: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Delete selected images")
                }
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

    private var allSelected: Bool {
        !records.isEmpty && selection.count == records.count
    }

    private var filtersActive: Bool {
        !normalizedQuery.isEmpty || favouritesOnly || tagFilter != .all || minWidth > 0 || minHeight > 0 || minSizeKB > 0 || imageHostFilter != nil || imageFormatFilter != nil || imageOrientationFilter != .all
    }

    private var allShownSelected: Bool {
        !displayedRecords.isEmpty && displayedRecords.allSatisfy { selection.contains($0.id) }
    }

    private var currentSessionSettings: CrawlSettings {
        sessionSettingsOverride ?? openSession?.settings ?? settingsStore.settings
    }

    private var hasFailedPages: Bool {
        pages.contains { $0.status == 0 || $0.status >= 400 }
    }

    private var failedPageCount: Int {
        pages.filter { $0.status == 0 || $0.status >= 400 }.count
    }

    private var allSelectedStarred: Bool {
        !selection.isEmpty && records.filter { selection.contains($0.id) }.allSatisfy { $0.favourite }
    }

    private var selectedTagCounts: [SelectionTagCount] {
        var counts: [String: Int] = [:]
        for id in selection {
            for tag in tagsByImage[id] ?? [] {
                counts[tag, default: 0] += 1
            }
        }
        return counts
            .map { SelectionTagCount(tag: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag < $1.tag }
    }

    private var selectionTotalsText: String {
        let chosen = records.filter { selection.contains($0.id) }
        let bytes = chosen.reduce(0) { $0 + $1.byteSize }
        let imageText = "\(chosen.count) \(chosen.count == 1 ? "image" : "images")"
        let sizeText = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        return "\(imageText) · \(sizeText)"
    }

    private var removeTagAlertTitle: String {
        guard let pendingTagRemoval else { return "Remove tag?" }
        return "Remove “\(pendingTagRemoval)”?"
    }

    private var pendingTagRemovalBinding: Binding<Bool> {
        Binding(get: { pendingTagRemoval != nil }, set: { if !$0 { pendingTagRemoval = nil } })
    }

    private var archiveErrorBinding: Binding<Bool> {
        Binding(get: { archiveError != nil }, set: { if !$0 { archiveError = nil } })
    }

    private var contactSheetErrorBinding: Binding<Bool> {
        Binding(get: { contactSheetError != nil }, set: { if !$0 { contactSheetError = nil } })
    }

    private func startCompare() {
        let chosen = records.filter { selection.contains($0.id) }
        guard chosen.count == 2 else { return }
        comparePair = ComparePair(first: chosen[0], second: chosen[1])
    }

    private func copySelectedImages() {
        guard let database, !selection.isEmpty, !isWorking else { return }
        let ids = orderedSelectionIDs
        isWorking = true
        notice = nil
        Task { @MainActor in
            var images: [UIImage] = []
            for id in ids {
                if let data = await database.imageData(id: id), let image = UIImage(data: data) {
                    images.append(image)
                }
            }
            isWorking = false
            guard !images.isEmpty else {
                notice = "Could not load the selected images."
                return
            }
            if images.count == 1 {
                UIPasteboard.general.image = images[0]
            } else {
                UIPasteboard.general.images = images
            }
            let message = "Copied \(images.count) \(images.count == 1 ? "image" : "images")"
            notice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if notice == message {
                    notice = nil
                }
            }
        }
    }

    private func copyAllLinks() {
        var lines: [String] = []
        lines.append(contentsOf: displayedPages.map { $0.url })
        lines.append(contentsOf: displayedRecords.map { $0.url })
        var seen = Set<String>()
        let unique = lines.filter { !$0.isEmpty && seen.insert($0).inserted }
        guard !unique.isEmpty else {
            showLinkNotice("No links to copy")
            return
        }
        UIPasteboard.general.string = unique.joined(separator: "\n")
        showLinkNotice("Copied \(unique.count) \(unique.count == 1 ? "link" : "links")")
    }

    private func showLinkNotice(_ message: String) {
        linkNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if linkNotice == message {
                linkNotice = nil
            }
        }
    }

    private func copySelectedLinks() {
        let urls = records.filter { selection.contains($0.id) }.map { $0.url }
        guard !urls.isEmpty else { return }
        UIPasteboard.general.string = urls.joined(separator: "\n")
        let message = "Copied \(urls.count) \(urls.count == 1 ? "link" : "links")"
        notice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if notice == message {
                notice = nil
            }
        }
    }

    private func starSelected() {
        guard let database, !selection.isEmpty, !isWorking else { return }
        let ids = Array(selection)
        let newValue = !allSelectedStarred
        isWorking = true
        notice = nil
        Task { @MainActor in
            await database.setFavourite(ids: ids, value: newValue)
            records = await database.records()
            isWorking = false
            if newValue {
                notice = "Starred \(ids.count) \(ids.count == 1 ? "image" : "images")"
            } else {
                notice = "Removed star from \(ids.count) \(ids.count == 1 ? "image" : "images")"
            }
        }
    }

    private func reloadRecords() async {
        guard let database else { return }
        records = await database.records()
        pages = await database.pages()
        formatsByImage = await database.imageFormats()
        if let imageFormatFilter, !formatsByImage.values.contains(imageFormatFilter) {
            self.imageFormatFilter = nil
        }
        await reloadTags()
    }

    private func reloadTags() async {
        guard let database else { return }
        tagsByImage = await database.allImageTags()
        availableTags = await database.allTags()
        if case .tag(let tag) = tagFilter, !availableTags.contains(tag) {
            tagFilter = .all
        }
    }

    private func trimImages(ids: [Int64]) {
        guard let database, !ids.isEmpty, !isWorking else { return }
        isWorking = true
        Task { @MainActor in
            let removed = await database.deleteImages(ids: ids)
            isWorking = false
            await reloadRecords()
            if removed > 0 {
                showLinkNotice("Moved \(removed) \(removed == 1 ? "image" : "images") to recently deleted")
            } else {
                showLinkNotice("Nothing was trimmed")
            }
        }
    }

    private func applyTagsToWholeSession() {
        guard let database, !records.isEmpty, !isWorking else { return }
        let tags = CrawlSettings.terms(from: sessionTagText)
        guard !tags.isEmpty else {
            showLinkNotice("No labels to add")
            return
        }
        let targets = records
        let existingTags = tagsByImage
        isWorking = true
        Task { @MainActor in
            var tagged = 0
            for record in targets {
                let current = existingTags[record.id] ?? []
                let additions = tags.filter { !current.contains($0) }
                guard !additions.isEmpty else { continue }
                await database.setTags(ids: [record.id], tags: current + additions)
                tagged += 1
            }
            isWorking = false
            await reloadTags()
            if tagged > 0 {
                showLinkNotice("Tagged \(tagged) \(tagged == 1 ? "image" : "images")")
            } else {
                showLinkNotice("Every image already carries those labels")
            }
        }
    }

    private func saveSessionAsPreset(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let addresses = (openSession?.startURLs ?? []).map { $0.absoluteString }
        PresetStore.shared.add(name: name, settings: currentSessionSettings, addresses: addresses)
        showLinkNotice("Preset “\(name)” saved")
    }

    private func addPhotosFromLibrary(_ items: [PhotosPickerItem]) {
        guard let database, !isWorking, !items.isEmpty else { return }
        isWorking = true
        showLinkNotice("Adding photos…")
        Task { @MainActor in
            let rules = AutoTagRuleStore.enabledRulesSnapshot()
            let carryOver = await TagCarryOver.load()
            var added = 0
            var skipped = 0
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty,
                      let info = ImageDecoding.inspect(data: data) else {
                    skipped += 1
                    continue
                }
                let thumb = ImageDecoding.thumbnailData(from: data, maxPixel: 360) ?? (data.count < 300_000 ? data : Data())
                let hash = ImageDecoding.contentHash(of: data)
                let url = "photos-library:\(UUID().uuidString)"
                let outcome = await database.insertImage(
                    url: url,
                    sourcePage: "Photos library",
                    mime: imageMimeType(for: data),
                    byteSize: data.count,
                    width: info.width,
                    height: info.height,
                    hash: hash,
                    skipDuplicates: true,
                    data: data,
                    thumb: thumb
                )
                if case .inserted(let imageID) = outcome {
                    added += 1
                    var tags = Set<String>()
                    if !carryOver.isEmpty {
                        tags.formUnion(carryOver.tags(url: url, hash: hash))
                    }
                    if !rules.isEmpty {
                        tags.formUnion(AutoTagMatcher.tags(
                            for: url,
                            width: info.width,
                            formatLabel: imageFormatLabel(for: data),
                            rules: rules
                        ))
                    }
                    if !tags.isEmpty {
                        await database.setTags(ids: [imageID], tags: Array(tags))
                    }
                } else {
                    skipped += 1
                }
            }
            isWorking = false
            await reloadRecords()
            if added > 0 {
                let photoText = added == 1 ? "photo" : "photos"
                if skipped > 0 {
                    showLinkNotice("Added \(added) \(photoText) · \(skipped) skipped")
                } else {
                    showLinkNotice("Added \(added) \(photoText)")
                }
            } else {
                showLinkNotice("Nothing was added — those photos are already in this session")
            }
        }
    }

    private func imageMimeType(for data: Data) -> String {
        switch ImageDecoding.format(of: data) {
        case .jpeg: return "image/jpeg"
        case .png: return "image/png"
        case .gif: return "image/gif"
        case .webp: return "image/webp"
        case .other: return "image"
        }
    }

    private func imageFormatLabel(for data: Data) -> String {
        switch ImageDecoding.format(of: data) {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .gif: return "GIF"
        case .webp: return "WebP"
        case .other: return "Other"
        }
    }

    private func applyAutoTagRules() {
        guard let database, !isWorking, !records.isEmpty else { return }
        let rules = AutoTagRuleStore.shared.enabledRules
        guard !rules.isEmpty else {
            showLinkNotice("No tag rules are switched on")
            return
        }
        let targets = records
        let formats = formatsByImage
        let existingTags = tagsByImage
        isWorking = true
        Task { @MainActor in
            var tagged = 0
            for record in targets {
                let ruleTags = AutoTagMatcher.tags(for: record, formatLabel: formats[record.id], rules: rules)
                guard !ruleTags.isEmpty else { continue }
                let current = existingTags[record.id] ?? []
                let additions = ruleTags.filter { !current.contains($0) }
                guard !additions.isEmpty else { continue }
                await database.setTags(ids: [record.id], tags: current + additions)
                tagged += 1
            }
            isWorking = false
            await reloadTags()
            if tagged > 0 {
                showLinkNotice("Tagged \(tagged) \(tagged == 1 ? "image" : "images") with rules")
            } else {
                showLinkNotice("Matching images already carry their rule tags")
            }
        }
    }

    private func applyTagsToSelection() {
        guard let database, !selection.isEmpty, !isWorking else { return }
        let ids = Array(selection)
        let tags = CrawlSettings.terms(from: selectionTagText)
        isWorking = true
        notice = nil
        Task { @MainActor in
            await database.setTags(ids: ids, tags: tags)
            await reloadTags()
            isWorking = false
            if tags.isEmpty {
                notice = "Removed tags from \(ids.count) \(ids.count == 1 ? "image" : "images")"
            } else {
                notice = "Tagged \(ids.count) \(ids.count == 1 ? "image" : "images")"
            }
        }
    }

    private var canContinue: Bool {
        guard let openSession else { return false }
        return openSession.startURLs.contains { url in
            let scheme = url.scheme?.lowercased()
            return scheme == "http" || scheme == "https"
        }
    }

    private func continueCrawl() {
        guard liveRun == nil, !isPreparingRun, firstPageRequest == nil else { return }
        guard let openSession else { return }
        let urls = openSession.startURLs.filter { url in
            let scheme = url.scheme?.lowercased()
            return scheme == "http" || scheme == "https"
        }
        guard !urls.isEmpty else { return }
        let settings = sessionSettingsOverride ?? openSession.settings ?? settingsStore.settings
        let name = currentName.isEmpty ? openSession.name : currentName
        let run = CrawlRun(startURLs: urls, sessionName: name, sessionID: openSession.id, settings: settings, database: openSession.database)
        startRun(run, urls: urls, settings: settings)
    }

    private func startRun(_ run: CrawlRun, urls: [URL], settings: CrawlSettings) {
        if let request = FirstPageRequest.make(urls: urls, settings: settings) {
            isPreparingRun = true
            pendingRun = run
            firstPageRequest = request
            return
        }
        run.start()
        liveRun = LiveRunSheet(run: run)
    }

    private func startPendingRun() {
        guard let run = pendingRun else { return }
        pendingRun = nil
        run.start()
        Task { @MainActor in
            // Let the first-page sheet finish dismissing before presenting the run sheet.
            try? await Task.sleep(nanoseconds: 350_000_000)
            isPreparingRun = false
            guard liveRun == nil else { return }
            liveRun = LiveRunSheet(run: run)
        }
    }

    private func retryFailedPages() {
        guard let openSession else { return }
        let failed = pages.filter { $0.status == 0 || $0.status >= 400 }
        guard !failed.isEmpty else { return }
        var urls: [URL] = []
        var depths: [String: Int] = [:]
        for page in failed {
            guard let url = URL(string: page.url) else { continue }
            let scheme = url.scheme?.lowercased()
            guard scheme == "http" || scheme == "https" else { continue }
            urls.append(url)
            depths[url.absoluteString] = page.depth
        }
        guard !urls.isEmpty else { return }
        let settings = currentSessionSettings
        let name = currentName.isEmpty ? openSession.name : currentName
        let run = CrawlRun(startURLs: urls, startDepths: depths, sessionName: name, sessionID: openSession.id, settings: settings, database: openSession.database)
        startRun(run, urls: urls, settings: settings)
    }

    private func crawlFrom(_ page: PageRecord) {
        guard let openSession, let url = URL(string: page.url) else { return }
        let scheme = url.scheme?.lowercased()
        guard scheme == "http" || scheme == "https" else { return }
        let settings = currentSessionSettings
        let name = currentName.isEmpty ? openSession.name : currentName
        let run = CrawlRun(startURLs: [url], startDepths: [url.absoluteString: page.depth], sessionName: name, sessionID: openSession.id, settings: settings, database: openSession.database)
        startRun(run, urls: [url], settings: settings)
    }

    private var lockedView: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("This session is locked")
                .font(.headline)
            Text(lockStatusMessage ?? "Use Face ID or your passcode to see its images and pages.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                authenticate()
            } label: {
                Label("Unlock", systemImage: "faceid")
                    .frame(minWidth: 140, minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isAuthenticating)
        }
    }

    private func authenticate() {
        guard !isAuthenticating else { return }
        let context = LAContext()
        var error: NSError?
        let policy = LAPolicy.deviceOwnerAuthentication
        guard context.canEvaluatePolicy(policy, error: &error) else {
            isUnlocked = false
            lockStatusMessage = "Face ID or the passcode isn't available on this device."
            return
        }
        isAuthenticating = true
        Task { @MainActor in
            do {
                let success = try await evaluatePolicy(context: context, reason: "Unlock this session")
                if success {
                    isUnlocked = true
                    lockStatusMessage = nil
                } else {
                    isUnlocked = false
                    lockStatusMessage = "Authentication failed. Tap Unlock to try again."
                }
            } catch {
                isUnlocked = false
                lockStatusMessage = "Authentication was cancelled or unavailable. Tap Unlock to try again."
            }
            isAuthenticating = false
        }
    }

    private func evaluatePolicy(context: LAContext, reason: String) async throws -> Bool {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: success)
                }
            }
        }
    }

    private func toggleLock() {
        let newValue = !isLocked
        Task { @MainActor in
            await SessionStore.setLocked(id: summary.id, locked: newValue)
            isLocked = newValue
            if newValue {
                // The session stays visible until it is opened again.
                isUnlocked = true
            } else {
                isUnlocked = true
                lockStatusMessage = nil
            }
        }
    }

    private func saveNote() {
        guard let database else { return }
        let trimmed = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor in
            await database.setMeta("note", trimmed)
            sessionNote = trimmed
        }
    }

    private func renameSession() {
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, let database else { return }
        Task { @MainActor in
            await database.setMeta("name", newName)
            currentName = newName
        }
    }

    private var orderedSelectionIDs: [Int64] {
        records.filter { selection.contains($0.id) }.map { $0.id }
    }

    private func endOrStartSelecting() {
        isSelecting.toggle()
        if !isSelecting {
            selection.removeAll()
            notice = nil
        }
    }

    private func toggleSelection(_ id: Int64) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
        notice = nil
    }

    private func open(_ page: PageRecord) {
        guard let url = URL(string: page.url) else { return }
        if page.imageCount > 0 {
            selectedPage = page
        } else {
            browserTarget = BrowserTarget(url: url)
        }
    }

    // MARK: - Export

    private func saveSelected() {
        guard let database, !selection.isEmpty, !isWorking else { return }
        let ids = orderedSelectionIDs
        isWorking = true
        notice = nil
        Task { @MainActor in
            let status = await requestAddPermission()
            guard status == .authorized || status == .limited else {
                isWorking = false
                notice = "Photos access is off. Allow it in Settings to save images."
                return
            }
            var payloads: [Data] = []
            for id in ids {
                if let data = await database.imageData(id: id) {
                    payloads.append(data)
                }
            }
            guard !payloads.isEmpty else {
                isWorking = false
                notice = "Could not load the selected images."
                return
            }
            do {
                try await performPhotoLibraryChanges {
                    for data in payloads {
                        let request = PHAssetCreationRequest.forAsset()
                        request.addResource(with: .photo, data: data, options: nil)
                    }
                }
                notice = "Saved \(payloads.count) \(payloads.count == 1 ? "image" : "images") to Photos"
            } catch {
                notice = "Could not save: \(error.localizedDescription)"
            }
            isWorking = false
        }
    }

    private func shareSelected() {
        guard let database, !selection.isEmpty, !isWorking else { return }
        let ids = orderedSelectionIDs
        isWorking = true
        notice = nil
        Task { @MainActor in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var urls: [URL] = []
            for (index, id) in ids.enumerated() {
                if let data = await database.imageData(id: id) {
                    let fileURL = folder.appendingPathComponent("image-\(index + 1).\(SessionDetailView.fileExtension(for: data))")
                    if (try? data.write(to: fileURL)) != nil {
                        urls.append(fileURL)
                    }
                }
            }
            isWorking = false
            if urls.isEmpty {
                notice = "Could not prepare the selected images to share."
            } else {
                sharePayload = SharePayload(urls: urls)
            }
        }
    }

    private func removeTagFromSelection(_ tag: String) {
        guard let database, !selection.isEmpty, !isWorking else { return }
        let ids = Array(selection)
        isWorking = true
        notice = nil
        Task { @MainActor in
            let removed = await database.removeTag(tag, from: ids)
            await reloadTags()
            isWorking = false
            pendingTagRemoval = nil
            notice = "Removed “\(tag)” from \(removed) \(removed == 1 ? "image" : "images")"
        }
    }

    private var taggedImageCount: Int {
        tagsByImage.values.filter { !$0.isEmpty }.count
    }

    private func clearAllSessionTags() {
        guard let database, !isWorking else { return }
        isWorking = true
        notice = nil
        Task { @MainActor in
            let allTags = await database.allImageTags()
            let ids = allTags.filter { !$0.value.isEmpty }.map { $0.key }
            var cleared = 0
            if !ids.isEmpty {
                await database.setTags(ids: ids, tags: [])
                cleared = ids.count
            }
            await reloadTags()
            isWorking = false
            notice = cleared > 0
                ? "Cleared tags from \(cleared) \(cleared == 1 ? "image" : "images")"
                : "No images carried tags"
        }
    }

    private func clearTagsFromSelection() {
        guard let database, !selection.isEmpty, !isWorking else { return }
        let ids = Array(selection)
        isWorking = true
        notice = nil
        Task { @MainActor in
            await database.setTags(ids: ids, tags: [])
            await reloadTags()
            isWorking = false
            notice = "Cleared tags from \(ids.count) \(ids.count == 1 ? "image" : "images")"
        }
    }

    private func deleteSelected() {
        guard let database, !selection.isEmpty, !isWorking else { return }
        let ids = Array(selection)
        isWorking = true
        notice = nil
        Task { @MainActor in
            let removed = await database.deleteImages(ids: ids)
            records = await database.records()
            pages = await database.pages()
            selection.removeAll()
            if records.isEmpty {
                isSelecting = false
            }
            isWorking = false
            notice = removed > 0 ? "Deleted \(removed) \(removed == 1 ? "image" : "images")" : "Nothing was deleted."
        }
    }

    private func requestDeletePage(_ page: PageRecord) {
        if page.imageCount == 0 {
            pendingPageDeletion = page
            confirmingPageDelete = true
        } else {
            deletePage(page)
        }
    }

    private func deletePage(_ page: PageRecord) {
        guard let database else { return }
        Task { @MainActor in
            await database.deletePage(url: page.url)
            pages = await database.pages()
            records = await database.records()
        }
    }

    private func clearFailedPages() {
        guard let database else { return }
        Task { @MainActor in
            _ = await database.deleteFailedPages()
            pages = await database.pages()
            if let host = pageHostFilter, !pageHostCounts.contains(where: { $0.host == host }) {
                pageHostFilter = nil
            }
        }
    }

    private func exportPagesCSV() {
        let list = displayedPages
        guard !list.isEmpty else { return }
        var rows: [[String]] = [["URL", "Depth", "HTTP status", "Images", "Title"]]
        for page in list {
            rows.append([
                page.url,
                "\(page.depth)",
                "\(page.status)",
                "\(page.imageCount)",
                page.title ?? ""
            ])
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("session-pages.csv")
        archiveError = nil
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            archiveError = "Could not write the CSV."
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func copyPagesSummary() {
        let list = displayedPages
        guard !list.isEmpty else { return }
        let lines = list.map { page -> String in
            let label = page.hasTitle ? page.displayTitle : page.url
            let status = page.status == 0 ? "no response" : "HTTP \(page.status)"
            let images = "\(page.imageCount) \(page.imageCount == 1 ? "image" : "images")"
            return "\(label) · depth \(page.depth) · \(status) · \(images)"
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        showLinkNotice("Copied \(list.count) \(list.count == 1 ? "page" : "pages")")
    }

    private func sharePagesList() {
        let list = displayedPages
        guard !list.isEmpty else { return }
        var lines: [String] = []
        for page in list {
            var parts: [String] = []
            if page.hasTitle {
                parts.append(page.displayTitle)
            }
            let status = page.status == 0 ? "no response" : "HTTP \(page.status)"
            let images = "\(page.imageCount) \(page.imageCount == 1 ? "image" : "images")"
            parts.append("depth \(page.depth)")
            parts.append(status)
            parts.append(images)
            lines.append("# " + parts.joined(separator: " · "))
            lines.append(page.url)
            lines.append("")
        }
        let text = lines.joined(separator: "\n")
        let cleanedName = (currentName.isEmpty ? summary.name : currentName)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let fileName = cleanedName.isEmpty ? "crawl-pages.txt" : "crawl-pages-\(cleanedName).txt"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private var packingOverlay: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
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

    private func exportArchive() {
        guard let database, !isExportingArchive else { return }
        let name = currentName.isEmpty ? summary.name : currentName
        isExportingArchive = true
        archiveError = nil
        Task { @MainActor in
            do {
                let archiveURL = try await SessionArchiveExporter.export(sessionName: name, database: database)
                isExportingArchive = false
                sharePayload = SharePayload(urls: [archiveURL])
            } catch {
                isExportingArchive = false
                archiveError = error.localizedDescription
            }
        }
    }

    private func exportAddresses() {
        let listed = displayedRecords
        guard let database, !listed.isEmpty else { return }
        let name = currentName.isEmpty ? summary.name : currentName
        let allRecords = listed
        archiveError = nil
        Task { @MainActor in
            let tags = await database.allImageTags()
            do {
                let url = try ImageLinkExporter.export(sessionName: name, records: allRecords, tagsByImage: tags)
                sharePayload = SharePayload(urls: [url])
            } catch {
                archiveError = error.localizedDescription
            }
        }
    }

    private func exportContactSheet(layout: ContactSheetLayout) {
        let listed = displayedRecords
        guard !listed.isEmpty, !isExportingContactSheet else { return }
        let name = currentName.isEmpty ? summary.name : currentName
        let section = ContactSheetSection(
            sessionID: summary.id,
            sessionName: name,
            sessionDate: summary.createdAt,
            records: listed
        )
        isExportingContactSheet = true
        contactSheetError = nil
        Task { @MainActor in
            do {
                let pdfURL = try await ContactSheetExporter.export(sections: [section], documentTitle: name, filePrefix: "contact-sheet", layout: layout)
                isExportingContactSheet = false
                sharePayload = SharePayload(urls: [pdfURL])
            } catch {
                isExportingContactSheet = false
                contactSheetError = error.localizedDescription
            }
        }
    }

    private func startSlideshow() {
        let listed = displayedRecords
        guard !listed.isEmpty else { return }
        let items = listed.map { record in
            SlideshowItem(sessionID: summary.id, imageID: record.id)
        }
        let name = currentName.isEmpty ? summary.name : currentName
        slideshowRequest = SlideshowRequest(title: name, items: items)
    }

    private func exportSelectedContactSheet(layout: ContactSheetLayout) {
        guard !selection.isEmpty, !isExportingContactSheet else { return }
        let chosen = records.filter { selection.contains($0.id) }
        guard !chosen.isEmpty else { return }
        let name = currentName.isEmpty ? summary.name : currentName
        let section = ContactSheetSection(
            sessionID: summary.id,
            sessionName: name,
            sessionDate: summary.createdAt,
            records: chosen
        )
        isExportingContactSheet = true
        contactSheetError = nil
        Task { @MainActor in
            do {
                let pdfURL = try await ContactSheetExporter.export(sections: [section], documentTitle: name, filePrefix: "contact-sheet", layout: layout)
                isExportingContactSheet = false
                sharePayload = SharePayload(urls: [pdfURL])
            } catch {
                isExportingContactSheet = false
                contactSheetError = error.localizedDescription
            }
        }
    }

    private func exportSelectedArchive() {
        guard let database, !selection.isEmpty, !isExportingArchive else { return }
        let ids = orderedSelectionIDs
        let name = currentName.isEmpty ? summary.name : currentName
        isExportingArchive = true
        archiveError = nil
        Task { @MainActor in
            do {
                let archiveURL = try await SessionArchiveExporter.export(sessionName: name, database: database, imageIDs: ids, archivePrefix: "selection")
                isExportingArchive = false
                sharePayload = SharePayload(urls: [archiveURL])
            } catch {
                isExportingArchive = false
                archiveError = error.localizedDescription
            }
        }
    }

    private func requestAddPermission() async -> PHAuthorizationStatus {
        await withCheckedContinuation { (continuation: CheckedContinuation<PHAuthorizationStatus, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                continuation.resume(returning: status)
            }
        }
    }

    private var sessionAlbumName: String {
        let name = currentName.isEmpty ? summary.name : currentName
        return name.isEmpty ? "Image Crawler" : "Image Crawler \(name)"
    }

    private func saveSessionToAlbum() {
        guard let database, !isSavingAlbum else { return }
        let albumTitle = sessionAlbumName
        isSavingAlbum = true
        Task { @MainActor in
            let status = await requestAlbumPhotoAccess()
            guard status == .authorized || status == .limited else {
                isSavingAlbum = false
                albumMessage = "Photos access is off. Allow it in Settings to save this session to an album."
                showingAlbumAlert = true
                return
            }

            let allRecords = await database.records()
            var payloads: [Data] = []
            for record in allRecords {
                if let data = await database.imageData(id: record.id) {
                    payloads.append(data)
                }
            }
            guard !payloads.isEmpty else {
                isSavingAlbum = false
                albumMessage = "Could not load the session's images."
                showingAlbumAlert = true
                return
            }

            do {
                let saved = try await saveToAlbum(payloads: payloads, albumTitle: albumTitle)
                albumMessage = "Saved \(saved) \(saved == 1 ? "image" : "images") to the album \(albumTitle)."
            } catch {
                albumMessage = "Could not save to the album: \(error.localizedDescription)"
            }
            isSavingAlbum = false
            showingAlbumAlert = true
        }
    }

    private func requestAlbumPhotoAccess() async -> PHAuthorizationStatus {
        await withCheckedContinuation { (continuation: CheckedContinuation<PHAuthorizationStatus, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func saveToAlbum(payloads: [Data], albumTitle: String) async throws -> Int {
        let albumID = try await albumIdentifier(albumTitle: albumTitle)
        guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject else {
            return 0
        }
        var added = 0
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
                    let failure = error ?? NSError(domain: "ImageCrawler", code: 1, userInfo: [NSLocalizedDescriptionKey: "The photo library refused the images for \(albumTitle)."])
                    continuation.resume(throwing: failure)
                }
            })
        }
        return added
    }

    private func albumIdentifier(albumTitle: String) async throws -> String {
        if let existing = findAlbum(title: albumTitle)?.localIdentifier {
            return existing
        }
        var createdID: String?
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumTitle)
                createdID = request.placeholderForCreatedAssetCollection.localIdentifier
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    let failure = error ?? NSError(domain: "ImageCrawler", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not create the album \(albumTitle)."])
                    continuation.resume(throwing: failure)
                }
            })
        }
        guard let createdID else {
            throw NSError(domain: "ImageCrawler", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not create the album."])
        }
        return createdID
    }

    private func findAlbum(title: String) -> PHAssetCollection? {
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var found: PHAssetCollection?
        collections.enumerateObjects { collection, _, stop in
            if collection.localizedTitle == title {
                found = collection
                stop.pointee = true
            }
        }
        return found
    }

    private func performPhotoLibraryChanges(_ block: @escaping () -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges(block) { success, error in
                if success {
                    continuation.resume()
                } else {
                    let failure = error ?? NSError(domain: "ImageCrawler", code: 1, userInfo: [NSLocalizedDescriptionKey: "The photo library refused the images."])
                    continuation.resume(throwing: failure)
                }
            }
        }
    }

    private static func fileExtension(for data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if data.starts(with: Array("GIF8".utf8)) { return "gif" }
        if data.starts(with: [0x52, 0x49, 0x46, 0x46]) { return "webp" }
        return "jpg"
    }

    private func openInitialOverviewIfNeeded() {
        guard initialOverview, !didOpenInitialOverview, database != nil, (!isLocked || isUnlocked) else { return }
        didOpenInitialOverview = true
        showingOverview = true
    }

    private func load() async {
        AppLog.log("Opening session “\(summary.name)”")
        do {
            let session = try await SessionStore.openExisting(id: summary.id)
            AppLog.log("Session database opened for “\(summary.name)”")
            openSession = session
            database = session.database
            currentName = session.name
            records = await session.database.records()
            AppLog.log("Session images read: \(records.count)")
            pages = await session.database.pages()
            AppLog.log("Session pages read: \(pages.count)")
            formatsByImage = await session.database.imageFormats()
            tagsByImage = await session.database.allImageTags()
            availableTags = await session.database.allTags()
            AppLog.log("Session tags read: \(availableTags.count)")
            sessionNote = (await session.database.meta("note")) ?? ""
            isLocked = session.locked
            AppLog.log("Session loaded: \(records.count) images, \(pages.count) pages, locked \(isLocked)")
        } catch {
            loadError = error.localizedDescription
            AppLog.log("Session failed to open: \(error.localizedDescription)")
        }
        isLoading = false
        if isLocked {
            isUnlocked = false
            authenticate()
        } else {
            isUnlocked = true
        }
    }
}

struct SharePayload: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct PageRow: View {
    let page: PageRecord

    @Environment(\.appAccentColor) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if page.hasTitle, let title = page.title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(page.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
            } else {
                Text(page.url)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
            }
            HStack(spacing: 6) {
                badge(icon: "arrow.down.right", text: "Depth \(page.depth)", color: Color.secondary)
                badge(icon: "number", text: page.status == 0 ? "No response" : "HTTP \(page.status)", color: statusColor)
                badge(icon: "photo", text: "\(page.imageCount)", color: page.imageCount > 0 ? accent : Color.secondary)
                Spacer(minLength: 0)
                Image(systemName: page.imageCount > 0 ? "chevron.right" : "globe")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var statusColor: Color {
        switch page.status {
        case 200..<300: return Color.green
        case 300..<400: return Color.orange
        case 400..<600: return Color.red
        default: return Color.secondary
        }
    }

    private func badge(icon: String, text: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}
