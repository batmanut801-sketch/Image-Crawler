//
//  RestorePreviewView.swift
//  Image Crawler
//
//  Shows what a backup archive holds — its export date, the sessions with
//  their image counts and the totals — before the restore creates anything.
//

import SwiftUI

struct RestorePreviewRequest: Identifiable {
    let id = UUID()
    let url: URL
}

struct RestorePreviewView: View {
    let archiveURL: URL
    let onRestore: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent

    @State private var preview: ArchivePreview?
    @State private var errorMessage: String?
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                if isLoading {
                    ProgressView()
                } else if let preview {
                    content(preview)
                } else {
                    errorView
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomBar
            }
            .navigationTitle("Restore backup")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await load() }
    }

    private func content(_ preview: ArchivePreview) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                headerCard(preview)
                VStack(spacing: 8) {
                    ForEach(preview.sessions) { session in
                        row(session)
                    }
                }
            }
            .padding(16)
        }
    }

    private func headerCard(_ preview: ArchivePreview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .font(.title3)
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Archive exported")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(exportedText(preview.exportedDate))
                        .font(.headline)
                }
                Spacer(minLength: 0)
            }
            Divider()
            HStack(spacing: 16) {
                statBlock(title: "Sessions", value: "\(preview.sessions.count)", systemImage: "photo.on.rectangle.angled")
                statBlock(title: "Images", value: "\(preview.totalImages)", systemImage: "photo")
                statBlock(title: "Size", value: byteText(preview.totalBytes), systemImage: "internaldrive")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func statBlock(title: String, value: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ session: ArchivePreviewSession) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle")
                .font(.footnote)
                .foregroundStyle(accent)
                .frame(width: 22)
            Text(session.name)
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text("\(session.imageCount)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(accent)
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(accent.opacity(0.12), in: Capsule())
                .accessibilityLabel("\(session.imageCount) \(session.imageCount == 1 ? "image" : "images")")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var errorView: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 38))
                .foregroundStyle(.orange)
            Text("Could not read this backup")
                .font(.headline)
            Text(errorMessage ?? "The archive could not be read.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button(role: .cancel) {
                dismiss()
            } label: {
                Text("Cancel")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 30)
            }
            .buttonStyle(.bordered)

            Button {
                onRestore(archiveURL)
            } label: {
                Text("Restore")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .disabled(preview == nil)
        }
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func exportedText(_ date: Date?) -> String {
        guard let date else { return "Unknown date" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    private func load() async {
        do {
            preview = try await SessionArchiveImporter.previewArchive(at: archiveURL)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
