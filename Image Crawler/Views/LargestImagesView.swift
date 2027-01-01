//
//  LargestImagesView.swift
//  Image Crawler
//
//  The biggest images across every session, largest file first, each showing
//  its thumbnail, dimensions, size and session.
//

import SwiftUI
import UIKit

struct LargestImagesView: View {
    @Environment(\.appAccentColor) private var accent

    @State private var summariesByID: [String: SessionSummary] = [:]
    @State private var entries: [Entry] = []
    @State private var isLoading = true
    @State private var shareFile: SharePayload?

    private struct Entry: Identifiable {
        let sessionID: String
        let sessionName: String
        let record: ImageRecord

        var id: String { "\(sessionID)-\(record.id)" }
    }

    private var totalBytes: Int {
        entries.reduce(0) { $0 + $1.record.byteSize }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if entries.isEmpty {
                ContentUnavailableView {
                    Label("No images yet", systemImage: "photo")
                } description: {
                    Text("Images saved in your sessions show up here, largest first.")
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        headerCard
                        ForEach(entries) { entry in
                            rowCard(entry)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Largest images")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            exportCSV()
                        } label: {
                            Label("Export CSV", systemImage: "tablecells")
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
        .task { await load() }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Total storage")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(byteText(totalBytes))
                .font(.system(size: 34, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(entries.count) \(entries.count == 1 ? "image" : "images") across \(summariesByID.count) \(summariesByID.count == 1 ? "session" : "sessions")")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    @ViewBuilder
    private func rowCard(_ entry: Entry) -> some View {
        if let summary = summariesByID[entry.sessionID] {
            NavigationLink {
                SessionDetailView(summary: summary)
            } label: {
                rowContent(entry)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(entry.sessionName), \(entry.record.width) by \(entry.record.height), \(byteText(entry.record.byteSize))")
        } else {
            rowContent(entry)
        }
    }

    private func rowContent(_ entry: Entry) -> some View {
        HStack(spacing: 12) {
            thumbnail(for: entry.record)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(entry.record.width) × \(entry.record.height)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Text(byteText(entry.record.byteSize))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(entry.sessionName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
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

    private func exportCSV() {
        var lines: [[String]] = [["Session", "Width", "Height", "File size bytes", "URL"]]
        for entry in entries {
            lines.append([
                entry.sessionName,
                "\(entry.record.width)",
                "\(entry.record.height)",
                "\(entry.record.byteSize)",
                entry.record.url
            ])
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("largest-images.csv")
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

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    @MainActor
    private func load() async {
        let summaries = await SessionStore.list()
        var byID: [String: SessionSummary] = [:]
        var collected: [Entry] = []
        for summary in summaries {
            byID[summary.id] = summary
            let url = SessionStore.directory(for: summary.id).appendingPathComponent(SessionStore.databaseFileName)
            guard let database = try? SessionDatabase(fileURL: url) else { continue }
            let records = await database.records()
            await database.close()
            for record in records {
                collected.append(Entry(sessionID: summary.id, sessionName: summary.name, record: record))
            }
        }
        summariesByID = byID
        entries = collected.sorted { lhs, rhs in
            if lhs.record.byteSize != rhs.record.byteSize { return lhs.record.byteSize > rhs.record.byteSize }
            return lhs.id < rhs.id
        }
        isLoading = false
    }
}
