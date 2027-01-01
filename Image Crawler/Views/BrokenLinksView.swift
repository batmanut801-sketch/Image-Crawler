//
//  BrokenLinksView.swift
//  Image Crawler
//
//  Asks the network whether each image address of a session still responds
//  and lists the ones that fail, with the status or error and a way into the
//  image viewer.
//

import SwiftUI
import UIKit

struct BrokenLinksView: View {
    let summary: SessionSummary
    let database: SessionDatabase

    private struct BrokenLink: Identifiable {
        let record: ImageRecord
        let reason: String

        var id: Int64 { record.id }
    }

    @State private var records: [ImageRecord] = []
    @State private var failed: [BrokenLink] = []
    @State private var checkedCount = 0
    @State private var isLoading = true
    @State private var viewerRecord: ImageRecord?
    @State private var confirmingRemove = false
    @State private var isRemoving = false
    @State private var notice: String?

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
                    if failed.isEmpty {
                        emptyState
                    } else {
                        List {
                            ForEach(failed) { link in
                                row(link)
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
                Button(role: .destructive) {
                    confirmingRemove = true
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(failed.isEmpty || isLoading || isRemoving)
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
            removeTitle,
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
        .sheet(item: $viewerRecord) { record in
            ImageViewer(records: records, initialID: record.id, database: database)
        }
        .task { await checkLinks() }
    }

    private var removeTitle: String {
        "Remove broken images?"
    }

    private var removeMessage: String {
        let count = failed.count
        let imagesText = count == 1 ? "1 image" : "\(count) images"
        return "Moves \(imagesText) to this session's recently deleted list. \(count == 1 ? "It can" : "They can") be restored from there."
    }

    private func removeBrokenImages() {
        let ids = failed.map { $0.record.id }
        guard !ids.isEmpty, !isRemoving else { return }
        isRemoving = true
        Task { @MainActor in
            let removed = await database.deleteImages(ids: ids)
            failed = []
            records = await database.records()
            isRemoving = false
            if removed > 0 {
                showNotice("Moved \(removed) \(removed == 1 ? "image" : "images") to recently deleted")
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
            Label("Every link still responds", systemImage: "checkmark.circle")
        } description: {
            Text(checkedCount == 1
                 ? "The 1 image link in this session answered when checked."
                 : "All \(checkedCount) image links in this session answered when checked.")
        }
    }

    private func row(_ link: BrokenLink) -> some View {
        Button {
            viewerRecord = link.record
        } label: {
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
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open image, \(link.reason)")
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
    private func checkLinks() async {
        let all = await database.records()
        records = all
        let checkable = all.filter { record in
            guard let scheme = URL(string: record.url)?.scheme?.lowercased() else { return false }
            return scheme == "http" || scheme == "https"
        }
        checkedCount = checkable.count
        guard !checkable.isEmpty else {
            failed = []
            isLoading = false
            return
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.httpMaximumConnectionsPerHost = 6
        let session = URLSession(configuration: configuration)
        let limiter = AsyncLimiter(limit: 6)
        var failures: [BrokenLink] = []
        await withTaskGroup(of: BrokenLink?.self) { group in
            for record in checkable {
                group.addTask {
                    await limiter.acquire()
                    let reason = await BrokenLinksView.check(urlString: record.url, session: session)
                    await limiter.release()
                    if let reason {
                        return BrokenLink(record: record, reason: reason)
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
        failed = failures.sorted { $0.record.id < $1.record.id }
        isLoading = false
    }

    private static func check(urlString: String, session: URLSession) async -> String? {
        guard let url = URL(string: urlString) else { return "Invalid address" }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        request.setValue(CrawlSettings.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.6", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return "No response" }
            if (200..<400).contains(http.statusCode) { return nil }
            return "HTTP \(http.statusCode)"
        } catch {
            return error.localizedDescription
        }
    }
}
