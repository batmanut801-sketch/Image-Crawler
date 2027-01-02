//
//  CrawlLaterView.swift
//  Image Crawler
//
//  Start addresses saved to crawl later, newest first.
//

import SwiftUI
import UIKit

enum CrawlLaterSort: String, CaseIterable, Identifiable {
    case newest = "Newest first"
    case host = "Host A–Z"

    var id: String { rawValue }
}

struct CrawlLaterView: View {
    private struct CrawlTarget: Identifiable {
        let id = UUID()
        let address: String
    }

    @ObservedObject private var store = CrawlLaterStore.shared
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.appAccentColor) private var accent
    @State private var inputText = ""
    @State private var sort: CrawlLaterSort = .newest
    @State private var pinnedOnly = false
    @State private var selectedHost: String?
    @State private var target: CrawlTarget?
    @State private var copiedNotice: String?
    @State private var sharePayload: SharePayload?
    @State private var browserTarget: BrowserTarget?
    @State private var showClearConfirmation = false
    @State private var searchText = ""

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var displayedAddresses: [String] {
        let ordered: [String]
        if sort == .host {
            ordered = store.addresses.sorted { lhs, rhs in
                let lhsHost = host(of: lhs).lowercased()
                let rhsHost = host(of: rhs).lowercased()
                if lhsHost != rhsHost {
                    return lhsHost.localizedCaseInsensitiveCompare(rhsHost) == .orderedAscending
                }
                return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
            }
        } else {
            ordered = store.addresses
        }
        return ordered.filter { store.isPinned($0) } + ordered.filter { !store.isPinned($0) }
    }

    private var availableHosts: [String] {
        Array(Set(store.addresses.map { host(of: $0) }))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var activeHost: String? {
        guard let selectedHost, availableHosts.contains(selectedHost) else { return nil }
        return selectedHost
    }

    private var hostSelection: Binding<String?> {
        Binding(
            get: { activeHost },
            set: { selectedHost = $0 }
        )
    }

    private var filteredAddresses: [String] {
        var base = pinnedOnly ? displayedAddresses.filter { store.isPinned($0) } : displayedAddresses
        if let hostFilter = activeHost {
            base = base.filter { host(of: $0) == hostFilter }
        }
        guard !query.isEmpty else { return base }
        return base.filter { address in
            address.lowercased().contains(query) || host(of: address).lowercased().contains(query)
        }
    }

    private var isListNarrowed: Bool {
        pinnedOnly || activeHost != nil || !query.isEmpty
    }

    private var crawlAllAddresses: [String] {
        isListNarrowed ? filteredAddresses : store.addresses
    }

    private var crawlAllTitle: String {
        guard isListNarrowed else { return "Crawl all" }
        let count = crawlAllAddresses.count
        return count == 1 ? "Crawl 1 shown address" : "Crawl \(count) shown addresses"
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 0) {
                inputField
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                if !store.addresses.isEmpty {
                    Button {
                        let targets = crawlAllAddresses
                        guard !targets.isEmpty else { return }
                        target = CrawlTarget(address: targets.joined(separator: "\n"))
                    } label: {
                        Label(crawlAllTitle, systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(crawlAllAddresses.isEmpty)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
                if store.addresses.isEmpty {
                    emptyState
                } else {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    if pinnedOnly || activeHost != nil {
                        filterChipRow
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }
                    if filteredAddresses.isEmpty {
                        noMatchCard
                            .padding(.horizontal, 16)
                        Spacer(minLength: 0)
                    } else {
                        List {
                            ForEach(filteredAddresses, id: \.self) { address in
                                row(address)
                                    .listRowBackground(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(Color(.secondarySystemGroupedBackground))
                                    )
                                    .listRowSeparator(.hidden)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            store.remove(address)
                                        } label: {
                                            Label("Remove", systemImage: "trash")
                                        }
                                    }
                                    .contextMenu {
                                        Button {
                                            copyAddress(address)
                                        } label: {
                                            Label("Copy address", systemImage: "doc.on.doc")
                                        }
                                        Button {
                                            openInBrowser(address)
                                        } label: {
                                            Label("Open address", systemImage: "globe")
                                        }
                                        Button {
                                            store.setPinned(address, pinned: !store.isPinned(address))
                                        } label: {
                                            Label(
                                                store.isPinned(address) ? "Unpin address" : "Pin address",
                                                systemImage: store.isPinned(address) ? "pin.slash" : "pin"
                                            )
                                        }
                                        if isBlocked(address) {
                                            Button {
                                                unblockHost(host(of: address))
                                            } label: {
                                                Label("Unblock host", systemImage: "hand.raised.slash.fill")
                                            }
                                        } else {
                                            Button {
                                                blockHost(host(of: address))
                                            } label: {
                                                Label("Block host", systemImage: "hand.raised.fill")
                                            }
                                        }
                                    }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .listRowSpacing(10)
                    }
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
        .navigationTitle("Crawl later")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.addresses.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Filter", selection: $pinnedOnly) {
                            Text("All addresses").tag(false)
                            Text("Pinned only").tag(true)
                        }
                        Picker("Host", selection: hostSelection) {
                            Text("All hosts").tag(String?.none)
                            ForEach(availableHosts, id: \.self) { name in
                                Text(name).tag(String?.some(name))
                            }
                        }
                    } label: {
                        Image(systemName: (pinnedOnly || activeHost != nil) ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filter addresses")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copySummary()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .disabled(filteredAddresses.isEmpty)
                    .accessibilityLabel("Copy summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportCSV()
                    } label: {
                        Image(systemName: "tablecells")
                    }
                    .disabled(filteredAddresses.isEmpty)
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareAddresses()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(filteredAddresses.isEmpty)
                    .accessibilityLabel("Share addresses")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        savePreset()
                    } label: {
                        Image(systemName: "bookmark")
                    }
                    .disabled(filteredAddresses.isEmpty)
                    .accessibilityLabel("Save as preset")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(CrawlLaterSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort addresses")
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $target) { item in
            NewCrawlView(initialAddress: item.address)
        }
        .sheet(item: $browserTarget) { browser in
            InAppBrowserView(url: browser.url)
        }
        .confirmationDialog(
            clearConfirmationTitle,
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear all", role: .destructive) {
                store.removeAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(clearConfirmationMessage)
        }
    }

    private var clearConfirmationTitle: String {
        "Clear all saved addresses?"
    }

    private var clearConfirmationMessage: String {
        let count = store.addresses.count
        return count == 1
            ? "This removes 1 saved address from Crawl later."
            : "This removes \(count) saved addresses from Crawl later."
    }

    private func shareAddresses() {
        let listed = filteredAddresses
        guard !listed.isEmpty else { return }
        var grouped: [String: [String]] = [:]
        for address in listed {
            grouped[host(of: address), default: []].append(address)
        }
        var lines: [String] = ["Image Crawler — crawl later", ""]
        for hostName in grouped.keys.sorted(by: { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }) {
            lines.append("[\(hostName)]")
            lines.append(contentsOf: grouped[hostName] ?? [])
            lines.append("")
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("crawl-later-list.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func savePreset() {
        let listed = filteredAddresses
        guard !listed.isEmpty else { return }
        let hosts = Set(listed.map { host(of: $0) })
        let name: String
        if hosts.count == 1, let shared = hosts.first, !shared.isEmpty {
            name = shared
        } else if listed.count == 1 {
            name = "Crawl later (1 address)"
        } else {
            name = "Crawl later (\(listed.count) addresses)"
        }
        PresetStore.shared.add(name: name, settings: CrawlSettings(), addresses: listed)
        showNotice("Saved preset “\(name)”")
    }

    private func exportCSV() {
        let listed = filteredAddresses
        guard !listed.isEmpty else { return }
        var rows: [[String]] = [["Address", "Pinned"]]
        for address in listed {
            rows.append([address, store.isPinned(address) ? "Yes" : "No"])
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("crawl-later.csv")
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

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search addresses", text: $searchText)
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

    private var filterChipRow: some View {
        HStack(spacing: 8) {
            if pinnedOnly {
                Button {
                    pinnedOnly = false
                } label: {
                    filterChipLabel(icon: "line.3.horizontal.decrease.circle.fill", title: "Pinned only")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove Pinned only filter")
            }
            if let hostFilter = activeHost {
                Button {
                    selectedHost = nil
                } label: {
                    filterChipLabel(icon: "globe", title: hostFilter)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove host filter")
            }
            Spacer(minLength: 0)
        }
    }

    private func filterChipLabel(icon: String, title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2)
            Text(title)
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

    private var noMatchText: String {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return "No address matches “\(trimmed)”."
        }
        if pinnedOnly, let hostFilter = activeHost {
            return "No pinned addresses from \(hostFilter)."
        }
        if let hostFilter = activeHost {
            return "No saved addresses from \(hostFilter)."
        }
        if pinnedOnly {
            return "No pinned addresses yet. Pin an address from its context menu to keep it at the top."
        }
        return "No addresses to show."
    }

    private var noMatchCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(noMatchText)
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if !searchText.isEmpty {
                    Button("Clear search") {
                        searchText = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if activeHost != nil {
                    Button("Show all hosts") {
                        selectedHost = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if pinnedOnly {
                    Button("Show all addresses") {
                        pinnedOnly = false
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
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

    private var inputField: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("https://example.com", text: $inputText)
                    .font(.subheadline)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        addAddress()
                    }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Button("Add") {
                addAddress()
            }
            .buttonStyle(.borderedProminent)
            .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            Image(systemName: "bookmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Nothing saved yet")
                .font(.headline)
            Text("Add an address above to keep it here until you want to crawl it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }

    private func row(_ address: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if store.isPinned(address) {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Pinned")
                    }
                    if isBlocked(address) {
                        Image(systemName: "shield")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Blocked")
                    }
                    Text(address)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Text(host(of: address))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Crawl") {
                target = CrawlTarget(address: address)
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }

    private func host(of address: String) -> String {
        guard let host = URL(string: address)?.host, !host.isEmpty else { return address }
        return host
    }

    private func isBlocked(_ address: String) -> Bool {
        let name = host(of: address).lowercased()
        for entry in settingsStore.settings.skipHosts {
            let blocked = entry.hasPrefix("www.") ? String(entry.dropFirst(4)) : entry
            if !blocked.isEmpty && (name == blocked || name.hasSuffix("." + blocked)) {
                return true
            }
        }
        return false
    }

    private func addAddress() {
        guard store.add(inputText) else { return }
        inputText = ""
    }

    private func copySummary() {
        let listed = filteredAddresses
        guard !listed.isEmpty else { return }
        UIPasteboard.general.string = listed.joined(separator: "\n")
        showNotice(listed.count == 1 ? "Copied 1 address" : "Copied \(listed.count) addresses")
    }

    private func copyAddress(_ address: String) {
        guard !address.isEmpty else { return }
        UIPasteboard.general.string = address
        showNotice("Address copied")
    }

    private func openInBrowser(_ address: String) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil else { return }
        browserTarget = BrowserTarget(url: url)
    }

    private func blockHost(_ host: String) {
        let name = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return }
        var hosts = CrawlSettings.terms(from: settingsStore.settings.skipHostsText)
        if !hosts.contains(name) {
            hosts.append(name)
            settingsStore.settings.skipHostsText = hosts.joined(separator: ", ")
        }
        showNotice("\(name) blocked")
    }

    private func unblockHost(_ host: String) {
        let name = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return }
        let remaining = CrawlSettings.terms(from: settingsStore.settings.skipHostsText).filter { entry in
            let blocked = entry.hasPrefix("www.") ? String(entry.dropFirst(4)) : entry
            return !(blocked.isEmpty || name == blocked || name.hasSuffix("." + blocked))
        }
        settingsStore.settings.skipHostsText = remaining.joined(separator: ", ")
        showNotice("\(name) unblocked")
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
}
