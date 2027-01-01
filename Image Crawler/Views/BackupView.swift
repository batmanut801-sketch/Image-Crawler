//
//  BackupView.swift
//  Image Crawler
//
//  Backs up every session into one archive and restores a backup archive as
//  new sessions, with progress while either action runs and a summary after.
//

import SwiftUI
import UniformTypeIdentifiers

private enum BackupAction: String, Identifiable {
    case backup
    case restore

    var id: String { rawValue }

    var header: String {
        switch self {
        case .backup: return "Back up everything"
        case .restore: return "Restore from backup"
        }
    }
}

private struct BackupSummary {
    let isRestore: Bool
    let sessions: Int
    let images: Int
    let deleted: Int
    let notes: Int
    let skipped: Int
}

struct BackupView: View {
    @Environment(\.appAccentColor) private var accent
    @AppStorage("backup.lastDate") private var lastBackupTimestamp: Double = 0

    @State private var sessionCount = 0
    @State private var imageCount = 0
    @State private var totalsLoaded = false
    @State private var runningAction: BackupAction?
    @State private var progress: Double = 0
    @State private var stepText = ""
    @State private var summary: BackupSummary?
    @State private var errorMessage: String?
    @State private var pendingActionError: String?
    @State private var pendingShareURL: URL?
    @State private var sharePayload: SharePayload?
    @State private var showingRestorePicker = false
    @State private var restorePreviewRequest: RestorePreviewRequest?
    @State private var pendingRestoreURL: URL?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                overviewCard
                actionCard
                if let summary {
                    summaryCard(summary)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadTotals() }
        .sheet(item: $runningAction, onDismiss: {
            if let pendingShareURL {
                self.pendingShareURL = nil
                sharePayload = SharePayload(urls: [pendingShareURL])
            }
            if let pendingActionError {
                self.pendingActionError = nil
                errorMessage = pendingActionError
            }
        }) { action in
            BackupProgressSheet(header: action.header, progress: $progress, stepText: $stepText)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $restorePreviewRequest, onDismiss: {
            if let pendingRestoreURL {
                self.pendingRestoreURL = nil
                startRestore(from: pendingRestoreURL)
            }
        }) { request in
            RestorePreviewView(archiveURL: request.url) { url in
                pendingRestoreURL = url
                restorePreviewRequest = nil
            }
        }
        .fileImporter(isPresented: $showingRestorePicker, allowedContentTypes: [.zip], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    restorePreviewRequest = RestorePreviewRequest(url: url)
                }
            case .failure:
                errorMessage = "The backup file could not be opened from Files."
            }
        }
        .alert("Backup", isPresented: errorBinding) {
            Button("OK", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Cards

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title3)
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last backup")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(lastBackupText)
                        .font(.headline)
                }
                Spacer(minLength: 0)
            }
            Divider()
            HStack(spacing: 16) {
                statBlock(title: "Sessions", value: totalsLoaded ? "\(sessionCount)" : "—", systemImage: "photo.on.rectangle.angled")
                statBlock(title: "Images", value: totalsLoaded ? "\(imageCount)" : "—", systemImage: "photo")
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
                .font(.title3.weight(.semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionCard: some View {
        VStack(spacing: 12) {
            Button {
                startBackup()
            } label: {
                Label("Back up everything", systemImage: "arrow.up.doc")
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)

            Button {
                showingRestorePicker = true
            } label: {
                Label("Restore from backup", systemImage: "arrow.down.doc")
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func summaryCard(_ summary: BackupSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(accent)
                Text(summary.isRestore ? "Restore finished" : "Backup finished")
                    .font(.headline)
            }
            VStack(spacing: 0) {
                summaryRow("Sessions", "\(summary.sessions)")
                Divider().padding(.leading, 0)
                summaryRow("Images", "\(summary.images)")
                if summary.deleted > 0 {
                    Divider()
                    summaryRow("Recently deleted", "\(summary.deleted)")
                }
                if summary.notes > 0 {
                    Divider()
                    summaryRow("Notes", "\(summary.notes)")
                }
                if summary.skipped > 0 {
                    Divider()
                    summaryRow("Skipped", "\(summary.skipped)")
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

    private func summaryRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.subheadline)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.vertical, 8)
    }

    private var lastBackupText: String {
        guard lastBackupTimestamp > 0 else { return "No backup yet" }
        let date = Date(timeIntervalSince1970: lastBackupTimestamp)
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    // MARK: - Actions

    private func startBackup() {
        guard runningAction == nil else { return }
        errorMessage = nil
        summary = nil
        progress = 0
        stepText = "Preparing backup…"
        Task { @MainActor in
            let sessions = await SessionStore.list()
            let sources = sessions.map { FavouriteArchiveSource(sessionID: $0.id, sessionName: $0.name) }
            guard !sources.isEmpty else {
                errorMessage = "There are no sessions to back up yet."
                return
            }
            runningAction = .backup
            let handler: BackupProgressHandler = { fraction, message in
                progress = min(max(fraction, 0), 1)
                stepText = message
            }
            do {
                let result = try await SessionArchiveExporter.exportBackup(sessions: sources, onProgress: handler)
                progress = 1
                lastBackupTimestamp = Date().timeIntervalSince1970
                summary = BackupSummary(
                    isRestore: false,
                    sessions: result.sessionCount,
                    images: result.imageCount,
                    deleted: result.deletedCount,
                    notes: 0,
                    skipped: result.skippedCount
                )
                pendingShareURL = result.url
                runningAction = nil
                await loadTotals()
            } catch {
                pendingActionError = error.localizedDescription
                runningAction = nil
            }
        }
    }

    private func startRestore(from url: URL) {
        guard runningAction == nil else { return }
        errorMessage = nil
        summary = nil
        progress = 0
        stepText = "Opening backup…"
        runningAction = .restore
        Task { @MainActor in
            let handler: ArchiveImportProgressHandler = { fraction, message in
                progress = min(max(fraction, 0), 1)
                stepText = message
            }
            do {
                let result = try await SessionArchiveImporter.importArchive(at: url, onProgress: handler)
                progress = 1
                summary = BackupSummary(
                    isRestore: true,
                    sessions: result.sessionCount,
                    images: result.restoredImages,
                    deleted: result.restoredDeleted,
                    notes: result.restoredNotes,
                    skipped: result.skippedImages
                )
                runningAction = nil
                await loadTotals()
            } catch {
                pendingActionError = error.localizedDescription
                runningAction = nil
            }
        }
    }

    @MainActor
    private func loadTotals() async {
        let sessions = await SessionStore.list()
        sessionCount = sessions.count
        imageCount = sessions.reduce(0) { $0 + $1.imageCount }
        totalsLoaded = true
    }
}

private struct BackupProgressSheet: View {
    let header: String
    @Binding var progress: Double
    @Binding var stepText: String

    @Environment(\.appAccentColor) private var accent

    var body: some View {
        VStack(spacing: 16) {
            Text(header)
                .font(.headline)
            ProgressView(value: min(max(progress, 0), 1))
                .progressViewStyle(.linear)
                .tint(accent)
            Text(stepText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .presentationDetents([.height(200)])
        .presentationDragIndicator(.hidden)
        .interactiveDismissDisabled(true)
    }
}
