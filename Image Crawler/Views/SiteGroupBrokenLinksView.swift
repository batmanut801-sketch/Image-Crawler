//
//  SiteGroupBrokenLinksView.swift
//  Image Crawler
//
//  Asks the network whether each address of a site group still responds and
//  lists the ones that fail with the status or error.
//

import SwiftUI

struct SiteGroupBrokenLinksView: View {
    let groupName: String
    let addresses: [String]

    @Environment(\.dismiss) private var dismiss

    private struct BrokenAddress: Identifiable {
        let address: String
        let reason: String

        var id: String { address }
    }

    @State private var failed: [BrokenAddress] = []
    @State private var checkedCount = 0
    @State private var isLoading = true
    @State private var isChecking = false
    @State private var shareFile: SharePayload?
    @State private var copiedNotice: String?
    @State private var browserTarget: BrowserTarget?
    @State private var searchText = ""

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredFailed: [BrokenAddress] {
        guard !query.isEmpty else { return failed }
        return failed.filter {
            $0.address.lowercased().contains(query)
                || $0.reason.lowercased().contains(query)
        }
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
                        if failed.isEmpty {
                            emptyState
                        } else if filteredFailed.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                        } else {
                            List {
                                ForEach(filteredFailed) { item in
                                    row(item)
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
                    Button {
                        exportCSV()
                    } label: {
                        Image(systemName: "tablecells")
                    }
                    .disabled(filteredFailed.isEmpty || isLoading)
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copySummary()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .disabled(filteredFailed.isEmpty || isLoading)
                    .accessibilityLabel("Copy summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareBrokenAddresses()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(filteredFailed.isEmpty || isLoading)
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
            headerStat(title: "Failed", value: "\(failed.count)", color: failed.isEmpty ? .primary : .orange)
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
                 ? "The 1 address in “\(groupName)” answered when checked."
                 : "All \(checkedCount) addresses in “\(groupName)” answered when checked.")
        }
    }

    private func row(_ item: BrokenAddress) -> some View {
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
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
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
            Button {
                saveForLater(item.address)
            } label: {
                Label("Save for later", systemImage: "clock")
            }
        }
    }

    private func saveForLater(_ address: String) {
        guard CrawlLaterStore.shared.add(address) else {
            showNotice("The address could not be saved")
            return
        }
        showNotice("Added to Crawl later")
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

    private func openInBrowser(_ address: String) {
        guard let url = URL(string: address) else { return }
        browserTarget = BrowserTarget(url: url)
    }

    private func copyAddress(_ address: String) {
        guard !address.isEmpty else { return }
        UIPasteboard.general.string = address
        let message = "Address copied"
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
        for item in filteredFailed {
            if !item.reason.isEmpty {
                lines.append(item.reason)
            }
            lines.append(item.address)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private func copySummary() {
        guard !filteredFailed.isEmpty else { return }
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
        guard !filteredFailed.isEmpty else { return }
        var lines: [[String]] = [["Group", "Status", "Address"]]
        for item in filteredFailed {
            lines.append([groupName, item.reason, item.address])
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
        guard !filteredFailed.isEmpty else { return }
        var lines: [String] = []
        for item in filteredFailed {
            let comment = [groupName, item.reason].filter { !$0.isEmpty }.joined(separator: " · ")
            lines.append("# \(comment)")
            lines.append(item.address)
            lines.append("")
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
        failed = []
        let targets = addresses.filter { address in
            guard let scheme = URL(string: address)?.scheme?.lowercased() else { return false }
            return scheme == "http" || scheme == "https"
        }
        checkedCount = targets.count
        guard !targets.isEmpty else {
            failed = []
            isLoading = false
            isChecking = false
            return
        }
        let session = ImageLinkChecker.makeSession()
        let limiter = AsyncLimiter(limit: 6)
        var failures: [BrokenAddress] = []
        await withTaskGroup(of: BrokenAddress?.self) { group in
            for address in targets {
                group.addTask {
                    await limiter.acquire()
                    let reason = await ImageLinkChecker.check(urlString: address, session: session)
                    await limiter.release()
                    if let reason {
                        return BrokenAddress(address: address, reason: reason)
                    }
                    return nil
                }
            }
            for await result in group {
                if let result {
                    failures.append(result)
                }
            }
        }
        session.finishTasksAndInvalidate()
        let order = Dictionary(uniqueKeysWithValues: targets.enumerated().map { ($1, $0) })
        failed = failures.sorted { (order[$0.address] ?? 0) < (order[$1.address] ?? 0) }
        isLoading = false
        isChecking = false
    }
}
