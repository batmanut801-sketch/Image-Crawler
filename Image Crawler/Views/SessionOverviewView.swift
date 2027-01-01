//
//  SessionOverviewView.swift
//  Image Crawler
//

import SwiftUI
import UIKit

struct SessionOverviewView: View {
    let summary: SessionSummary
    let database: SessionDatabase
    var onOpenTag: ((String) -> Void)? = nil

    @Environment(\.appAccentColor) private var accent
    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var stats: SessionStats?
    @State private var topPages: [PageRecord] = []
    @State private var largestImage: ImageRecord?
    @State private var largestDeletedImage: DeletedImageRecord?
    @State private var topTags: [SessionTagCount] = []
    @State private var favouriteCount = 0
    @State private var deletedCount = 0
    @State private var deletedBytes = 0
    @State private var confirmingRestoreAllDeleted = false
    @State private var confirmingClearDeleted = false
    @State private var isRestoringAllDeleted = false
    @State private var viewerRequest: ViewerRequest?
    @State private var previewDeletedTarget: DeletedImageRecord?
    @State private var isLoading = true
    @State private var shareFile: SharePayload?
    @State private var copiedNotice: String?
    @State private var isExportingReport = false
    @State private var reportError: String?
    @State private var note = ""
    @State private var durationText: String?
    @State private var crawlSpeedText: String?
    @State private var blockedOnlyHosts = false

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if let stats {
                ScrollView {
                    VStack(spacing: 16) {
                        if !note.isEmpty {
                            noteCard
                        }
                        summaryCard(stats)
                        statusCard(stats)
                        depthCard(stats)
                        hostsCard(stats)
                        topPagesCard
                        formatCard(stats)
                        topTagsCard
                        largestCard
                        largestDeletedCard
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView("No data", systemImage: "chart.bar", description: Text("This session has no statistics yet."))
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
        .navigationTitle("Overview")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if stats != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportSummary()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            exportReport()
                        } label: {
                            Label("Export PDF report", systemImage: "doc.richtext")
                        }
                        .disabled(isExportingReport)
                        Button {
                            copySummary()
                        } label: {
                            Label("Copy summary", systemImage: "doc.on.doc")
                        }
                        if !note.isEmpty {
                            Button {
                                copyNote()
                            } label: {
                                Label("Copy note", systemImage: "note.text")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More actions")
                }
            }
        }
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
        .alert("Session report", isPresented: Binding(
            get: { reportError != nil },
            set: { isOn in
                if !isOn { reportError = nil }
            }
        )) {
            Button("OK", role: .cancel) {
                reportError = nil
            }
        } message: {
            Text(reportError ?? "")
        }
        .sheet(item: $viewerRequest) { request in
            ImageViewer(records: request.records, initialID: request.initialID, database: request.database)
        }
        .fullScreenCover(item: $previewDeletedTarget) { record in
            DeletedImagePreview(record: record, database: database)
        }
        .confirmationDialog(
            "Restore all deleted images?",
            isPresented: $confirmingRestoreAllDeleted,
            titleVisibility: .visible
        ) {
            Button("Restore all") {
                restoreAllDeleted()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(restoreAllDeletedMessage)
        }
        .confirmationDialog(
            "Clear deleted images?",
            isPresented: $confirmingClearDeleted,
            titleVisibility: .visible
        ) {
            Button("Clear deleted", role: .destructive) {
                clearDeleted()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(clearDeletedMessage)
        }
        .task { await load() }
    }

    private var restoreAllDeletedMessage: String {
        let count = deletedCount
        return count == 1
            ? "Restores 1 image back into this session's gallery."
            : "Restores \(count) images back into this session's gallery."
    }

    private func restoreAllDeleted() {
        guard !isRestoringAllDeleted else { return }
        isRestoringAllDeleted = true
        Task { @MainActor in
            let deletedIDs = await database.deletedImages().map { $0.id }
            for id in deletedIDs {
                await database.restoreDeletedImage(id: id)
            }
            await load()
            isRestoringAllDeleted = false
            guard !deletedIDs.isEmpty else { return }
            let message = "Restored \(deletedIDs.count) \(deletedIDs.count == 1 ? "image" : "images")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private var clearDeletedMessage: String {
        let count = deletedCount
        return count == 1
            ? "Removes 1 image from this session's deleted list for good. It cannot be restored afterwards."
            : "Removes \(count) images from this session's deleted list for good. They cannot be restored afterwards."
    }

    private func clearDeleted() {
        guard !isRestoringAllDeleted else { return }
        isRestoringAllDeleted = true
        Task { @MainActor in
            let count = await database.deletedImages().count
            await database.clearDeletedImages()
            await load()
            isRestoringAllDeleted = false
            guard count > 0 else { return }
            let message = "Removed \(count) \(count == 1 ? "image" : "images")"
            copiedNotice = message
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if copiedNotice == message {
                    copiedNotice = nil
                }
            }
        }
    }

    private func exportSummary() {
        guard let stats else { return }
        let cleanedName = summary.name
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let fileName = cleanedName.isEmpty ? "crawl-summary.txt" : "crawl-summary-\(cleanedName).txt"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try summaryText(stats).write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    private func exportReport() {
        guard let stats, !isExportingReport else { return }
        let report = SessionReportData(
            name: summary.name,
            note: note,
            date: summary.createdAt,
            stats: stats
        )
        isExportingReport = true
        reportError = nil
        Task { @MainActor in
            do {
                let pdfURL = try await SessionReportExporter.export(report: report)
                isExportingReport = false
                shareFile = SharePayload(urls: [pdfURL])
            } catch {
                isExportingReport = false
                reportError = error.localizedDescription
            }
        }
    }

    private func copyNote() {
        guard !note.isEmpty else { return }
        UIPasteboard.general.string = note
        showNotice("Note copied")
    }

    private func copySummary() {
        guard let stats else { return }
        UIPasteboard.general.string = summaryText(stats)
        let message = "Summary copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func summaryText(_ stats: SessionStats) -> String {
        SessionOverviewView.overviewSummaryText(
            summary: summary,
            stats: stats,
            deletedCount: deletedCount,
            deletedBytes: deletedBytes,
            topPages: topPages,
            note: note
        )
    }

    static func overviewSummaryText(summary: SessionSummary, stats: SessionStats, deletedCount: Int, deletedBytes: Int, topPages: [PageRecord], note: String) -> String {
        var lines: [String] = []
        lines.append("Image Crawler — \(summary.name)")
        if !summary.startURL.isEmpty {
            lines.append("Start: \(summary.startURL)")
        }
        lines.append("Crawled: \(summary.createdAt.formatted(date: .abbreviated, time: .shortened))")
        lines.append("")

        lines.append("Totals")
        lines.append("Images: \(stats.imageCount)")
        lines.append("Storage: \(summaryByteText(stats.totalBytes))")
        lines.append("Pages: \(stats.pageCount)")
        if deletedCount > 0 {
            lines.append("Recently deleted: \(deletedCount) · \(summaryByteText(deletedBytes))")
        }
        lines.append("")

        lines.append("Image formats")
        if stats.formatCounts.isEmpty {
            lines.append("(no images downloaded)")
        } else {
            for entry in stats.formatCounts {
                lines.append("\(entry.format): \(entry.imageCount) · \(summaryByteText(entry.bytes))")
            }
        }
        lines.append("")

        lines.append("Page results")
        lines.append("2xx success: \(stats.status2xx)")
        lines.append("3xx redirect: \(stats.status3xx)")
        lines.append("4xx client error: \(stats.status4xx)")
        lines.append("5xx server error: \(stats.status5xx)")
        lines.append("No response: \(stats.statusNone)")
        lines.append("")

        lines.append("By link depth")
        lines.append("Depth\tPages\tImages")
        if stats.depthRows.isEmpty {
            lines.append("(no pages crawled)")
        } else {
            for row in stats.depthRows {
                lines.append("\(row.depth)\t\(row.pageCount)\t\(row.imageCount)")
            }
        }
        lines.append("")

        lines.append("Top image hosts")
        if stats.topHosts.isEmpty {
            lines.append("(no images downloaded)")
        } else {
            for entry in stats.topHosts {
                lines.append("\(entry.host): \(entry.imageCount)")
            }
        }
        lines.append("")

        lines.append("Pages with the most images")
        if topPages.isEmpty {
            lines.append("(no pages with images)")
        } else {
            for page in topPages {
                let label = page.hasTitle ? page.displayTitle : page.url
                lines.append("\(label): \(page.imageCount)")
            }
        }
        if !note.isEmpty {
            lines.append("")
            lines.append("Note")
            lines.append(note)
        }
        return lines.joined(separator: "\n")
    }

    private static func summaryByteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    // MARK: - Cards

    private func summaryCard(_ stats: SessionStats) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                statColumn(title: "Images", value: "\(stats.imageCount)")
                columnDivider
                statColumn(title: "Storage", value: byteText(stats.totalBytes))
                columnDivider
                statColumn(title: "Pages", value: "\(stats.pageCount)")
            }
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "square.on.square")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Duplicates skipped")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("\(stats.duplicatesSkipped)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            if stats.imageCount > 0 {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "ruler")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Average image size")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(byteText(stats.totalBytes / stats.imageCount))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "star")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Favourites")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text("\(favouriteCount)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
            if deletedCount > 0 {
                Divider()
                NavigationLink {
                    RecentlyDeletedView(database: database, onRestored: {
                        Task { await load() }
                    })
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "trash")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Recently deleted")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text("\(deletedCount) · \(byteText(deletedBytes))")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        confirmingRestoreAllDeleted = true
                    } label: {
                        Label("Restore all", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(isRestoringAllDeleted)
                    Button(role: .destructive) {
                        confirmingClearDeleted = true
                    } label: {
                        Label("Clear deleted", systemImage: "trash")
                    }
                    .disabled(isRestoringAllDeleted)
                }
            }
            if let durationText {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Duration")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(durationText)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
            if let crawlSpeedText {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "speedometer")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Crawl speed")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(crawlSpeedText)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private var columnDivider: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(width: 1, height: 36)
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

    private func statusCard(_ stats: SessionStats) -> some View {
        card(title: "Page results") {
            statusRow(label: "2xx success", count: stats.status2xx, color: Color.green)
            statusRow(label: "3xx redirect", count: stats.status3xx, color: Color.blue)
            statusRow(label: "4xx client error", count: stats.status4xx, color: Color.orange)
            statusRow(label: "5xx server error", count: stats.status5xx, color: Color.red)
            statusRow(label: "No response", count: stats.statusNone, color: Color.gray)
        }
    }

    private func statusRow(label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.subheadline)
            Spacer()
            Text("\(count)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(count == 0 ? Color.secondary : Color.primary)
        }
    }

    private func depthCard(_ stats: SessionStats) -> some View {
        card(title: "By link depth") {
            HStack {
                Text("Depth")
                    .frame(width: 56, alignment: .leading)
                Spacer()
                Text("Pages")
                    .frame(width: 64, alignment: .trailing)
                Text("Images")
                    .frame(width: 64, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            if stats.depthRows.isEmpty {
                Text("No pages crawled yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(stats.depthRows) { row in
                    HStack {
                        Text("\(row.depth)")
                            .frame(width: 56, alignment: .leading)
                        Spacer()
                        Text("\(row.pageCount)")
                            .frame(width: 64, alignment: .trailing)
                        Text("\(row.imageCount)")
                            .frame(width: 64, alignment: .trailing)
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                }
            }
        }
    }

    private func hostsCard(_ stats: SessionStats) -> some View {
        card(title: "Top image hosts") {
            if stats.topHosts.isEmpty {
                Text("No images downloaded yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                blockedHostsToggle
                let rows = stats.topHosts.filter { !blockedOnlyHosts || isBlocked($0.host) }
                if rows.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No blocked host in the top hosts.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Clear") {
                            blockedOnlyHosts = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else {
                    let maxCount = rows.map { $0.imageCount }.max() ?? 1
                    ForEach(rows) { entry in
                        let blocked = isBlocked(entry.host)
                        NavigationLink {
                            SessionHostsView(summary: summary, database: database)
                        } label: {
                            HStack(spacing: 8) {
                                HostBarRow(
                                    host: entry.host,
                                    count: entry.imageCount,
                                    maxCount: maxCount,
                                    isBlocked: blocked,
                                    showsBlockedCaption: true
                                )
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(entry.host)\(blocked ? ", Blocked" : "")")
                        .contextMenu {
                            if blocked {
                                Button {
                                    unblockHost(entry.host)
                                } label: {
                                    Label("Unblock host", systemImage: "hand.raised.slash.fill")
                                }
                            } else {
                                Button {
                                    blockHost(entry.host)
                                } label: {
                                    Label("Block host", systemImage: "hand.raised.fill")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var blockedHostsToggle: some View {
        Toggle(isOn: $blockedOnlyHosts) {
            Label("Blocked only", systemImage: "shield")
                .font(.subheadline)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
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
        showNotice("\(name) unblocked")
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

    private func showNotice(_ message: String) {
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private var topPagesCard: some View {
        card(title: "Pages with the most images") {
            if topPages.isEmpty {
                Text("No pages with images yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let maxCount = topPages.map { $0.imageCount }.max() ?? 1
                ForEach(topPages) { page in
                    HostBarRow(host: page.hasTitle ? page.displayTitle : page.url, count: page.imageCount, maxCount: maxCount)
                }
            }
        }
    }

    private func formatCard(_ stats: SessionStats) -> some View {
        card(title: "Image formats") {
            if stats.formatCounts.isEmpty {
                Text("No images downloaded yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let maxCount = stats.formatCounts.map { $0.imageCount }.max() ?? 1
                ForEach(stats.formatCounts) { entry in
                    HostBarRow(
                        host: entry.format,
                        count: entry.imageCount,
                        maxCount: maxCount,
                        valueText: "\(entry.imageCount) · \(byteText(entry.bytes))"
                    )
                }
            }
        }
    }

    private var topTagsCard: some View {
        card(title: "Top tags") {
            if topTags.isEmpty {
                Text("No tagged images yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let maxCount = topTags.map { $0.count }.max() ?? 1
                ForEach(topTags) { item in
                    Button {
                        onOpenTag?(item.tag)
                    } label: {
                        HStack(spacing: 8) {
                            HostBarRow(host: item.tag, count: item.count, maxCount: maxCount)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var largestCard: some View {
        card(title: "Largest image") {
            if let largest = largestImage {
                Button {
                    viewerRequest = ViewerRequest(records: [largest], initialID: largest.id, database: database)
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(.tertiarySystemFill))
                            if let image = UIImage(data: largest.thumbData) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(largest.url)
                                .font(.footnote)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("\(largest.width) × \(largest.height) · \(byteText(largest.byteSize))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("No images downloaded yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var largestDeletedCard: some View {
        card(title: "Largest deleted image") {
            if let largest = largestDeletedImage {
                Button {
                    previewDeletedTarget = largest
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(.tertiarySystemFill))
                            if let image = UIImage(data: largest.thumbData) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(largest.url)
                                .font(.footnote)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("\(largest.width) × \(largest.height) · \(byteText(largest.byteSize))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("Nothing deleted in this session.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func card<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Note", systemImage: "note.text")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(note)
                .font(.subheadline)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private func load() async {
        stats = await database.stats()
        let pages = await database.pages()
        topPages = Array(
            pages
                .filter { $0.imageCount > 0 }
                .sorted { lhs, rhs in
                    if lhs.imageCount != rhs.imageCount { return lhs.imageCount > rhs.imageCount }
                    return lhs.crawledAt < rhs.crawledAt
                }
                .prefix(5)
        )
        note = (await database.meta("note")) ?? ""
        let records = await database.records()
        largestImage = records.max { $0.byteSize < $1.byteSize }
        topTags = Array(
            (await database.tagCounts())
                .map { SessionTagCount(tag: $0.tag, count: $0.count) }
                .sorted { lhs, rhs in
                    if lhs.count != rhs.count { return lhs.count > rhs.count }
                    return lhs.tag.localizedCaseInsensitiveCompare(rhs.tag) == .orderedAscending
                }
                .prefix(5)
        )
        favouriteCount = await database.favouriteCount()
        let deleted = await database.deletedImages()
        deletedCount = deleted.count
        deletedBytes = deleted.reduce(0) { $0 + $1.byteSize }
        largestDeletedImage = deleted.max { $0.byteSize < $1.byteSize }
        let createdSeconds = Double((await database.meta("created_at")) ?? "") ?? 0
        let finishedSeconds = Double((await database.meta("finished_at")) ?? "") ?? 0
        if createdSeconds > 0, finishedSeconds > 0, finishedSeconds >= createdSeconds {
            let seconds = finishedSeconds - createdSeconds
            durationText = SessionSummary.formatDuration(seconds)
            if let current = stats, current.imageCount > 0, seconds > 0 {
                let perMinute = Int((Double(current.imageCount) * 60 / seconds).rounded())
                crawlSpeedText = perMinute == 1 ? "1 image per minute" : "\(perMinute) images per minute"
            } else {
                crawlSpeedText = nil
            }
        } else {
            durationText = nil
            crawlSpeedText = nil
        }
        isLoading = false
    }
}

struct HostBarRow: View {
    let host: String
    let count: Int
    let maxCount: Int
    var valueText: String? = nil
    var isBlocked: Bool = false
    var showsBlockedCaption: Bool = false

    @Environment(\.appAccentColor) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text(host)
                        .font(.footnote)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if isBlocked {
                        Image(systemName: "shield")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                Spacer(minLength: 8)
                Text(valueText ?? "\(count)")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
            }
            if isBlocked && showsBlockedCaption {
                Text("Blocked")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(.tertiarySystemFill))
                    Capsule()
                        .fill(accent)
                        .frame(width: max(6, proxy.size.width * CGFloat(count) / CGFloat(max(maxCount, 1))))
                }
            }
            .frame(height: 6)
        }
    }
}
