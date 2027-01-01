//
//  BlockedHostsView.swift
//  Image Crawler
//
//  Every host in the Skip image hosts setting, with an add field and
//  an Unblock action on each row.
//

import SwiftUI
import UIKit

struct BlockedHostsView: View {
    private let sessionID: String?
    private let sessionName: String
    @EnvironmentObject private var settingsStore: SettingsStore
    @State private var inputText = ""
    @State private var searchText = ""
    @State private var sharePayload: SharePayload?
    @State private var copiedNotice: String?
    @State private var usage: [String: BlockedHostUsage] = [:]
    @State private var showClearConfirmation = false
    @State private var sort: BlockedHostsSort = .newest
    @State private var withImagesOnly = false
    @State private var sessionFilterActive: Bool
    @State private var sessionHosts: Set<String> = []

    init(sessionID: String? = nil, sessionName: String = "") {
        self.sessionID = sessionID
        self.sessionName = sessionName
        _sessionFilterActive = State(initialValue: sessionID != nil)
    }

    private struct BlockedHostUsage {
        var images = 0
        var sessions = 0
    }

    private enum BlockedHostsSort: String, CaseIterable, Identifiable {
        case newest = "Newest added"
        case mostImages = "Most images"
        case name = "Name A–Z"

        var id: String { rawValue }
    }

    private var blockedHosts: [String] {
        var seen: Set<String> = []
        return CrawlSettings.terms(from: settingsStore.settings.skipHostsText).filter { seen.insert($0).inserted }
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredHosts: [String] {
        var hosts = blockedHosts
        if sessionFilterActive {
            hosts = hosts.filter { sessionHosts.contains($0) }
        }
        var searched = query.isEmpty ? hosts : hosts.filter { $0.lowercased().contains(query) }
        if withImagesOnly {
            searched = searched.filter { (usage[$0]?.images ?? 0) > 0 }
        }
        switch sort {
        case .newest:
            return searched
        case .mostImages:
            return searched.sorted { lhs, rhs in
                let left = usage[lhs]?.images ?? 0
                let right = usage[rhs]?.images ?? 0
                if left != right { return left > right }
                return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
            }
        case .name:
            return searched.sorted { lhs, rhs in
                lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
            }
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 0) {
                if sessionFilterActive {
                    sessionFilterCard
                }
                inputField
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                if blockedHosts.isEmpty {
                    emptyState
                } else {
                    if sessionFilterActive {
                        VStack(spacing: 6) {
                            sessionFilterNote
                            searchField
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    } else {
                        searchField
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }
                    savedImagesToggle
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    if filteredHosts.isEmpty {
                        noMatchCard
                            .padding(.horizontal, 16)
                        Spacer(minLength: 0)
                    } else {
                        List {
                            ForEach(filteredHosts, id: \.self) { host in
                                row(host)
                                    .listRowBackground(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(Color(.secondarySystemGroupedBackground))
                                    )
                                    .listRowSeparator(.hidden)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            unblock(host)
                                        } label: {
                                            Label("Unblock", systemImage: "hand.raised.slash")
                                        }
                                    }
                                    .contextMenu {
                                        Button {
                                            copyHost(host)
                                        } label: {
                                            Label("Copy host", systemImage: "doc.on.doc")
                                        }
                                    }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .listRowSpacing(10)
                    }
                    clearAllButton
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
        .navigationTitle("Blocked hosts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !blockedHosts.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(BlockedHostsSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort blocked hosts")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportCSV()
                    } label: {
                        Image(systemName: "tablecells")
                    }
                    .disabled(filteredHosts.isEmpty)
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copySummary()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .disabled(filteredHosts.isEmpty)
                    .accessibilityLabel("Copy summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareHosts()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(filteredHosts.isEmpty)
                    .accessibilityLabel("Share blocked hosts")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            copyList()
                        } label: {
                            Label("Copy list", systemImage: "doc.on.doc")
                        }
                        .disabled(filteredHosts.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Blocked hosts actions")
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .confirmationDialog(
            "Unblock all blocked hosts?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear all", role: .destructive) {
                clearAllHosts()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(clearConfirmationMessage)
        }
        .task {
            await loadUsage()
        }
    }

    private var clearAllButton: some View {
        Button(role: .destructive) {
            showClearConfirmation = true
        } label: {
            Label("Clear all", systemImage: "trash")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var clearConfirmationMessage: String {
        let count = blockedHosts.count
        return count == 1
            ? "This removes 1 host from Skip image hosts so future crawls take its images again."
            : "This removes all \(count) hosts from Skip image hosts so future crawls take their images again."
    }

    private func clearAllHosts() {
        settingsStore.settings.skipHostsText = ""
        searchText = ""
        withImagesOnly = false
        usage = [:]
    }

    private var blockedHostLines: [String] {
        var lines = filteredHosts.map { host -> String in
            guard let entry = usage[host], entry.images > 0 else { return "\(host)\tNo saved images yet" }
            return "\(host)\t\(usageText(for: host))"
        }
        let count = blockedHosts.count
        lines.append("")
        lines.append(count == 1 ? "1 host blocked" : "\(count) hosts blocked")
        return lines
    }

    private func exportCSV() {
        let listed = filteredHosts
        guard !listed.isEmpty else { return }
        var rows: [[String]] = [["Host", "Images", "Sessions"]]
        for host in listed {
            let info = usage[host]
            rows.append([host, "\(info?.images ?? 0)", "\(info?.sessions ?? 0)"])
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("blocked-hosts.csv")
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

    private func shareHosts() {
        guard !filteredHosts.isEmpty else { return }
        let text = blockedHostLines.joined(separator: "\n")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("blocked-hosts.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func copySummary() {
        let hosts = filteredHosts
        guard !hosts.isEmpty else { return }
        let lines = hosts.map { host -> String in
            let info = usage[host]
            let images = info?.images ?? 0
            let sessions = info?.sessions ?? 0
            let imageLabel = images == 1 ? "1 image" : "\(images) images"
            let sessionLabel = sessions == 1 ? "1 session" : "\(sessions) sessions"
            return "\(host) · \(imageLabel) · \(sessionLabel)"
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        let message = hosts.count == 1 ? "Copied 1 blocked host" : "Copied \(hosts.count) blocked hosts"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func copyList() {
        let hosts = filteredHosts
        guard !hosts.isEmpty else { return }
        UIPasteboard.general.string = blockedHostLines.joined(separator: "\n")
        let message = hosts.count == 1 ? "Copied 1 host" : "Copied \(hosts.count) hosts"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private var sessionFilterCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sessionName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 8) {
                Text("Only blocked hosts that supplied images in this session are listed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button("Clear filter") {
                    clearSessionFilter()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var sessionFilterNote: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("Showing only this session's blocked hosts.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func clearSessionFilter() {
        sessionFilterActive = false
        searchText = ""
    }

    private var inputField: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("ads.example.com", text: $inputText)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        addHost()
                    }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Button("Add") {
                addHost()
            }
            .buttonStyle(.borderedProminent)
            .disabled(trimmedInput.isEmpty)
        }
    }

    private var trimmedInput: String {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search blocked hosts", text: $searchText)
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

    private var savedImagesToggle: some View {
        Toggle(isOn: $withImagesOnly) {
            Text("With saved images")
                .font(.subheadline)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private var noMatchMessage: String {
        if !trimmedSearch.isEmpty {
            return "No blocked host matches “\(trimmedSearch)”."
        }
        if sessionFilterActive {
            return "No blocked host supplied images in this session."
        }
        return "No blocked host has saved images yet."
    }

    private var noMatchButtonTitle: String {
        if !trimmedSearch.isEmpty {
            return "Clear search"
        }
        if sessionFilterActive {
            return "Show all blocked hosts"
        }
        return withImagesOnly ? "Clear filter" : "Clear search"
    }

    private var noMatchCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(noMatchMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button(noMatchButtonTitle) {
                if !trimmedSearch.isEmpty {
                    searchText = ""
                    withImagesOnly = false
                } else if sessionFilterActive {
                    clearSessionFilter()
                } else {
                    withImagesOnly = false
                }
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
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            Image(systemName: "shield")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No blocked hosts")
                .font(.headline)
            Text("Add a host above and future crawls will ignore its images.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }

    private func row(_ host: String) -> some View {
        HStack(spacing: 12) {
            NavigationLink {
                HostImagesView(host: host)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(host)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(usageText(for: host))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button("Unblock") {
                unblock(host)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func usageText(for host: String) -> String {
        guard let entry = usage[host], entry.images > 0 else {
            return "No saved images yet"
        }
        let images = "\(entry.images) \(entry.images == 1 ? "image" : "images")"
        let sessions = "\(entry.sessions) \(entry.sessions == 1 ? "session" : "sessions")"
        return "\(images) across \(sessions)"
    }

    private func loadUsage() async {
        let blocked = blockedHosts
        guard !blocked.isEmpty else {
            usage = [:]
            return
        }
        let summaries = await SessionStore.list()
        var totals: [String: BlockedHostUsage] = [:]
        var matchedInSession: Set<String> = []
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let sessionHosts = await database.hostCounts()
            await database.close()
            for host in blocked {
                let target = host.lowercased()
                let blockedName = target.hasPrefix("www.") ? String(target.dropFirst(4)) : target
                guard !blockedName.isEmpty else { continue }
                let matched = sessionHosts.reduce(0) { partial, entry in
                    let name = entry.key.lowercased()
                    let matches = name == blockedName || name.hasSuffix("." + blockedName)
                    return partial + (matches ? entry.value : 0)
                }
                if matched > 0 {
                    var current = totals[host] ?? BlockedHostUsage()
                    current.images += matched
                    current.sessions += 1
                    totals[host] = current
                    if summary.id == sessionID {
                        matchedInSession.insert(host)
                    }
                }
            }
        }
        usage = totals
        sessionHosts = matchedInSession
    }

    private func addHost() {
        let name = trimmedInput.lowercased()
        guard !name.isEmpty else { return }
        var hosts = CrawlSettings.terms(from: settingsStore.settings.skipHostsText)
        if !hosts.contains(name) {
            hosts.append(name)
            settingsStore.settings.skipHostsText = hosts.joined(separator: ", ")
        }
        inputText = ""
    }

    private func copyHost(_ host: String) {
        UIPasteboard.general.string = host
        let message = "Host copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func unblock(_ host: String) {
        let remaining = CrawlSettings.terms(from: settingsStore.settings.skipHostsText).filter { $0 != host }
        settingsStore.settings.skipHostsText = remaining.joined(separator: ", ")
    }
}
