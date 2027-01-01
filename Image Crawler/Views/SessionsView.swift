//
//  SessionsView.swift
//  Image Crawler
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SessionsView: View {
    enum SessionSort: String, CaseIterable, Identifiable {
        case newest = "Newest first"
        case oldest = "Oldest first"
        case name = "Name A–Z"
        case mostImages = "Most images"
        case mostStarred = "Most starred"
        case mostDeleted = "Most deleted"
        case mostDeletedStorage = "Most deleted storage"
        case mostPages = "Most pages"
        case largestStorage = "Largest storage"
        case shortestCrawl = "Shortest crawl"

        var id: String { rawValue }
    }

    private struct StartHostCount: Identifiable {
        let host: String
        let count: Int

        var id: String { host }
    }

    private struct TagSessionCount: Identifiable {
        let tag: String
        let count: Int

        var id: String { tag }
    }

    private enum CrawlLength: String, CaseIterable, Identifiable {
        case any = "Any length"
        case underMinute = "Under 1 minute"
        case underFiveMinutes = "Under 5 minutes"
        case overFiveMinutes = "Over 5 minutes"

        var id: String { rawValue }
    }

    private enum ImageCountFilter: String, CaseIterable, Identifiable {
        case any = "Any count"
        case tenPlus = "10 or more"
        case hundredPlus = "100 or more"
        case fiveHundredPlus = "500 or more"

        var id: String { rawValue }

        var threshold: Int {
            switch self {
            case .any: return 0
            case .tenPlus: return 10
            case .hundredPlus: return 100
            case .fiveHundredPlus: return 500
            }
        }
    }

    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.appAccentColor) private var accent

    var initialDay: Date? = nil
    var initialMonth: Date? = nil
    var initialYear: Int? = nil

    @State private var sessions: [SessionSummary] = []
    @State private var sort: SessionSort = .newest
    @State private var isLoading = true
    @State private var showingNewCrawl = false
    @State private var isEditingList = false
    @State private var selection = Set<String>()
    @State private var confirmingBulkDelete = false
    @State private var activeRun: CrawlRun?
    @State private var isPresentingRun = false
    @State private var searchText = ""
    @State private var notedOnly = false
    @State private var starredOnly = false
    @State private var deletedOnly = false
    @State private var pagesOnly = false
    @State private var selectedStartHost: String?
    @State private var selectedTag: String?
    @State private var tagSessionCounts: [TagSessionCount] = []
    @State private var sessionIDsByTag: [String: Set<String>] = [:]
    @State private var crawlLength: CrawlLength = .any
    @State private var imageCountFilter: ImageCountFilter = .any
    @State private var dayFilter: Date?
    @State private var didApplyInitialDay = false
    @State private var monthFilter: Date?
    @State private var didApplyInitialMonth = false
    @State private var yearFilter: Int?
    @State private var didApplyInitialYear = false
    @State private var compareBase: SessionSummary?
    @State private var imageCompareBase: SessionSummary?
    @State private var pendingImageComparison: ImageComparisonRequest?
    @State private var imageComparison: ImageComparisonRequest?
    @State private var pagesSession: SessionSummary?
    @State private var overviewSession: SessionSummary?
    @State private var duplicatesSession: SessionSummary?
    @State private var pendingComparison: SessionComparison?
    @State private var comparison: SessionComparison?
    @State private var isExportingArchive = false
    @State private var isMerging = false
    @State private var isDuplicating = false
    @State private var confirmingBulkMerge = false
    @State private var mergeError: String?
    @State private var showingArchiveImporter = false
    @State private var importRequest: ArchiveImportRequest?
    @State private var importPickError: String?
    @State private var recrawlRequest: RecrawlRequest?
    @State private var showingRecentlyViewed = false
    @State private var showingHistory = false
    @State private var sharePayload: SharePayload?
    @State private var archiveError: String?
    @State private var copiedNotice: String?
    @State private var firstPageRequest: FirstPageRequest?
    @State private var pendingRun: CrawlRun?
    @State private var restoreTarget: SessionSummary?
    @State private var isRestoringDeleted = false
    @State private var clearTarget: SessionSummary?
    @State private var isClearingDeleted = false
    @State private var showingRename = false
    @State private var renameTarget: SessionSummary?
    @State private var renameText = ""
    @State private var showingPrefix = false
    @State private var prefixText = ""
    @State private var isPrefixing = false
    @State private var showingRemovePrefix = false
    @State private var removePrefixText = ""
    @State private var isRemovingPrefix = false
    @State private var showingSuffix = false
    @State private var suffixText = ""
    @State private var isSuffixing = false
    @State private var showingRemoveSuffix = false
    @State private var removeSuffixText = ""
    @State private var isRemovingSuffix = false

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func startHost(of session: SessionSummary) -> String? {
        guard let host = URL(string: session.startURL)?.host?.lowercased(), !host.isEmpty else { return nil }
        return host
    }

    private func canRecrawl(_ session: SessionSummary) -> Bool {
        guard let url = URL(string: session.startURL) else { return false }
        let scheme = url.scheme?.lowercased()
        return scheme == "http" || scheme == "https"
    }

    private var startHostCounts: [StartHostCount] {
        var counts: [String: Int] = [:]
        for session in sessions {
            guard let host = startHost(of: session) else { continue }
            counts[host, default: 0] += 1
        }
        return counts
            .map { StartHostCount(host: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.host < $1.host }
    }

    private var filteredSessions: [SessionSummary] {
        var candidates = sortedSessions
        if notedOnly {
            candidates = candidates.filter { $0.hasNote }
        }
        if starredOnly {
            candidates = candidates.filter { $0.favouriteCount > 0 }
        }
        if deletedOnly {
            candidates = candidates.filter { $0.deletedCount > 0 }
        }
        if pagesOnly {
            candidates = candidates.filter { $0.pageCount > 0 }
        }
        if let selectedTag {
            let ids = sessionIDsByTag[selectedTag] ?? []
            candidates = candidates.filter { ids.contains($0.id) }
        }
        if let selectedStartHost {
            candidates = candidates.filter { startHost(of: $0) == selectedStartHost }
        }
        switch crawlLength {
        case .any:
            break
        case .underMinute:
            candidates = candidates.filter { ($0.durationSeconds ?? .infinity) < 60 }
        case .underFiveMinutes:
            candidates = candidates.filter { ($0.durationSeconds ?? .infinity) < 300 }
        case .overFiveMinutes:
            candidates = candidates.filter { ($0.durationSeconds ?? .infinity) > 300 }
        }
        if imageCountFilter != .any {
            candidates = candidates.filter { $0.imageCount >= imageCountFilter.threshold }
        }
        if let dayFilter {
            candidates = candidates.filter { Calendar.current.isDate($0.createdAt, inSameDayAs: dayFilter) }
        }
        if let monthFilter {
            candidates = candidates.filter { Calendar.current.isDate($0.createdAt, equalTo: monthFilter, toGranularity: .month) }
        }
        if let yearFilter {
            candidates = candidates.filter { Calendar.current.component(.year, from: $0.createdAt) == yearFilter }
        }
        guard !query.isEmpty else { return candidates }
        return candidates.filter {
            $0.name.lowercased().contains(query)
                || $0.noteText.lowercased().contains(query)
                || $0.startURL.lowercased().contains(query)
                || $0.host.lowercased().contains(query)
        }
    }

    private var hasActiveFilters: Bool {
        !query.isEmpty || notedOnly || starredOnly || deletedOnly || pagesOnly || selectedStartHost != nil || selectedTag != nil || crawlLength != .any || imageCountFilter != .any || dayFilter != nil || monthFilter != nil || yearFilter != nil
    }

    private func clearFilters() {
        searchText = ""
        notedOnly = false
        starredOnly = false
        deletedOnly = false
        pagesOnly = false
        selectedStartHost = nil
        selectedTag = nil
        crawlLength = .any
        imageCountFilter = .any
        dayFilter = nil
        monthFilter = nil
        yearFilter = nil
    }

    private var noMatchIcon: String {
        if !query.isEmpty { return "magnifyingglass" }
        if pagesOnly && !notedOnly && !starredOnly && !deletedOnly { return "doc.text" }
        if deletedOnly && !notedOnly && !starredOnly && !pagesOnly { return "trash" }
        if starredOnly && !notedOnly && !deletedOnly && !pagesOnly { return "star" }
        if selectedStartHost != nil && !notedOnly && !starredOnly && !deletedOnly && !pagesOnly { return "globe" }
        if selectedTag != nil && !notedOnly && !starredOnly && !deletedOnly && !pagesOnly { return "tag" }
        if crawlLength != .any && !notedOnly && !starredOnly && !deletedOnly && !pagesOnly { return "stopwatch" }
        if imageCountFilter != .any && !notedOnly && !starredOnly && !deletedOnly && !pagesOnly { return "photo.stack" }
        if dayFilter != nil && !notedOnly && !starredOnly && !deletedOnly && !pagesOnly { return "calendar" }
        if monthFilter != nil && !notedOnly && !starredOnly && !deletedOnly && !pagesOnly { return "calendar" }
        if yearFilter != nil && !notedOnly && !starredOnly && !deletedOnly && !pagesOnly { return "calendar" }
        return "note.text"
    }

    private var pagesOnlyNoMatchText: String {
        if deletedOnly {
            var extras: [String] = []
            if notedOnly { extras.append("noted") }
            if starredOnly { extras.append("starred") }
            if extras.isEmpty { return "No session has both deleted images and pages." }
            return "No \(extras.joined(separator: " and ")) session has both deleted images and pages."
        }
        var extras: [String] = []
        if notedOnly { extras.append("noted") }
        if starredOnly { extras.append("starred") }
        if extras.isEmpty { return "No session has pages." }
        return "No \(extras.joined(separator: " and ")) session has pages."
    }

    private var deletedOnlyNoMatchText: String {
        var extras: [String] = []
        if notedOnly { extras.append("noted") }
        if starredOnly { extras.append("starred") }
        if extras.isEmpty { return "No session has deleted images." }
        return "No \(extras.joined(separator: " and ")) session has deleted images."
    }

    private var crawlLengthNoMatchText: String {
        switch crawlLength {
        case .any:
            return "No session matches."
        case .underMinute:
            return "No session was crawled in under a minute."
        case .underFiveMinutes:
            return "No session was crawled in under five minutes."
        case .overFiveMinutes:
            return "No session took longer than five minutes."
        }
    }

    private var imageCountNoMatchText: String {
        switch imageCountFilter {
        case .any:
            return "No session matches."
        case .tenPlus:
            return "No session has 10 or more images."
        case .hundredPlus:
            return "No session has 100 or more images."
        case .fiveHundredPlus:
            return "No session has 500 or more images."
        }
    }

    private var dayNoMatchText: String {
        guard let dayFilter else { return "No session matches." }
        let date = dayFilter.formatted(date: .abbreviated, time: .omitted)
        return "No session was started on \(date)."
    }

    private var monthNoMatchText: String {
        guard let monthFilter else { return "No session matches." }
        let name = monthFilter.formatted(.dateTime.month(.wide).year())
        return "No session was started in \(name)."
    }

    private var yearNoMatchText: String {
        guard let yearFilter else { return "No session matches." }
        return "No session was started in \(String(yearFilter))."
    }

    private var allSelected: Bool {
        !sessions.isEmpty && selection.count == sessions.count
    }

    private var sortedSessions: [SessionSummary] {
        let ordered: [SessionSummary]
        switch sort {
        case .newest:
            ordered = sessions.sorted { $0.createdAt > $1.createdAt }
        case .oldest:
            ordered = sessions.sorted { $0.createdAt < $1.createdAt }
        case .name:
            ordered = sessions.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .mostImages:
            ordered = sessions.sorted { $0.imageCount != $1.imageCount ? $0.imageCount > $1.imageCount : $0.createdAt > $1.createdAt }
        case .mostStarred:
            ordered = sessions.sorted { lhs, rhs in
                if lhs.favouriteCount != rhs.favouriteCount { return lhs.favouriteCount > rhs.favouriteCount }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.createdAt > rhs.createdAt
            }
        case .mostDeleted:
            ordered = sessions.sorted { lhs, rhs in
                if lhs.deletedCount != rhs.deletedCount { return lhs.deletedCount > rhs.deletedCount }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.createdAt > rhs.createdAt
            }
        case .mostDeletedStorage:
            ordered = sessions.sorted { lhs, rhs in
                if lhs.deletedBytes != rhs.deletedBytes { return lhs.deletedBytes > rhs.deletedBytes }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.createdAt > rhs.createdAt
            }
        case .largestStorage:
            ordered = sessions.sorted { $0.storageBytes != $1.storageBytes ? $0.storageBytes > $1.storageBytes : $0.createdAt > $1.createdAt }
        case .mostPages:
            ordered = sessions.sorted { lhs, rhs in
                if lhs.pageCount != rhs.pageCount { return lhs.pageCount > rhs.pageCount }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.createdAt > rhs.createdAt
            }
        case .shortestCrawl:
            ordered = sessions.sorted { lhs, rhs in
                switch (lhs.durationSeconds, rhs.durationSeconds) {
                case let (lhsSeconds?, rhsSeconds?):
                    if lhsSeconds != rhsSeconds { return lhsSeconds < rhsSeconds }
                case (nil, _?):
                    return false
                case (_?, nil):
                    return true
                default:
                    break
                }
                if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                return lhs.createdAt > rhs.createdAt
            }
        }
        return ordered.filter { $0.pinned } + ordered.filter { !$0.pinned }
    }

    var body: some View {
        List {
            if !sessions.isEmpty && !startHostCounts.isEmpty {
                startHostFilterBar
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if !sessions.isEmpty && !tagSessionCounts.isEmpty {
                tagFilterBar
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if let selectedTag {
                activeTagChip(selectedTag)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if isLoading && sessions.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowBackground(Color.clear)
            } else if sessions.isEmpty {
                ContentUnavailableView {
                    Label("No crawls yet", systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text("Start a crawl with the plus button. Every session is stored in its own database, so you can come back to its images anytime.")
                } actions: {
                    Button("New Crawl") {
                        showingNewCrawl = true
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Import archive") {
                        showingArchiveImporter = true
                    }
                    .buttonStyle(.bordered)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else if filteredSessions.isEmpty {
                ContentUnavailableView {
                    Label("No matches", systemImage: noMatchIcon)
                } description: {
                    if !query.isEmpty {
                        if pagesOnly {
                            Text("No crawl with pages matches “\(query)”.")
                        } else if deletedOnly {
                            Text("No crawl with deleted images matches “\(query)”.")
                        } else if notedOnly && starredOnly {
                            Text("No noted crawl with a starred image matches “\(query)”.")
                        } else if notedOnly {
                            Text("No noted crawl name matches “\(query)”.")
                        } else if starredOnly {
                            Text("No starred crawl name matches “\(query)”.")
                        } else {
                            Text("No crawl name matches “\(query)”.")
                        }
                    } else if let selectedStartHost {
                        let extras = [notedOnly ? "noted" : nil, starredOnly ? "starred" : nil, deletedOnly ? "deleted" : nil, pagesOnly ? "paged" : nil].compactMap { $0 }
                        if extras.isEmpty {
                            Text("No session started from \(selectedStartHost).")
                        } else {
                            Text("No \(extras.joined(separator: " and ")) session started from \(selectedStartHost).")
                        }
                    } else if let selectedTag {
                        let extras = [notedOnly ? "noted" : nil, starredOnly ? "starred" : nil, deletedOnly ? "deleted" : nil, pagesOnly ? "paged" : nil].compactMap { $0 }
                        if extras.isEmpty {
                            Text("No session holds an image tagged “\(selectedTag)”.")
                        } else {
                            Text("No \(extras.joined(separator: " and ")) session holds an image tagged “\(selectedTag)”.")
                        }
                    } else if pagesOnly {
                        Text(pagesOnlyNoMatchText)
                    } else if deletedOnly {
                        Text(deletedOnlyNoMatchText)
                    } else if crawlLength != .any {
                        Text(crawlLengthNoMatchText)
                    } else if imageCountFilter != .any {
                        Text(imageCountNoMatchText)
                    } else if dayFilter != nil {
                        Text(dayNoMatchText)
                    } else if monthFilter != nil {
                        Text(monthNoMatchText)
                    } else if yearFilter != nil {
                        Text(yearNoMatchText)
                    } else if notedOnly && starredOnly {
                        Text("No session is both noted and starred.")
                    } else if starredOnly {
                        Text("No session has a starred image.")
                    } else {
                        Text("No session carries a note.")
                    }
                } actions: {
                    if !query.isEmpty {
                        Button("Clear search") {
                            searchText = ""
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if notedOnly || starredOnly || deletedOnly || pagesOnly || selectedStartHost != nil || selectedTag != nil || crawlLength != .any || imageCountFilter != .any || dayFilter != nil || monthFilter != nil || yearFilter != nil {
                        if query.isEmpty {
                            Button("Show all sessions") {
                                notedOnly = false
                                starredOnly = false
                                deletedOnly = false
                                pagesOnly = false
                                selectedStartHost = nil
                                selectedTag = nil
                                crawlLength = .any
                                imageCountFilter = .any
                                dayFilter = nil
                                monthFilter = nil
                                yearFilter = nil
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button("Show all sessions") {
                                notedOnly = false
                                starredOnly = false
                                deletedOnly = false
                                pagesOnly = false
                                selectedStartHost = nil
                                selectedTag = nil
                                crawlLength = .any
                                imageCountFilter = .any
                                dayFilter = nil
                                monthFilter = nil
                                yearFilter = nil
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                ForEach(filteredSessions) { session in
                    if isEditingList {
                        Button {
                            toggleSelection(session.id)
                        } label: {
                            HStack(spacing: 12) {
                                SessionRow(summary: session)
                                Spacer(minLength: 0)
                                Image(systemName: selection.contains(session.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(selection.contains(session.id) ? accent : Color.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        NavigationLink(value: session) {
                            SessionRow(summary: session)
                        }
                        .contextMenu {
                            Button {
                                Task { await continueSession(session) }
                            } label: {
                                Label("Continue", systemImage: "arrow.clockwise")
                            }
                            if canRecrawl(session) {
                                Button {
                                    recrawlRequest = RecrawlRequest(sessionID: session.id, sessionName: session.name)
                                } label: {
                                    Label("Re-crawl for new images", systemImage: "arrow.triangle.2.circlepath")
                                }
                            }
                            if session.pageCount > 0 {
                                Button {
                                    pagesSession = session
                                } label: {
                                    Label("Pages", systemImage: "doc.text")
                                }
                            }
                            Button {
                                overviewSession = session
                            } label: {
                                Label("Overview", systemImage: "chart.bar")
                            }
                            Button {
                                copyOverviewSummary(for: session)
                            } label: {
                                Label("Copy summary", systemImage: "doc.on.doc")
                            }
                            Button {
                                shareOverviewSummary(for: session)
                            } label: {
                                Label("Share summary", systemImage: "square.and.arrow.up")
                            }
                            Button {
                                copySessionLinks(for: session)
                            } label: {
                                Label("Copy links", systemImage: "link")
                            }
                            Button {
                                duplicatesSession = session
                            } label: {
                                Label("Duplicates", systemImage: "square.on.square")
                            }
                            if session.deletedCount > 0 {
                                Button {
                                    restoreTarget = session
                                } label: {
                                    Label("Restore deleted", systemImage: "arrow.uturn.backward")
                                }
                                Button(role: .destructive) {
                                    clearTarget = session
                                } label: {
                                    Label("Clear deleted", systemImage: "trash.slash")
                                }
                            }
                            Button {
                                renameTarget = session
                                renameText = session.name
                                showingRename = true
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button {
                                duplicateSession(session)
                            } label: {
                                Label("Duplicate", systemImage: "plus.square.on.square")
                            }
                            Button {
                                copyName(session.name)
                            } label: {
                                Label("Copy name", systemImage: "doc.on.doc")
                            }
                            Button {
                                Task { await togglePinned(session) }
                            } label: {
                                Label(session.pinned ? "Unpin" : "Pin", systemImage: session.pinned ? "pin.slash" : "pin")
                            }
                            Button {
                                Task { await toggleLocked(session) }
                            } label: {
                                Label(session.locked ? "Unlock session" : "Lock session", systemImage: session.locked ? "lock.open" : "lock")
                            }
                            if sessions.count > 1 {
                                Button {
                                    compareBase = session
                                } label: {
                                    Label("Compare with…", systemImage: "rectangle.split.2x1")
                                }
                                Button {
                                    imageCompareBase = session
                                } label: {
                                    Label("Compare images with…", systemImage: "square.split.2x1")
                                }
                            }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button {
                                Task { await togglePinned(session) }
                            } label: {
                                Label(session.pinned ? "Unpin" : "Pin", systemImage: session.pinned ? "pin.slash" : "pin")
                            }
                            .tint(accent)
                        }
                    }
                }
                .onDelete(perform: isEditingList ? nil : deleteSessions)
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if isExportingArchive || isMerging || isDuplicating {
                packingOverlay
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
        .animation(.easeInOut(duration: 0.2), value: isExportingArchive)
        .navigationTitle("Crawls")
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search crawls")
        .toolbar {
            if initialDay == nil && initialMonth == nil && initialYear == nil {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        GlobalSearchView()
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("Search")
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        FavouritesView()
                    } label: {
                        Image(systemName: "star")
                    }
                    .accessibilityLabel("Favourites")
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        AllSessionsOverviewView()
                    } label: {
                        Image(systemName: "chart.bar.xaxis")
                    }
                    .accessibilityLabel("All sessions overview")
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        GlobalRecentlyDeletedView()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Recently deleted")
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        DuplicateImagesView()
                    } label: {
                        Image(systemName: "square.on.square")
                    }
                    .accessibilityLabel("Duplicate images")
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        AllTagsView()
                    } label: {
                        Image(systemName: "tag")
                    }
                    .accessibilityLabel("All tags")
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        SessionNotesView()
                    } label: {
                        Image(systemName: "note.text")
                    }
                    .accessibilityLabel("Session notes")
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        CrawlLaterView()
                    } label: {
                        Image(systemName: "bookmark")
                    }
                    .accessibilityLabel("Crawl later")
                }
            }
            if !sessions.isEmpty {
                if isEditingList {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") {
                            exitEditing()
                        }
                    }
                } else {
                    if hasActiveFilters {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                clearFilters()
                            } label: {
                                Image(systemName: "xmark.circle")
                            }
                            .accessibilityLabel("Clear filters")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Edit") {
                            isEditingList = true
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            notedOnly.toggle()
                        } label: {
                            Image(systemName: notedOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        }
                        .accessibilityLabel(notedOnly ? "Show all sessions" : "Show only noted sessions")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            starredOnly.toggle()
                        } label: {
                            Image(systemName: starredOnly ? "star.circle.fill" : "star.circle")
                        }
                        .accessibilityLabel(starredOnly ? "Show all sessions" : "Show only starred sessions")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            deletedOnly.toggle()
                        } label: {
                            Image(systemName: deletedOnly ? "trash.circle.fill" : "trash.circle")
                        }
                        .accessibilityLabel(deletedOnly ? "Show all sessions" : "Show only sessions with deleted images")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            pagesOnly.toggle()
                        } label: {
                            Image(systemName: pagesOnly ? "doc.circle.fill" : "doc.circle")
                        }
                        .accessibilityLabel(pagesOnly ? "Show all sessions" : "Show only sessions with pages")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Crawl length", selection: $crawlLength) {
                                ForEach(CrawlLength.allCases) { option in
                                    Text(option.rawValue).tag(option)
                                }
                            }
                        } label: {
                            Image(systemName: crawlLength == .any ? "stopwatch" : "stopwatch.fill")
                        }
                        .accessibilityLabel("Filter by crawl length")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Image count", selection: $imageCountFilter) {
                                ForEach(ImageCountFilter.allCases) { option in
                                    Text(option.rawValue).tag(option)
                                }
                            }
                        } label: {
                            Image(systemName: imageCountFilter == .any ? "photo.stack" : "photo.stack.fill")
                        }
                        .accessibilityLabel("Filter by image count")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Sort", selection: $sort) {
                                ForEach(SessionSort.allCases) { option in
                                    Text(option.rawValue).tag(option)
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        .accessibilityLabel("Sort crawls")
                    }
                    if !filteredSessions.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                shareCrawlList()
                            } label: {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .accessibilityLabel("Share crawls list")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                showingRecentlyViewed = true
                            } label: {
                                Label("Recently viewed", systemImage: "clock.arrow.circlepath")
                            }
                            Button {
                                showingHistory = true
                            } label: {
                                Label("History", systemImage: "clock")
                            }
                            Button {
                                showingArchiveImporter = true
                            } label: {
                                Label("Import archive", systemImage: "square.and.arrow.down")
                            }
                            Button {
                                copyCrawlList()
                            } label: {
                                Label("Copy list", systemImage: "doc.on.doc")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("More actions")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingNewCrawl = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("New crawl")
                    }
                }
            }
        }
        .navigationDestination(for: SessionSummary.self) { summary in
            SessionDetailView(summary: summary)
        }
        .navigationDestination(isPresented: $showingRecentlyViewed) {
            RecentlyViewedView()
        }
        .navigationDestination(isPresented: $showingHistory) {
            CrawlHistoryView()
        }
        .navigationDestination(item: $pagesSession) { summary in
            SessionDetailView(summary: summary, initialMode: .pages)
        }
        .navigationDestination(item: $overviewSession) { summary in
            SessionDetailView(summary: summary, initialOverview: true)
        }
        .navigationDestination(item: $duplicatesSession) { summary in
            DuplicateImagesView(initialSessionID: summary.id)
        }
        .navigationDestination(item: $comparison) { pair in
            SessionCompareView(first: pair.first, second: pair.second)
        }
        .navigationDestination(item: $imageComparison) { pair in
            ImageSetCompareView(first: pair.first, second: pair.second)
        }
        .sheet(item: $imageCompareBase, onDismiss: {
            if let pending = pendingImageComparison {
                pendingImageComparison = nil
                imageComparison = pending
            }
        }) { base in
            CompareSessionPicker(base: base, sessions: sessions, title: "Compare images with") { other in
                pendingImageComparison = ImageComparisonRequest(first: base, second: other)
                imageCompareBase = nil
            }
        }
        .sheet(item: $compareBase, onDismiss: {
            if let pending = pendingComparison {
                pendingComparison = nil
                comparison = pending
            }
        }) { base in
            CompareSessionPicker(base: base, sessions: sessions) { other in
                pendingComparison = SessionComparison(first: base, second: other)
                compareBase = nil
            }
        }
        .sheet(item: $firstPageRequest, onDismiss: {
            startPendingRun()
        }) { request in
            FirstPageBrowserView(request: request) { proceed in
                if !proceed {
                    pendingRun = nil
                }
                firstPageRequest = nil
            }
        }
        .sheet(isPresented: $showingNewCrawl, onDismiss: {
            Task { await reload() }
        }) {
            NewCrawlView()
        }
        .fileImporter(isPresented: $showingArchiveImporter, allowedContentTypes: [.zip], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    importRequest = ArchiveImportRequest(url: url)
                }
            case .failure:
                importPickError = "The file could not be opened from Files."
            }
        }
        .sheet(item: $importRequest, onDismiss: {
            Task { await reload() }
        }) { request in
            ArchiveImportSheet(archiveURL: request.url)
        }
        .sheet(item: $recrawlRequest, onDismiss: {
            Task { await reload() }
        }) { request in
            RecrawlFlowView(request: request)
        }
        .alert("Import failed", isPresented: Binding(get: { importPickError != nil }, set: { if !$0 { importPickError = nil } })) {
            Button("OK", role: .cancel) {
                importPickError = nil
            }
        } message: {
            Text(importPickError ?? "")
        }
        .sheet(isPresented: $isPresentingRun, onDismiss: {
            activeRun = nil
            Task { await reload() }
        }) {
            if let activeRun {
                let run = activeRun
                NavigationStack {
                    LiveCrawlView(run: run, onDone: {
                        isPresentingRun = false
                    })
                }
                .onDisappear {
                    run.stop()
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isEditingList {
                editBar
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .alert("Export failed", isPresented: Binding(get: { archiveError != nil }, set: { if !$0 { archiveError = nil } })) {
            Button("OK", role: .cancel) {
                archiveError = nil
            }
        } message: {
            Text(archiveError ?? "")
        }
        .alert("Merge failed", isPresented: Binding(get: { mergeError != nil }, set: { if !$0 { mergeError = nil } })) {
            Button("OK", role: .cancel) {
                mergeError = nil
            }
        } message: {
            Text(mergeError ?? "")
        }
        .confirmationDialog(
            mergeTitle,
            isPresented: $confirmingBulkMerge,
            titleVisibility: .visible
        ) {
            Button("Merge") {
                mergeSelectedSessions()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(mergeMessage)
        }
        .confirmationDialog(
            selection.count == 1 ? "Delete 1 session?" : "Delete \(selection.count) sessions?",
            isPresented: $confirmingBulkDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteSelectedSessions()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Their folders and databases will be removed permanently.")
        }
        .confirmationDialog(
            restoreDeletedTitle,
            isPresented: restoreDialogBinding,
            titleVisibility: .visible,
            presenting: restoreTarget
        ) { session in
            Button("Restore deleted") {
                restoreDeleted(for: session)
            }
            Button("Cancel", role: .cancel) {}
        } message: { session in
            let count = session.deletedCount
            Text(count == 1
                 ? "Restores 1 image back into “\(session.name)”."
                 : "Restores \(count) images back into “\(session.name)”.")
        }
        .confirmationDialog(
            clearDeletedTitle,
            isPresented: clearDialogBinding,
            titleVisibility: .visible,
            presenting: clearTarget
        ) { session in
            Button("Clear deleted", role: .destructive) {
                clearDeleted(for: session)
            }
            Button("Cancel", role: .cancel) {}
        } message: { session in
            let count = session.deletedCount
            Text(count == 1
                 ? "Removes 1 image from “\(session.name)” for good. It cannot be restored afterwards."
                 : "Removes \(count) images from “\(session.name)” for good. They cannot be restored afterwards.")
        }
        .alert("Rename session", isPresented: $showingRename) {
            TextField("Session name", text: $renameText)
            Button("Save") {
                if let target = renameTarget {
                    renameSession(target)
                }
                renameTarget = nil
            }
            Button("Cancel", role: .cancel) {
                renameTarget = nil
            }
        } message: {
            Text("The new name is saved with this session.")
        }
        .alert("Add prefix", isPresented: $showingPrefix) {
            TextField("Prefix", text: $prefixText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Add") {
                applyPrefixToSelection()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let count = selection.count
            Text(count == 1
                 ? "Puts the prefix in front of the selected session's name."
                 : "Puts the prefix in front of the names of the \(count) selected sessions.")
        }
        .alert("Remove prefix", isPresented: $showingRemovePrefix) {
            TextField("Prefix", text: $removePrefixText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Remove") {
                applyRemovePrefixToSelection()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let count = selection.count
            Text(count == 1
                 ? "Strips the prefix from the front of the selected session's name when it starts with it."
                 : "Strips the prefix from the front of the names of the \(count) selected sessions that start with it.")
        }
        .alert("Add suffix", isPresented: $showingSuffix) {
            TextField("Suffix", text: $suffixText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Add") {
                applySuffixToSelection()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let count = selection.count
            Text(count == 1
                 ? "Appends the suffix to the end of the selected session's name."
                 : "Appends the suffix to the end of the names of the \(count) selected sessions.")
        }
        .alert("Remove suffix", isPresented: $showingRemoveSuffix) {
            TextField("Suffix", text: $removeSuffixText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Remove") {
                applyRemoveSuffixToSelection()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let count = selection.count
            Text(count == 1
                 ? "Strips the suffix from the end of the selected session's name when it ends with it."
                 : "Strips the suffix from the end of the names of the \(count) selected sessions that end with it.")
        }
        .onAppear {
            if !didApplyInitialDay, let initialDay {
                didApplyInitialDay = true
                dayFilter = Calendar.current.startOfDay(for: initialDay)
            }
            if !didApplyInitialMonth, let initialMonth {
                didApplyInitialMonth = true
                let calendar = Calendar.current
                monthFilter = calendar.date(from: calendar.dateComponents([.year, .month], from: initialMonth)) ?? initialMonth
            }
            if !didApplyInitialYear, let initialYear {
                didApplyInitialYear = true
                yearFilter = initialYear
            }
            Task { await reload() }
        }
        .refreshable {
            await reload()
        }
    }

    private var startHostFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    selectedStartHost = nil
                } label: {
                    hostChip("All hosts", isSelected: selectedStartHost == nil)
                }
                .buttonStyle(.plain)
                ForEach(startHostCounts) { item in
                    Button {
                        selectedStartHost = item.host
                    } label: {
                        hostChip("\(item.host) (\(item.count))", isSelected: selectedStartHost == item.host)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private var tagFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    selectedTag = nil
                } label: {
                    hostChip("All tags", isSelected: selectedTag == nil)
                }
                .buttonStyle(.plain)
                ForEach(tagSessionCounts) { item in
                    Button {
                        selectedTag = item.tag
                    } label: {
                        hostChip("\(item.tag) (\(item.count))", isSelected: selectedTag == item.tag)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func activeTagChip(_ tag: String) -> some View {
        HStack {
            Button {
                selectedTag = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "tag")
                        .font(.caption2)
                    Text(tag)
                        .font(.footnote.weight(.medium))
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(tag) filter")
            Spacer(minLength: 0)
        }
    }

    private func hostChip(_ text: String, isSelected: Bool) -> some View {
        Text(text)
            .font(.footnote.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(isSelected ? accent : Color(.tertiarySystemFill))
            )
    }

    private var selectedSessions: [SessionSummary] {
        sessions.filter { selection.contains($0.id) }
    }

    private var selectionTotalsText: String {
        let chosen = selectedSessions
        let images = chosen.reduce(0) { $0 + $1.imageCount }
        let bytes = chosen.reduce(0) { $0 + $1.storageBytes }
        let imageText = "\(images) \(images == 1 ? "image" : "images")"
        let sizeText = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        return "\(imageText) · \(sizeText)"
    }

    private var editBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button(allSelected ? "Clear" : "Select All") {
                    if allSelected {
                        selection.removeAll()
                    } else {
                        selection = Set(sessions.map { $0.id })
                    }
                }
                .buttonStyle(.bordered)

                Menu {
                    Button {
                        prefixText = ""
                        showingPrefix = true
                    } label: {
                        Label("Add prefix", systemImage: "textformat")
                    }
                    Button {
                        removePrefixText = ""
                        showingRemovePrefix = true
                    } label: {
                        Label("Remove prefix", systemImage: "textformat.size.smaller")
                    }
                } label: {
                    Label("Prefix", systemImage: "textformat")
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty || isPrefixing || isRemovingPrefix)

                Menu {
                    Button {
                        suffixText = ""
                        showingSuffix = true
                    } label: {
                        Label("Add suffix", systemImage: "textformat.size.larger")
                    }
                    Button {
                        removeSuffixText = ""
                        showingRemoveSuffix = true
                    } label: {
                        Label("Remove suffix", systemImage: "textformat.size.smaller")
                    }
                } label: {
                    Label("Suffix", systemImage: "textformat.size.larger")
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty || isSuffixing || isRemovingSuffix)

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

            HStack(spacing: 12) {
                Button {
                    exportSelectedArchive()
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.isEmpty || isExportingArchive)

                Button {
                    confirmingBulkMerge = true
                } label: {
                    Label("Merge", systemImage: "arrow.triangle.merge")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selection.count < 2 || isMerging || isExportingArchive)

                Button(role: .destructive) {
                    confirmingBulkDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(selection.isEmpty)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var packingOverlay: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(isDuplicating ? "Duplicating session…" : (isMerging ? "Merging sessions…" : "Packing archive…"))
                    .font(.subheadline.weight(.medium))
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func crawlListLines(for listed: [SessionSummary]) -> [String] {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return listed.map { summary in
            let size = ByteCountFormatter.string(fromByteCount: Int64(summary.storageBytes), countStyle: .file)
            var line = "\(summary.name)\t\(summary.host)\t\(summary.imageCount) images\t\(summary.pageCount) pages\t\(size)\t\(formatter.string(from: summary.createdAt))"
            if let durationText = summary.durationText {
                line += " · \(durationText)"
            }
            return line
        }
    }

    private func shareCrawlList() {
        let listed = filteredSessions
        guard !listed.isEmpty else { return }
        var lines: [String] = ["Image Crawler — crawls list", ""]
        lines.append(contentsOf: crawlListLines(for: listed))
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("crawls-list.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func copyOverviewSummary(for summary: SessionSummary) {
        Task { @MainActor in
            guard let text = await loadOverviewSummaryText(for: summary) else { return }
            UIPasteboard.general.string = text
            let message = "Summary copied"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func shareOverviewSummary(for summary: SessionSummary) {
        Task { @MainActor in
            guard let text = await loadOverviewSummaryText(for: summary) else { return }
            let cleanedName = summary.name
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .joined(separator: "-")
            let fileName = cleanedName.isEmpty ? "crawl-summary.txt" : "crawl-summary-\(cleanedName).txt"
            let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
            do {
                try text.write(to: fileURL, atomically: true, encoding: .utf8)
                sharePayload = SharePayload(urls: [fileURL])
            } catch {
                sharePayload = nil
            }
        }
    }

    private func copySessionLinks(for summary: SessionSummary) {
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { return }
            let pages = await database.pages()
            let records = await database.records()
            await database.close()
            var lines: [String] = []
            lines.append(contentsOf: pages.map { $0.url })
            lines.append(contentsOf: records.map { $0.url })
            var seen = Set<String>()
            let unique = lines.filter { !$0.isEmpty && seen.insert($0).inserted }
            guard !unique.isEmpty else { return }
            UIPasteboard.general.string = unique.joined(separator: "\n")
            let message = "Copied \(unique.count) \(unique.count == 1 ? "link" : "links")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func loadOverviewSummaryText(for summary: SessionSummary) async -> String? {
        let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return nil }
        let stats = await database.stats()
        let pages = await database.pages()
        let topPages = Array(
            pages
                .filter { $0.imageCount > 0 }
                .sorted { lhs, rhs in
                    if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                    return lhs.crawledAt < rhs.crawledAt
                }
                .prefix(5)
        )
        let note = (await database.meta("note")) ?? ""
        let deleted = await database.deletedImages()
        await database.close()
        return SessionOverviewView.overviewSummaryText(
            summary: summary,
            stats: stats,
            deletedCount: deleted.count,
            deletedBytes: deleted.reduce(0) { $0 + $1.byteSize },
            topPages: topPages,
            note: note
        )
    }

    private func copyCrawlList() {
        let listed = filteredSessions
        guard !listed.isEmpty else { return }
        let lines = crawlListLines(for: listed)
        UIPasteboard.general.string = lines.joined(separator: "\n")
        let message = listed.count == 1 ? "Copied 1 session" : "Copied \(listed.count) sessions"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func copyName(_ name: String) {
        guard !name.isEmpty else { return }
        UIPasteboard.general.string = name
        let message = "Name copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func duplicateSession(_ summary: SessionSummary) {
        guard !isMerging, !isDuplicating, !isExportingArchive else { return }
        isDuplicating = true
        mergeError = nil
        let newName = "\(summary.name) copy"
        Task { @MainActor in
            let copy: OpenSession
            do {
                copy = try await SessionStore.create(name: newName, startURLs: [], settings: CrawlSettings())
            } catch {
                isDuplicating = false
                mergeError = "Could not create the duplicated session."
                return
            }
            let target = copy.database
            let sourceURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let source = try? SessionDatabase(fileURL: sourceURL) else {
                await target.close()
                SessionStore.delete(id: copy.id)
                isDuplicating = false
                mergeError = "Could not open the session to duplicate."
                return
            }
            for key in ["start_url", "start_urls", "settings"] {
                if let value = await source.meta(key), !value.isEmpty {
                    await target.setMeta(key, value)
                }
            }
            var hashByID: [Int64: String] = [:]
            for hashed in await source.hashedImages() {
                hashByID[hashed.record.id] = hashed.hash
            }
            var imageCount = 0
            let records = await source.exportRecords()
            let tagsByImage = await source.allImageTags()
            for record in records {
                guard let data = await source.imageData(id: record.id), !data.isEmpty else { continue }
                let thumb = ImageDecoding.thumbnailData(from: data, maxPixel: 360) ?? (data.count < 300_000 ? data : Data())
                let hash = hashByID[record.id] ?? ImageDecoding.contentHash(of: data)
                let outcome = await target.insertImage(
                    url: record.url,
                    sourcePage: record.sourcePage,
                    mime: record.mime,
                    byteSize: data.count,
                    width: record.width,
                    height: record.height,
                    hash: hash,
                    skipDuplicates: false,
                    data: data,
                    thumb: thumb
                )
                if case .inserted(let newID) = outcome {
                    imageCount += 1
                    let tags = tagsByImage[record.id] ?? []
                    if !tags.isEmpty {
                        await target.setTags(ids: [newID], tags: tags)
                    }
                    if record.favourite {
                        await target.setFavourite(ids: [newID], value: true)
                    }
                }
            }
            let deletedTags = await source.deletedImageTags()
            let deletedRecords = await source.deletedExportRecords()
            for record in deletedRecords {
                guard let data = await source.deletedImageData(id: record.id), !data.isEmpty else { continue }
                let thumb = ImageDecoding.thumbnailData(from: data, maxPixel: 360) ?? (data.count < 300_000 ? data : Data())
                await target.insertDeletedImage(
                    url: record.url,
                    sourcePage: record.sourcePage,
                    mime: record.mime,
                    byteSize: data.count,
                    width: record.width,
                    height: record.height,
                    thumb: thumb,
                    hash: ImageDecoding.contentHash(of: data),
                    favourite: record.favourite,
                    createdAt: Date().timeIntervalSince1970,
                    deletedAt: record.deletedAt,
                    data: data,
                    tags: deletedTags[record.id] ?? []
                )
            }
            let note = ((await source.meta("note")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty {
                await target.setMeta("note", note)
            }
            await source.close()
            await target.close()
            isDuplicating = false
            await reload()
            let message = "Duplicated as “\(newName)” with \(imageCount) \(imageCount == 1 ? "image" : "images")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func applyRemoveSuffixToSelection() {
        let suffix = removeSuffixText
        guard !suffix.isEmpty, !selection.isEmpty, !isRemovingSuffix else { return }
        let chosen = sessions.filter { selection.contains($0.id) }
        guard !chosen.isEmpty else { return }
        isRemovingSuffix = true
        Task { @MainActor in
            var renamed = 0
            for summary in chosen where summary.name.hasSuffix(suffix) {
                let stripped = String(summary.name.dropLast(suffix.count))
                let newName = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !newName.isEmpty else { continue }
                let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
                if let database = try? SessionDatabase(fileURL: databaseURL) {
                    await database.setMeta("name", newName)
                    await database.close()
                    renamed += 1
                }
            }
            isRemovingSuffix = false
            await reload()
            let message = renamed == 0 ? "No sessions were renamed" : "Renamed \(renamed) \(renamed == 1 ? "session" : "sessions")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func applySuffixToSelection() {
        let suffix = suffixText
        guard !suffix.isEmpty, !selection.isEmpty, !isSuffixing else { return }
        let chosen = sessions.filter { selection.contains($0.id) }
        guard !chosen.isEmpty else { return }
        isSuffixing = true
        Task { @MainActor in
            var renamed = 0
            for summary in chosen {
                let newName = summary.name + suffix
                let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
                if let database = try? SessionDatabase(fileURL: databaseURL) {
                    await database.setMeta("name", newName)
                    await database.close()
                    renamed += 1
                }
            }
            isSuffixing = false
            await reload()
            let message = renamed == 0 ? "No sessions were renamed" : "Renamed \(renamed) \(renamed == 1 ? "session" : "sessions")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func applyRemovePrefixToSelection() {
        let prefix = removePrefixText
        guard !prefix.isEmpty, !selection.isEmpty, !isRemovingPrefix else { return }
        let chosen = sessions.filter { selection.contains($0.id) }
        guard !chosen.isEmpty else { return }
        isRemovingPrefix = true
        Task { @MainActor in
            var renamed = 0
            for summary in chosen where summary.name.hasPrefix(prefix) {
                let stripped = String(summary.name.dropFirst(prefix.count))
                let newName = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !newName.isEmpty else { continue }
                let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
                if let database = try? SessionDatabase(fileURL: databaseURL) {
                    await database.setMeta("name", newName)
                    await database.close()
                    renamed += 1
                }
            }
            isRemovingPrefix = false
            await reload()
            let message = renamed == 0 ? "No sessions were renamed" : "Renamed \(renamed) \(renamed == 1 ? "session" : "sessions")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func applyPrefixToSelection() {
        let prefix = prefixText
        guard !prefix.isEmpty, !selection.isEmpty, !isPrefixing else { return }
        let chosen = sessions.filter { selection.contains($0.id) }
        guard !chosen.isEmpty else { return }
        isPrefixing = true
        Task { @MainActor in
            var renamed = 0
            for summary in chosen {
                let newName = prefix + summary.name
                let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
                if let database = try? SessionDatabase(fileURL: databaseURL) {
                    await database.setMeta("name", newName)
                    await database.close()
                    renamed += 1
                }
            }
            isPrefixing = false
            await reload()
            let message = renamed == 0 ? "No sessions were renamed" : "Renamed \(renamed) \(renamed == 1 ? "session" : "sessions")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func renameSession(_ summary: SessionSummary) {
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != summary.name else { return }
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            if let database = try? SessionDatabase(fileURL: databaseURL) {
                await database.setMeta("name", newName)
                await database.close()
            }
            await reload()
            let message = "Session renamed"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private var restoreDeletedTitle: String {
        let count = restoreTarget?.deletedCount ?? 0
        return count == 1 ? "Restore 1 deleted image?" : "Restore \(count) deleted images?"
    }

    private var clearDeletedTitle: String {
        let count = clearTarget?.deletedCount ?? 0
        return count == 1 ? "Clear 1 deleted image?" : "Clear \(count) deleted images?"
    }

    private var clearDialogBinding: Binding<Bool> {
        Binding(
            get: { clearTarget != nil },
            set: { isOn in
                if !isOn { clearTarget = nil }
            }
        )
    }

    private func clearDeleted(for summary: SessionSummary) {
        guard !isClearingDeleted else { return }
        isClearingDeleted = true
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            if let database = try? SessionDatabase(fileURL: databaseURL) {
                await database.clearDeletedImages()
                await database.close()
            }
            isClearingDeleted = false
            await reload()
            let removed = summary.deletedCount
            guard removed > 0 else { return }
            let message = "Removed \(removed) \(removed == 1 ? "image" : "images")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private var restoreDialogBinding: Binding<Bool> {
        Binding(
            get: { restoreTarget != nil },
            set: { isOn in
                if !isOn { restoreTarget = nil }
            }
        )
    }

    private func restoreDeleted(for summary: SessionSummary) {
        guard !isRestoringDeleted else { return }
        isRestoringDeleted = true
        Task { @MainActor in
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            var restored = 0
            if let database = try? SessionDatabase(fileURL: databaseURL) {
                let records = await database.deletedImages()
                for record in records {
                    if await database.restoreDeletedImage(id: record.id) {
                        restored += 1
                    }
                }
                await database.close()
            }
            isRestoringDeleted = false
            await reload()
            guard restored > 0 else { return }
            let message = "Restored \(restored) \(restored == 1 ? "image" : "images")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func exportSelectedArchive() {
        guard !selection.isEmpty, !isExportingArchive else { return }
        let chosen = sessions.filter { selection.contains($0.id) }
        guard !chosen.isEmpty else { return }
        let sources = chosen.map { FavouriteArchiveSource(sessionID: $0.id, sessionName: $0.name) }
        isExportingArchive = true
        archiveError = nil
        Task { @MainActor in
            do {
                let archiveURL = try await SessionArchiveExporter.exportSessions(sessions: sources)
                isExportingArchive = false
                sharePayload = SharePayload(urls: [archiveURL])
            } catch {
                isExportingArchive = false
                archiveError = error.localizedDescription
            }
        }
    }

    private func mergeSelectedSessions() {
        guard selection.count >= 2, !isMerging, !isExportingArchive else { return }
        let chosen = sessions.filter { selection.contains($0.id) }
        guard chosen.count >= 2 else { return }
        isMerging = true
        mergeError = nil
        Task { @MainActor in
            let merged: OpenSession
            do {
                merged = try await SessionStore.create(name: "Merged session", startURLs: [], settings: CrawlSettings())
            } catch {
                isMerging = false
                mergeError = "Could not create the merged session."
                return
            }
            let target = merged.database
            var notes: [String] = []
            for (index, summary) in chosen.enumerated() {
                let sourceURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let source = try? SessionDatabase(fileURL: sourceURL) else { continue }

                if index == 0 {
                    for key in ["start_url", "start_urls", "settings"] {
                        if let value = await source.meta(key), !value.isEmpty {
                            await target.setMeta(key, value)
                        }
                    }
                }

                var hashByID: [Int64: String] = [:]
                for hashed in await source.hashedImages() {
                    hashByID[hashed.record.id] = hashed.hash
                }
                let records = await source.exportRecords()
                let tagsByImage = await source.allImageTags()
                for record in records {
                    guard let data = await source.imageData(id: record.id), !data.isEmpty else { continue }
                    let thumb = ImageDecoding.thumbnailData(from: data, maxPixel: 360) ?? (data.count < 300_000 ? data : Data())
                    let hash = hashByID[record.id] ?? ImageDecoding.contentHash(of: data)
                    let outcome = await target.insertImage(
                        url: record.url,
                        sourcePage: record.sourcePage,
                        mime: record.mime,
                        byteSize: data.count,
                        width: record.width,
                        height: record.height,
                        hash: hash,
                        skipDuplicates: false,
                        data: data,
                        thumb: thumb
                    )
                    if case .inserted(let newID) = outcome {
                        let tags = tagsByImage[record.id] ?? []
                        if !tags.isEmpty {
                            await target.setTags(ids: [newID], tags: tags)
                        }
                        if record.favourite {
                            await target.setFavourite(ids: [newID], value: true)
                        }
                    }
                }

                let deletedTags = await source.deletedImageTags()
                let deletedRecords = await source.deletedExportRecords()
                for record in deletedRecords {
                    guard let data = await source.deletedImageData(id: record.id), !data.isEmpty else { continue }
                    let thumb = ImageDecoding.thumbnailData(from: data, maxPixel: 360) ?? (data.count < 300_000 ? data : Data())
                    await target.insertDeletedImage(
                        url: record.url,
                        sourcePage: record.sourcePage,
                        mime: record.mime,
                        byteSize: data.count,
                        width: record.width,
                        height: record.height,
                        thumb: thumb,
                        hash: ImageDecoding.contentHash(of: data),
                        favourite: record.favourite,
                        createdAt: Date().timeIntervalSince1970,
                        deletedAt: record.deletedAt,
                        data: data,
                        tags: deletedTags[record.id] ?? []
                    )
                }

                for page in await source.pages() {
                    await target.recordPage(url: page.url, depth: page.depth, status: page.status, imagesFound: page.imageCount, title: page.title)
                }

                let note = ((await source.meta("note")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !note.isEmpty {
                    notes.append(note)
                }
                await source.close()
            }
            if !notes.isEmpty {
                await target.setMeta("note", notes.joined(separator: "\n\n"))
            }
            await target.close()

            for summary in chosen {
                SessionStore.delete(id: summary.id)
            }
            sessions.removeAll { selection.contains($0.id) }
            selection.removeAll()
            isMerging = false
            await reload()
            if sessions.isEmpty {
                isEditingList = false
            }
            let message = "Merged \(chosen.count) sessions into one"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func toggleSelection(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    private func exitEditing() {
        isEditingList = false
        selection.removeAll()
    }

    private var mergeTitle: String {
        "Merge \(selection.count) sessions?"
    }

    private var mergeMessage: String {
        let chosen = sessions.filter { selection.contains($0.id) }
        let images = chosen.reduce(0) { $0 + $1.imageCount }
        let deleted = chosen.reduce(0) { $0 + $1.deletedCount }
        let imageText = "\(images) \(images == 1 ? "image" : "images")"
        let deletedText = deleted > 0 ? " and \(deleted) recently deleted" : ""
        return "They become one new session holding \(imageText)\(deletedText), with their tags and notes. The \(selection.count) old sessions are removed after the merge."
    }

    private func deleteSelectedSessions() {
        let ids = selection
        for id in ids {
            SessionStore.delete(id: id)
        }
        sessions.removeAll { ids.contains($0.id) }
        selection.removeAll()
        pruneStartHostFilterIfNeeded()
        if sessions.isEmpty {
            isEditingList = false
        }
    }

    @MainActor
    private func reload() async {
        sessions = await SessionStore.list()
        await loadTagIndex()
        pruneStartHostFilterIfNeeded()
        isLoading = false
    }

    @MainActor
    private func loadTagIndex() async {
        var idsByTag: [String: Set<String>] = [:]
        for summary in sessions {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let tags = await database.allTags()
            await database.close()
            for tag in tags {
                idsByTag[tag, default: []].insert(summary.id)
            }
        }
        sessionIDsByTag = idsByTag
        tagSessionCounts = idsByTag
            .map { TagSessionCount(tag: $0.key, count: $0.value.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag < $1.tag }
        if let selectedTag, idsByTag[selectedTag] == nil {
            self.selectedTag = nil
        }
    }

    private func pruneStartHostFilterIfNeeded() {
        if let selectedStartHost, !startHostCounts.contains(where: { $0.host == selectedStartHost }) {
            self.selectedStartHost = nil
        }
    }

    @MainActor
    private func continueSession(_ session: SessionSummary) async {
        guard !isPresentingRun else { return }
        do {
            let open = try await SessionStore.openExisting(id: session.id)
            let urls = open.startURLs.filter { url in
                let scheme = url.scheme?.lowercased()
                return scheme == "http" || scheme == "https"
            }
            guard !urls.isEmpty else { return }
            let settings = open.settings ?? settingsStore.settings
            let run = CrawlRun(startURLs: urls, sessionName: open.name, sessionID: open.id, settings: settings, database: open.database)
            if let request = FirstPageRequest.make(urls: urls, settings: settings) {
                pendingRun = run
                firstPageRequest = request
                return
            }
            activeRun = run
            isPresentingRun = true
            run.start()
        } catch {
            return
        }
    }

    private func startPendingRun() {
        guard let run = pendingRun else { return }
        pendingRun = nil
        activeRun = run
        isPresentingRun = true
        run.start()
    }

    @MainActor
    private func togglePinned(_ session: SessionSummary) async {
        await SessionStore.setPinned(id: session.id, pinned: !session.pinned)
        await reload()
    }

    @MainActor
    private func toggleLocked(_ session: SessionSummary) async {
        await SessionStore.setLocked(id: session.id, locked: !session.locked)
        await reload()
    }

    private func deleteSessions(at offsets: IndexSet) {
        let ordered = filteredSessions
        let ids = offsets.map { ordered[$0].id }
        for id in ids {
            SessionStore.delete(id: id)
        }
        let removed = Set(ids)
        sessions.removeAll { removed.contains($0.id) }
        pruneStartHostFilterIfNeeded()
    }
}

struct SessionRow: View {
    let summary: SessionSummary

    @Environment(\.appAccentColor) private var accent

    var body: some View {
        HStack(spacing: 12) {
            cover
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if summary.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundStyle(accent)
                            .accessibilityLabel("Pinned")
                    }
                    Text(summary.name)
                        .font(.headline)
                        .lineLimit(1)
                    if summary.locked {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Locked")
                    }
                    if summary.hasNote {
                        Image(systemName: "note.text")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Has a note")
                    }
                }
                Text(summary.host)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Label("\(summary.imageCount) images", systemImage: "photo")
                    if summary.pageCount > 0 {
                        Text("·")
                        Label("\(summary.pageCount)", systemImage: "doc.text")
                            .accessibilityLabel(summary.pageCount == 1 ? "1 page" : "\(summary.pageCount) pages")
                    }
                    if summary.favouriteCount > 0 {
                        Text("·")
                        Label("\(summary.favouriteCount)", systemImage: "star")
                            .accessibilityLabel("\(summary.favouriteCount) starred")
                    }
                    if summary.deletedCount > 0 {
                        Text("·")
                        Label("\(summary.deletedCount) · \(ByteCountFormatter.string(fromByteCount: Int64(summary.deletedBytes), countStyle: .file))", systemImage: "trash")
                            .accessibilityLabel("\(summary.deletedCount) recently deleted, \(ByteCountFormatter.string(fromByteCount: Int64(summary.deletedBytes), countStyle: .file))")
                    }
                    Text("·")
                    Text(ByteCountFormatter.string(fromByteCount: Int64(summary.storageBytes), countStyle: .file))
                    Text("·")
                    Text(summary.createdAt, style: .date)
                    if let durationText = summary.durationText {
                        Text("·")
                        Text(durationText)
                            .accessibilityLabel("Took \(durationText)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }

    private var cover: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accent.opacity(0.12))
            if let data = summary.coverThumb, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3)
                    .foregroundStyle(accent)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
