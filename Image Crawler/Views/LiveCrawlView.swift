//
//  LiveCrawlView.swift
//  Image Crawler
//

import SwiftUI

struct LiveCrawlView: View {
    @ObservedObject var run: CrawlRun
    let onDone: () -> Void

    @Environment(\.appAccentColor) private var accent

    private let columns = [GridItem(.adaptive(minimum: 108), spacing: 4, alignment: .top)]

    var body: some View {
        VStack(spacing: 0) {
            header
            if run.images.isEmpty {
                emptyState
            } else {
                gallery
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(run.sessionName)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
        .sheet(item: $run.selectedImage) { record in
            ImageViewer(records: run.images, initialID: record.id, database: run.database)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if run.isRunning && !run.isPaused {
                    ProgressView()
                } else if run.isRunning {
                    Image(systemName: "pause.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                } else {
                    Image(systemName: phaseIcon.name)
                        .font(.title3)
                        .foregroundStyle(phaseIcon.color)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(run.isPaused ? "Paused" : run.phase.title)
                        .font(.headline)
                    Text(run.startLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if run.isPaused {
                    Label("Paused", systemImage: "pause.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                }
            }

            HStack(spacing: 8) {
                statChip(title: "Pages", value: "\(run.pagesCrawled)/\(run.pagesQueued)")
                statChip(title: "Depth", value: "\(run.currentDepth)")
                statChip(title: "Images", value: "\(run.images.count)")
            }

            HStack(spacing: 8) {
                statusBadge(icon: run.settings.respectRobotsTxt ? "checkmark.shield" : "shield.slash", text: robotsText)
                statusBadge(icon: "timer", text: delayText)
            }

            if run.settings.timeLimit > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    statusBadge(icon: "hourglass", text: timeLimitText(now: context.date))
                }
            }

            if run.settings.dataLimitMegabytes > 0 {
                statusBadge(icon: "internaldrive", text: dataLimitText)
            }

            if let lastError = run.lastError, run.isRunning {
                Text(lastError)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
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

    private var phaseIcon: (name: String, color: Color) {
        switch run.phase {
        case .running: return ("hourglass", accent)
        case .finished: return ("checkmark.circle.fill", .green)
        case .stopped: return ("stop.circle.fill", .orange)
        case .timedOut: return ("clock.fill", .orange)
        case .dataLimitReached: return ("internaldrive.fill", .orange)
        }
    }

    private var emptyStopIcon: String {
        switch run.phase {
        case .timedOut: return "clock"
        case .dataLimitReached: return "internaldrive"
        default: return "stop.circle"
        }
    }

    private var emptyStopTitle: String {
        switch run.phase {
        case .timedOut: return "Time limit reached"
        case .dataLimitReached: return "Data limit reached"
        default: return "Crawl stopped"
        }
    }

    private var emptyStopMessage: String {
        switch run.phase {
        case .timedOut: return "No images were saved before the time limit was reached."
        case .dataLimitReached: return "No images were saved before the data limit was reached."
        default: return "No images were saved before it stopped."
        }
    }

    private var dataLimitText: String {
        if run.isRunning {
            let remaining = max(0, Int(run.settings.dataLimitBytes) - run.bytesSaved)
            return "\(ByteCountFormatter.string(fromByteCount: Int64(remaining), countStyle: .file)) left"
        }
        return "Limit \(run.settings.dataLimitMegabytes) MB"
    }

    private func timeLimitText(now: Date) -> String {
        if run.isRunning, let startedAt = run.startedAt {
            let remaining = max(0, run.settings.timeLimit - now.timeIntervalSince(startedAt))
            return "\(formattedRemaining(remaining)) left"
        }
        return "Limit \(run.settings.timeLimitMinutes) min"
    }

    private func formattedRemaining(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        let minutes = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", minutes, secs)
    }

    private var robotsText: String {
        guard run.settings.respectRobotsTxt else { return "robots.txt off" }
        if run.blockedByRobots > 0 {
            return "robots.txt · \(run.blockedByRobots) blocked"
        }
        return "robots.txt on"
    }

    private var delayText: String {
        if run.settings.hostDelayMilliseconds > 0 {
            return "\(run.settings.hostDelayMilliseconds) ms / host"
        }
        if run.settings.respectRobotsTxt, let declared = run.robotsCrawlDelay, declared > 0 {
            return "robots.txt delay \(formattedDelay(declared))"
        }
        return "No delay"
    }

    private func formattedDelay(_ seconds: TimeInterval) -> String {
        if seconds >= 1 {
            return seconds == seconds.rounded() ? "\(Int(seconds)) s" : String(format: "%.1f s", seconds)
        }
        return "\(Int((seconds * 1000).rounded())) ms"
    }

    private func statusBadge(icon: String, text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(.tertiarySystemFill), in: Capsule())
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            if run.isRunning && run.isPaused {
                ProgressView()
                    .controlSize(.large)
                Text("Crawl paused")
                    .font(.headline)
                Text("Tap Resume to carry on from where it stopped. Images already saved are kept.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            } else if run.isRunning {
                ProgressView()
                    .controlSize(.large)
                Text("Looking for images…")
                    .font(.headline)
                Text("Pages are fetched in parallel and every image is saved the moment it is found.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            } else if run.phase == .stopped || run.phase == .timedOut || run.phase == .dataLimitReached {
                Image(systemName: emptyStopIcon)
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(emptyStopTitle)
                    .font(.headline)
                Text(emptyStopMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            } else {
                Image(systemName: "photo.on.rectangle")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("No images found")
                    .font(.headline)
                Text("Try a greater depth or fewer URL filters in settings.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var gallery: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(run.images) { record in
                    Button {
                        run.selectedImage = record
                    } label: {
                        GalleryThumb(record: record)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            if run.isRunning {
                if run.isPaused {
                    Button {
                        run.resume()
                    } label: {
                        Label("Resume", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 30)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        run.pause()
                    } label: {
                        Label("Pause", systemImage: "pause.fill")
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 30)
                    }
                    .buttonStyle(.bordered)
                }
                Button(role: .destructive) {
                    run.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 30)
                }
                .buttonStyle(.bordered)
            } else {
                Button {
                    onDone()
                } label: {
                    Label("Done", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

struct GalleryThumb: View {
    let record: ImageRecord

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let image = ThumbnailCache.shared.image(for: record) {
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
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
