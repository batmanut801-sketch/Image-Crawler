//
//  RecrawlFlowView.swift
//  Image Crawler
//
//  Re-crawls a session with its own settings, shows the images that are new
//  and adds them to the session only once the user confirms them.
//

import SwiftUI
import UIKit

struct RecrawlFlowView: View {
    let request: RecrawlRequest
    @StateObject private var controller: RecrawlController

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent

    private let columns = [GridItem(.adaptive(minimum: 108), spacing: 4, alignment: .top)]

    init(request: RecrawlRequest) {
        self.request = request
        _controller = StateObject(wrappedValue: RecrawlController(request: request))
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
                .navigationTitle(navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarContent }
        }
        .interactiveDismissDisabled(controller.stage == .running || controller.stage == .adding)
        .task { await controller.start() }
        .onDisappear {
            Task { await controller.cleanup() }
        }
    }

    private var navigationTitle: String {
        switch controller.stage {
        case .running: return "Re-crawling"
        case .review: return "Review new images"
        case .adding: return "Adding images"
        case .finished: return "Re-crawl"
        case .failed: return "Re-crawl"
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if controller.stage == .running || controller.stage == .review {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") {
                    cancel()
                }
            }
        }
        if case .finished = controller.stage {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") {
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch controller.stage {
        case .running:
            if let run = controller.run {
                RecrawlProgressView(run: run)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Preparing re-crawl…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        case .review:
            review
        case .adding:
            VStack(spacing: 12) {
                ProgressView()
                Text("Adding \(controller.candidates.count) \(controller.candidates.count == 1 ? "image" : "images")…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        case .finished(let added, let skipped):
            finished(added: added, skipped: skipped)
        case .failed(let message):
            failed(message)
        }
    }

    // MARK: - Review

    private var totalCandidateBytes: Int {
        controller.candidates.reduce(0) { $0 + $1.byteSize }
    }

    private var review: some View {
        VStack(spacing: 0) {
            reviewHeader
            if controller.candidates.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "photo.on.rectangle")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No new images")
                        .font(.headline)
                    Text("Every image this crawl found is already in “\(controller.sessionName)”.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(controller.candidates) { record in
                            RecrawlThumb(record: record)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 8)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            reviewBar
        }
    }

    private var reviewHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            if controller.candidates.isEmpty {
                Text("No new images found")
                    .font(.headline)
            } else {
                Text("\(controller.candidates.count) new \(controller.candidates.count == 1 ? "image" : "images") · \(ByteCountFormatter.string(fromByteCount: Int64(totalCandidateBytes), countStyle: .file))")
                    .font(.headline)
            }
            Text("\(controller.existingCount) \(controller.existingCount == 1 ? "image" : "images") already in the session \(controller.existingCount == 1 ? "was" : "were") skipped.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var reviewBar: some View {
        HStack(spacing: 12) {
            Button(role: .cancel) {
                dismiss()
            } label: {
                Label("Discard", systemImage: "xmark")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 30)
            }
            .buttonStyle(.bordered)
            if !controller.candidates.isEmpty {
                Button {
                    Task { await controller.addNewImages() }
                } label: {
                    Label("Add \(controller.candidates.count) \(controller.candidates.count == 1 ? "image" : "images")", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - Finished and failed

    private func finished(added: Int, skipped: Int) -> some View {
        VStack(spacing: 16) {
            Image(systemName: added > 0 ? "checkmark.circle.fill" : "info.circle")
                .font(.system(size: 42))
                .foregroundStyle(added > 0 ? accent : Color.secondary)
            Text(added > 0 ? "\(added) \(added == 1 ? "image" : "images") added" : "Nothing added")
                .font(.headline)
            Text(finishedMessage(added: added, skipped: skipped))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button("Done") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .controlSize(.large)
        }
    }

    private func finishedMessage(added: Int, skipped: Int) -> String {
        let name = controller.sessionName
        var lines: [String] = []
        if added > 0 {
            lines.append("They were added to “\(name)”.")
        } else {
            lines.append("No new images were added to “\(name)”.")
        }
        if skipped > 0 {
            lines.append("\(skipped) \(skipped == 1 ? "duplicate was" : "duplicates were") skipped.")
        }
        return lines.joined(separator: " ")
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.orange)
            Text("Re-crawl failed")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button("Close") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .controlSize(.large)
        }
    }

    private func cancel() {
        Task { await controller.cleanup() }
        dismiss()
    }
}

/// Live progress of the re-crawl while it runs, with the new images appearing
/// as they are found.
struct RecrawlProgressView: View {
    @ObservedObject var run: CrawlRun
    @Environment(\.appAccentColor) private var accent

    private let columns = [GridItem(.adaptive(minimum: 108), spacing: 4, alignment: .top)]

    var body: some View {
        VStack(spacing: 0) {
            header
            if run.images.isEmpty {
                VStack(spacing: 14) {
                    Spacer()
                    ProgressView()
                        .controlSize(.large)
                    Text("Looking for new images…")
                        .font(.headline)
                    Text("Images already in the session are skipped without downloading them again.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(run.images) { record in
                            RecrawlThumb(record: record)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 8)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(role: .destructive) {
                run.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 30)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ProgressView()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Re-crawling")
                        .font(.headline)
                    Text(run.startLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                statChip(title: "Pages", value: "\(run.pagesCrawled)/\(run.pagesQueued)")
                statChip(title: "New images", value: "\(run.images.count)")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func statChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// One staged image, drawn from its own thumbnail bytes so it cannot collide
/// with the session's gallery thumbnails while it waits for review.
struct RecrawlThumb: View {
    let record: ImageRecord

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let image = UIImage(data: record.thumbData) {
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
            .frame(width: proxy.size.width, height: proxy.size.width)
            .clipped()
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
