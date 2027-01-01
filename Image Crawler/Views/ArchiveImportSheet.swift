//
//  ArchiveImportSheet.swift
//  Image Crawler
//
//  Opens a session archive picked from the Files app, reports how the restore
//  is going and then sums up what came back.
//

import SwiftUI

struct ArchiveImportRequest: Identifiable {
    let id = UUID()
    let url: URL
}

struct ArchiveImportSheet: View {
    let archiveURL: URL

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent

    @State private var progress: Double = 0
    @State private var stepMessage = "Opening archive…"
    @State private var summary: ArchiveImportSummary?
    @State private var errorMessage: String?
    @State private var isWorking = true

    var body: some View {
        NavigationStack {
            content
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
                .navigationTitle("Import archive")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !isWorking {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") {
                                dismiss()
                            }
                        }
                    }
                }
        }
        .interactiveDismissDisabled(isWorking)
        .task { await run() }
    }

    @ViewBuilder
    private var content: some View {
        if isWorking {
            VStack(spacing: 18) {
                Image(systemName: "tray.and.arrow.down")
                    .font(.system(size: 38))
                    .foregroundStyle(accent)
                ProgressView(value: progress)
                    .tint(accent)
                    .frame(maxWidth: 280)
                Text(stepMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        } else if let summary {
            summaryView(summary)
        } else {
            errorView
        }
    }

    private func summaryView(_ summary: ArchiveImportSummary) -> some View {
        let rows: [(title: String, value: String, icon: String)] = summaryRows(summary)
        return VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 42))
                .foregroundStyle(accent)
            Text(summary.sessionCount == 1 ? "Session imported" : "\(summary.sessionCount) sessions imported")
                .font(.headline)
            Text(summary.sessionNames.joined(separator: ", "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        if index > 0 {
                            Divider()
                                .padding(.leading, 48)
                        }
                        statRow(row.title, value: row.value, systemImage: row.icon)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                )
            }
        }
    }

    private func summaryRows(_ summary: ArchiveImportSummary) -> [(title: String, value: String, icon: String)] {
        var rows: [(title: String, value: String, icon: String)] = []
        if summary.restoredImages > 0 {
            rows.append(("Images", "\(summary.restoredImages)", "photo"))
        }
        if summary.restoredStarred > 0 {
            rows.append(("Starred", "\(summary.restoredStarred)", "star"))
        }
        if summary.restoredDeleted > 0 {
            rows.append(("Recently deleted", "\(summary.restoredDeleted)", "trash"))
        }
        if summary.restoredTags > 0 {
            rows.append(("Tagged images", "\(summary.restoredTags)", "tag"))
        }
        if summary.restoredNotes > 0 {
            rows.append(("Notes", "\(summary.restoredNotes)", "note.text"))
        }
        if summary.skippedImages > 0 {
            rows.append(("Not restored", "\(summary.skippedImages)", "exclamationmark.triangle"))
        }
        return rows
    }

    private func statRow(_ title: String, value: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.footnote)
                .foregroundStyle(accent)
                .frame(width: 20)
            Text(title)
                .font(.subheadline)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var errorView: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.orange)
            Text("Could not import this archive")
                .font(.headline)
            Text(errorMessage ?? "The archive could not be read.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func run() async {
        let handler: ArchiveImportProgressHandler = { fraction, message in
            progress = min(max(fraction, 0), 1)
            stepMessage = message
        }
        do {
            let result = try await SessionArchiveImporter.importArchive(at: archiveURL, onProgress: handler)
            progress = 1
            summary = result
        } catch {
            errorMessage = error.localizedDescription
        }
        isWorking = false
    }
}
