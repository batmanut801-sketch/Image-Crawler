//
//  SessionHostsView.swift
//  Image Crawler
//
//  Every host that served images in a saved session, ranked by image count.
//

import SwiftUI
import UIKit

enum HostsSort: String, CaseIterable, Identifiable {
    case mostImages = "Most images"
    case largestStorage = "Largest storage"

    var id: String { rawValue }
}

struct SessionHostsView: View {
    private struct HostCount: Identifiable {
        let host: String
        let count: Int
        var bytes: Int = 0
        var pages: Int = 0

        var id: String { host }
    }

    let summary: SessionSummary
    let database: SessionDatabase
    var onOpenHost: ((String) -> Void)? = nil

    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var hosts: [HostCount] = []
    @State private var totalImages = 0
    @State private var isLoading = true
    @State private var copiedNotice: String?
    @State private var sharePayload: SharePayload?
    @State private var searchText = ""
    @State private var sort: HostsSort = .mostImages
    @State private var compareBase: HostCompareBase?
    @State private var pendingComparison: HostCompareRequest?
    @State private var comparison: HostCompareRequest?

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredHosts: [HostCount] {
        let matched: [HostCount]
        if query.isEmpty {
            matched = hosts
        } else {
            matched = hosts.filter { $0.host.lowercased().contains(query) }
        }
        guard sort == .largestStorage else { return matched }
        return matched.sorted { lhs, rhs in
            if lhs.bytes != rhs.bytes { return lhs.bytes > rhs.bytes }
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.host.localizedCaseInsensitiveCompare(rhs.host) == .orderedAscending
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if hosts.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    ScrollView {
                        VStack(spacing: 16) {
                            summaryCard
                            if filteredHosts.isEmpty {
                                noMatchCard
                            } else {
                                hostsCard
                            }
                        }
                        .padding(16)
                    }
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
        .navigationTitle("Hosts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !hosts.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(HostsSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort hosts")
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
                    .accessibilityLabel("Share host list")
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $compareBase, onDismiss: {
            if let pending = pendingComparison {
                pendingComparison = nil
                comparison = pending
            }
        }) { base in
            HostComparePicker(baseHost: base.host, hosts: hosts.map { (host: $0.host, count: $0.count) }) { other in
                pendingComparison = HostCompareRequest(firstHost: base.host, secondHost: other)
                compareBase = nil
            }
        }
        .navigationDestination(item: $comparison) { request in
            HostCompareView(
                summary: summary,
                database: database,
                hosts: hosts.map { (host: $0.host, count: $0.count) },
                firstHost: request.firstHost,
                secondHost: request.secondHost
            )
        }
        .task { await load() }
    }

    private func copySummary() {
        let listed = filteredHosts
        guard !listed.isEmpty else { return }
        let lines = listed.map { item -> String in
            let imageLabel = item.count == 1 ? "1 image" : "\(item.count) images"
            return "\(item.host) · \(imageLabel) · \(byteText(item.bytes))"
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        let message = listed.count == 1 ? "Copied 1 host" : "Copied \(listed.count) hosts"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func shareHosts() {
        guard !hosts.isEmpty else { return }
        var lines: [String] = [
            "Image Crawler — hosts for \(summary.name.isEmpty ? "Untitled" : summary.name)",
            ""
        ]
        for item in hosts {
            lines.append("\(item.host)\t\(item.count) \(item.count == 1 ? "image" : "images")\t\(percentText(item.count))")
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("crawl-hosts.txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private var summaryCard: some View {
        HStack(spacing: 0) {
            statColumn(title: hosts.count == 1 ? "Host" : "Hosts", value: "\(hosts.count)")
            columnDivider
            statColumn(title: totalImages == 1 ? "Image" : "Images", value: "\(totalImages)")
        }
        .padding(16)
        .background(cardBackground)
    }

    private func statColumn(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var columnDivider: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(width: 1, height: 36)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Filter hosts", text: $searchText)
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
            Text("No host matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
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
        .background(cardBackground)
    }

    private var hostsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Image hosts")
                .font(.headline)
            let shown = filteredHosts
            let maxCount = shown.map { barValue(for: $0) }.max() ?? 1
            ForEach(shown) { item in
                hostRow(item, maxCount: maxCount)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    @ViewBuilder
    private func hostRow(_ item: HostCount, maxCount: Int) -> some View {
        let blocked = isBlocked(item.host)
        let row = HostBarRow(
            host: item.host,
            count: barValue(for: item),
            maxCount: max(maxCount, 1),
            valueText: "\(item.count) · \(percentText(item.count)) · \(byteText(item.bytes)) · \(item.pages) \(item.pages == 1 ? "page" : "pages")",
            isBlocked: blocked
        )
        if let onOpenHost {
            Button {
                onOpenHost(item.host)
            } label: {
                HStack(spacing: 8) {
                    row
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(blocked ? "Show images from \(item.host), Blocked" : "Show images from \(item.host)")
            .accessibilityHint("Opens this session's images filtered to this host")
            .contextMenu {
                Button {
                    copyHost(item.host)
                } label: {
                    Label("Copy host", systemImage: "doc.on.doc")
                }
                Button {
                    compareBase = HostCompareBase(host: item.host)
                } label: {
                    Label("Compare hosts with…", systemImage: "square.split.2x1")
                }
                Button {
                    blockHost(item.host)
                } label: {
                    Label("Block host", systemImage: "hand.raised.slash")
                }
                if blocked {
                    Button {
                        unblockHost(item.host)
                    } label: {
                        Label("Unblock host", systemImage: "hand.raised.slash.fill")
                    }
                }
            }
        } else {
            row
                .contentShape(Rectangle())
                .accessibilityLabel(blocked ? "\(item.host), Blocked" : item.host)
                .contextMenu {
                    Button {
                        copyHost(item.host)
                    } label: {
                        Label("Copy host", systemImage: "doc.on.doc")
                    }
                    Button {
                        compareBase = HostCompareBase(host: item.host)
                    } label: {
                        Label("Compare hosts with…", systemImage: "square.split.2x1")
                    }
                    Button {
                        blockHost(item.host)
                    } label: {
                        Label("Block host", systemImage: "hand.raised.slash")
                    }
                    if blocked {
                        Button {
                            unblockHost(item.host)
                        } label: {
                            Label("Unblock host", systemImage: "hand.raised.slash.fill")
                        }
                    }
                }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No hosts yet", systemImage: "globe")
        } description: {
            Text("This session has no images, so no hosts have served any yet.")
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
    }

    private func percentText(_ count: Int) -> String {
        guard totalImages > 0 else { return "0%" }
        let percent = Int((Double(count) / Double(totalImages) * 100).rounded())
        if percent == 0 && count > 0 { return "<1%" }
        return "\(percent)%"
    }

    private func barValue(for item: HostCount) -> Int {
        switch sort {
        case .mostImages:
            return item.count
        case .largestStorage:
            return item.bytes
        }
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    private func copyHost(_ host: String) {
        guard !host.isEmpty else { return }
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

    private func isBlocked(_ host: String) -> Bool {
        let name = host.lowercased()
        for entry in settingsStore.settings.skipHosts {
            let blocked = entry.hasPrefix("www.") ? String(entry.dropFirst(4)) : entry
            if !blocked.isEmpty && (name == blocked || name.hasSuffix("." + blocked)) {
                return true
            }
        }
        return false
    }

    private func unblockHost(_ host: String) {
        let name = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return }
        let remaining = CrawlSettings.terms(from: settingsStore.settings.skipHostsText).filter { entry in
            let blocked = entry.hasPrefix("www.") ? String(entry.dropFirst(4)) : entry
            return !(blocked.isEmpty || name == blocked || name.hasSuffix("." + blocked))
        }
        settingsStore.settings.skipHostsText = remaining.joined(separator: ", ")
        let message = "\(name) unblocked"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func blockHost(_ host: String) {
        let name = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return }
        var hosts = CrawlSettings.terms(from: settingsStore.settings.skipHostsText)
        if !hosts.contains(name) {
            hosts.append(name)
            settingsStore.settings.skipHostsText = hosts.joined(separator: ", ")
        }
        let message = "\(name) blocked"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func load() async {
        let counts = await database.hostCounts()
        let storage = await database.hostStorageBytes()
        let pageCounts = await database.hostPageCounts()
        hosts = counts
            .map { HostCount(host: $0.key, count: $0.value, bytes: storage[$0.key] ?? 0, pages: pageCounts[$0.key] ?? 0) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.host.localizedCaseInsensitiveCompare(rhs.host) == .orderedAscending
            }
        totalImages = counts.values.reduce(0, +)
        isLoading = false
    }
}
