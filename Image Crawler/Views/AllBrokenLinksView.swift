//
//  AllBrokenLinksView.swift
//  Image Crawler
//
//  Checks the image links of every session and lists the ones that fail,
//  grouped by session, with each row opening its session.
//

import SwiftUI
import UIKit

struct AllBrokenLinksView: View {
    @Environment(\.appAccentColor) private var accent

    private struct BrokenLink: Identifiable {
        let record: ImageRecord
        let reason: String

        var id: Int64 { record.id }
    }

    private struct SessionBrokenLinks: Identifiable {
        let summary: SessionSummary
        let links: [BrokenLink]

        var id: String { summary.id }
    }

    @State private var groups: [SessionBrokenLinks] = []
    @State private var checkedCount = 0
    @State private var isLoading = true
    @State private var isChecking = false
    @State private var openSession: SessionSummary?
    @State private var confirmingRemove = false
    @State private var isRemoving = false
    @State private var notice: String?
    @State private var shareFile: SharePayload?
    @State private var selectedSessionID: String?

    private var failedCount: Int {
        groups.reduce(0) { $0 + $1.links.count }
    }

    private var displayedGroups: [SessionBrokenLinks] {
        guard let selectedSessionID else { return groups }
        return groups.filter { $0.summary.id == selectedSessionID }
    }

    private var selectedSessionName: String? {
        guard let selectedSessionID else { return nil }
        return groups.first { $0.summary.id == selectedSessionID }?.summary.name
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Checking image links…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 0) {
                    headerCard
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                    if let selectedSessionName {
                        filterChip(selectedSessionName)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }
                    if groups.isEmpty {
                        emptyState
                    } else {
                        List {
                            ForEach(displayedGroups) { group in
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
        .navigationTitle("Broken links")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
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
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .disabled(groups.isEmpty || isLoading || isRemoving)
                .accessibilityLabel("Filter by session")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await checkAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading || isRemoving)
                .accessibilityLabel("Check again")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    shareBrokenLinks()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(displayedGroups.isEmpty || isLoading || isRemoving)
                .accessibilityLabel("Share broken links")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    copyBrokenLinks()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .disabled(displayedGroups.isEmpty || isLoading || isRemoving)
                .accessibilityLabel("Copy summary")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    confirmingRemove = true
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(groups.isEmpty || isLoading || isRemoving)
                .accessibilityLabel("Remove broken images")
            }
        }
        .overlay(alignment: .bottom) {
            if let notice {
                Text(notice)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .confirmationDialog(
            "Remove broken images?",
            isPresented: $confirmingRemove,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                removeBrokenImages()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removeMessage)
        }
        .navigationDestination(item: $openSession) { summary in
            SessionDetailView(summary: summary)
        }
        .sheet(item: $shareFile) { payload in
            ActivityView(items: payload.urls)
        }
        .task { await checkAll() }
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
            .accessibilityLabel("Remove \(name) filter")
            Spacer(minLength: 0)
        }
    }

    private func shareBrokenLinks() {
        guard !displayedGroups.isEmpty else { return }
        let text = brokenLinksText(commentPrefix: "# ")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("broken-links.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            shareFile = SharePayload(urls: [fileURL])
        } catch {
            shareFile = nil
        }
    }

    private func copyBrokenLinks() {
        guard !displayedGroups.isEmpty else { return }
        UIPasteboard.general.string = brokenLinksText(commentPrefix: "")
        showNotice("Broken links copied")
    }

    private func brokenLinksText(commentPrefix: String) -> String {
        var lines: [String] = []
        for group in displayedGroups {
            let sessionName = group.summary.name.trimmingCharacters(in: .whitespacesAndNewlines)
            for link in group.links {
                var comments: [String] = []
                if !sessionName.isEmpty {
                    comments.append(sessionName)
                }
                let record = link.record
                if record.width > 0 && record.height > 0 {
                    comments.append("\(record.width)×\(record.height)")
                }
                if !link.reason.isEmpty {
                    comments.append(link.reason)
                }
                if !comments.isEmpty {
                    lines.append(commentPrefix + comments.joined(separator: " · "))
                }
                lines.append(record.url)
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    private var removeMessage: String {
        let count = failedCount
        let imagesText = count == 1 ? "1 image" : "\(count) images"
        return "Moves \(imagesText) to their sessions' recently deleted lists. \(count == 1 ? "It can" : "They can") be restored from there."
    }

    private func removeBrokenImages() {
        let snapshot = groups
        guard !snapshot.isEmpty, !isRemoving else { return }
        isRemoving = true
        Task { @MainActor in
            var moved = 0
            for group in snapshot {
                let ids = group.links.map { $0.record.id }
                guard !ids.isEmpty else { continue }
                let databaseURL = SessionStore.directory(for: group.summary.id).appendingPathComponent(SessionStore.databaseFileName)
                guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
                let removed = await database.deleteImages(ids: ids)
                await database.close()
                moved += removed
            }
            groups = []
            selectedSessionID = nil
            isRemoving = false
            if moved > 0 {
                showNotice("Moved \(moved) \(moved == 1 ? "image" : "images") to recently deleted")
            } else {
                showNotice("Nothing was moved")
            }
        }
    }

    private func showNotice(_ message: String) {
        notice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if notice == message {
                notice = nil
            }
        }
    }

    private var headerCard: some View {
        HStack(spacing: 16) {
            headerStat(title: "Links checked", value: "\(checkedCount)", color: .primary)
            Divider()
                .frame(height: 34)
            headerStat(title: "Failed", value: "\(failedCount)", color: failedCount == 0 ? .primary : .orange)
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
            Label("Every link still responds", systemImage: "checkmark.circle")
        } description: {
            Text(checkedCount == 1
                 ? "The 1 image link in your sessions answered when checked."
                 : "All \(checkedCount) image links in your sessions answered when checked.")
        }
    }

    private func sessionCard(_ group: SessionBrokenLinks) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                openSession = group.summary
            } label: {
                HStack(spacing: 8) {
                    Text(group.summary.name)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(group.links.count)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                        .accessibilityLabel("\(group.links.count) \(group.links.count == 1 ? "broken link" : "broken links")")
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ForEach(Array(group.links.enumerated()), id: \.element.id) { index, link in
                if index > 0 {
                    Divider()
                }
                Button {
                    openSession = group.summary
                } label: {
                    row(link)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func row(_ link: BrokenLink) -> some View {
        HStack(spacing: 12) {
            thumbnail(for: link.record)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(link.record.width) × \(link.record.height)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Text(link.reason)
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text(link.record.url)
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

    @MainActor
    private func checkAll() async {
        guard !isChecking else { return }
        isChecking = true
        isLoading = true
        groups = []
        let summaries = await SessionStore.list()
        var targets: [(summary: SessionSummary, records: [ImageRecord])] = []
        var total = 0
        for summary in summaries {
            let databaseURL = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let records = await database.records()
            await database.close()
            let checkable = ImageLinkChecker.checkableRecords(records)
            guard !checkable.isEmpty else { continue }
            targets.append((summary, checkable))
            total += checkable.count
        }
        checkedCount = total
        guard total > 0 else {
            groups = []
            isLoading = false
            isChecking = false
            return
        }
        let session = ImageLinkChecker.makeSession()
        let limiter = AsyncLimiter(limit: 6)
        struct Failure: Sendable {
            let sessionID: String
            let record: ImageRecord
            let reason: String
        }
        var failures: [Failure] = []
        await withTaskGroup(of: Failure?.self) { group in
            for target in targets {
                for record in target.records {
                    let sessionID = target.summary.id
                    group.addTask {
                        await limiter.acquire()
                        let reason = await ImageLinkChecker.check(urlString: record.url, session: session)
                        await limiter.release()
                        if let reason {
                            return Failure(sessionID: sessionID, record: record, reason: reason)
                        }
                        return nil
                    }
                }
            }
            for await result in group {
                if let result {
                    failures.append(result)
                }
            }
        }
        session.finishTasksAndInvalidate()
        var grouped: [SessionBrokenLinks] = []
        for target in targets {
            let links = failures
                .filter { $0.sessionID == target.summary.id }
                .sorted { $0.record.id < $1.record.id }
                .map { BrokenLink(record: $0.record, reason: $0.reason) }
            guard !links.isEmpty else { continue }
            grouped.append(SessionBrokenLinks(summary: target.summary, links: links))
        }
        groups = grouped
        if let selectedSessionID, !grouped.contains(where: { $0.summary.id == selectedSessionID }) {
            self.selectedSessionID = nil
        }
        isLoading = false
        isChecking = false
    }
}
