//
//  SiteGroupsBrokenLinksView.swift
//  Image Crawler
//
//  Asks the network whether the addresses of every listed site group still
//  respond and lists the ones that fail, grouped by group name.
//

import SwiftUI

struct SiteGroupAddressSet: Identifiable {
    let id: String
    let name: String
    let addresses: [String]
}

struct SiteGroupsBrokenLinksView: View {
    let groups: [SiteGroupAddressSet]

    @Environment(\.dismiss) private var dismiss

    private struct BrokenAddress: Identifiable {
        let address: String
        let reason: String

        var id: String { address }
    }

    private struct GroupFailures: Identifiable {
        let id: String
        let name: String
        let failures: [BrokenAddress]
    }

    private enum GroupSort: String, CaseIterable, Identifiable {
        case mostFailed = "Most failed"
        case nameAZ = "Name A to Z"

        var id: String { rawValue }
    }

    @State private var failedGroups: [GroupFailures] = []
    @State private var checkedCount = 0
    @State private var isLoading = true
    @State private var isChecking = false
    @State private var shareFile: SharePayload?
    @State private var copiedNotice: String?
    @State private var browserTarget: BrowserTarget?
    @State private var sort: GroupSort = .mostFailed
    @State private var searchText = ""

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredGroups: [GroupFailures] {
        guard !query.isEmpty else { return failedGroups }
        return failedGroups.compactMap { group in
            if group.name.lowercased().contains(query) {
                return group
            }
            let matches = group.failures.filter {
                $0.address.lowercased().contains(query)
                    || $0.reason.lowercased().contains(query)
            }
            guard !matches.isEmpty else { return nil }
            return GroupFailures(id: group.id, name: group.name, failures: matches)
        }
    }

    private var listedGroups: [GroupFailures] {
        let matched = filteredGroups
        switch sort {
        case .mostFailed:
            return matched.enumerated().sorted { lhs, rhs in
                if lhs.element.failures.count != rhs.element.failures.count {
                    return lhs.element.failures.count > rhs.element.failures.count
                }
                return lhs.offset < rhs.offset
            }.map(\.element)
        case .nameAZ:
            return matched.enumerated().sorted { lhs, rhs in
                let order = lhs.element.name.localizedCaseInsensitiveCompare(rhs.element.name)
                if order != .orderedSame { return order == .orderedAscending }
                return lhs.offset < rhs.offset
            }.map(\.element)
        }
    }

    private var failedCount: Int {
        failedGroups.reduce(0) { $0 + $1.failures.count }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Checking addresses…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    VStack(spacing: 0) {
                        headerCard
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .padding(.bottom, 8)
                        if failedGroups.isEmpty {
                            emptyState
                        } else if filteredGroups.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                        } else {
                            ScrollView {
                                VStack(spacing: 12) {
                                    ForEach(listedGroups) { group in
                                        groupCard(group)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.bottom, 16)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Broken addresses")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search broken addresses")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(GroupSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .disabled(failedGroups.isEmpty || isLoading)
                    .accessibilityLabel("Sort groups")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        saveAllForLater()
                    } label: {
                        Image(systemName: "clock")
                    }
                    .disabled(listedGroups.isEmpty || isLoading)
                    .accessibilityLabel("Save all addresses for later")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportCSV()
                    } label: {
                        Image(systemName: "tablecells")
                    }
                    .disabled(listedGroups.isEmpty || isLoading)
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copySummary()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .disabled(listedGroups.isEmpty || isLoading)
                    .accessibilityLabel("Copy summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareBrokenAddresses()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(listedGroups.isEmpty || isLoading)
                    .accessibilityLabel("Share broken addresses")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await checkAddresses() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading || isChecking)
                    .accessibilityLabel("Check again")
                }
            }
            .sheet(item: $shareFile) { payload in
                ActivityView(items: payload.urls)
            }
            .sheet(item: $browserTarget) { target in
                InAppBrowserView(url: target.url)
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
            .task {
                await checkAddresses()
            }
        }
    }

    private var headerCard: some View {
        HStack(spacing: 16) {
            headerStat(title: "Addresses checked", value: "\(checkedCount)", color: .primary)
            Divider()
                .frame(height: 34)
            headerStat(title: "Failed", value: "\(failedCount)", color: failedGroups.isEmpty ? .primary : .orange)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func headerStat(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Every address still responds", systemImage: "checkmark.circle")
        } description: {
            Text(checkedCount == 1
                 ? "The 1 address in the listed groups answered when checked."
                 : "All \(checkedCount) addresses in the listed groups answered when checked.")
        }
    }

    private func groupCard(_ group: GroupFailures) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(group.name)
                    .font(.headline)
                Spacer(minLength: 8)
                Text("\(group.failures.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.15), in: Capsule())
            }
            ForEach(Array(group.failures.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider()
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.address)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Text(item.reason)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
                .contextMenu {
                    Button {
                        copyAddress(item.address)
                    } label: {
                        Label("Copy address", systemImage: "doc.on.doc")
                    }
                    Button {
                        openInBrowser(item.address)
                    } label: {
                        Label("Open address", systemImage: "globe")
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .contextMenu {
            Button {
                copyGroupSummary(group)
            } label: {
                Label("Copy summary", systemImage: "doc.on.doc")
            }
            Button {
                saveGroupForLater(group)
            } label: {
                Label("Save for later", systemImage: "clock")
            }
        }
    }

    private func copyGroupSummary(_ group: GroupFailures) {
        guard !group.failures.isEmpty else { return }
        var lines: [String] = []
        for item in group.failures {
            if !item.reason.isEmpty {
                lines.append(item.reason)
            }
            lines.append(item.address)
            lines.append("")
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        showNotice("Broken addresses copied")
    }

    private func saveGroupForLater(_ group: GroupFailures) {
        guard !group.failures.isEmpty else { return }
        var added = 0
        for item in group.failures where CrawlLaterStore.shared.add(item.address) {
            added += 1
        }
        showNotice("Added \(added) \(added == 1 ? "address" : "addresses") to Crawl later")
    }

    private func saveAllForLater() {
        let listed = listedGroups
        guard !listed.isEmpty else { return }
        var added = 0
        for group in listed {
            for item in group.failures where CrawlLaterStore.shared.add(item.address) {
                added += 1
            }
        }
        showNotice("Added \(added) \(added == 1 ? "address" : "addresses") to Crawl later")
    }

    private func openInBrowser(_ address: String) {
        guard let url = URL(string: address) else { return }
        browserTarget = BrowserTarget(url: url)
    }

    private func copyAddress(_ address: String) {
        guard !address.isEmpty else { return }
        UIPasteboard.general.string = address
        showNotice("Address copied")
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

    private func summaryText() -> String {
        var lines: [String] = []
        for group in listedGroups {
            lines.append(group.name)
            for item in group.failures {
                if !item.reason.isEmpty {
                    lines.append(item.reason)
                }
                lines.append(item.address)
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private func copySummary() {
        guard !listedGroups.isEmpty else { return }
        UIPasteboard.general.string = summaryText()
        let message = "Broken addresses copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func exportCSV() {
        guard !listedGroups.isEmpty else { return }
        var lines: [[String]] = [["Group", "Status", "Address"]]
        for group in listedGroups {
            for item in group.failures {
                lines.append([group.name, item.reason, item.address])
            }
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("broken-addresses.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func shareBrokenAddresses() {
        guard !listedGroups.isEmpty else { return }
        var lines: [String] = []
        for group in listedGroups {
            for item in group.failures {
                let comment = [group.name, item.reason].filter { !$0.isEmpty }.joined(separator: " · ")
                lines.append("# \(comment)")
                lines.append(item.address)
                lines.append("")
            }
        }
        let text = lines.joined(separator: "\n")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("broken-addresses.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    @MainActor
    private func checkAddresses() async {
        guard !isChecking else { return }
        isChecking = true
        isLoading = true
        failedGroups = []
        var targets: [(groupID: String, name: String, address: String)] = []
        for group in groups {
            for address in group.addresses {
                guard let scheme = URL(string: address)?.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" else { continue }
                targets.append((groupID: group.id, name: group.name, address: address))
            }
        }
        checkedCount = targets.count
        guard !targets.isEmpty else {
            failedGroups = []
            isLoading = false
            isChecking = false
            return
        }
        let session = ImageLinkChecker.makeSession()
        let limiter = AsyncLimiter(limit: 6)
        var failures: [(index: Int, address: String, reason: String)] = []
        await withTaskGroup(of: (Int, String, String)?.self) { group in
            for (index, target) in targets.enumerated() {
                group.addTask {
                    await limiter.acquire()
                    let reason = await ImageLinkChecker.check(urlString: target.address, session: session)
                    await limiter.release()
                    if let reason {
                        return (index, target.address, reason)
                    }
                    return nil
                }
            }
            for await result in group {
                if let result {
                    failures.append((index: result.0, address: result.1, reason: result.2))
                }
            }
        }
        session.finishTasksAndInvalidate()
        var buckets: [String: [BrokenAddress]] = [:]
        for failure in failures {
            let target = targets[failure.index]
            buckets[target.groupID, default: []].append(BrokenAddress(address: failure.address, reason: failure.reason))
        }
        var ordered: [GroupFailures] = []
        for group in groups {
            guard let bucket = buckets[group.id], !bucket.isEmpty else { continue }
            ordered.append(GroupFailures(id: group.id, name: group.name, failures: bucket))
        }
        failedGroups = ordered
        isLoading = false
        isChecking = false
    }
}
