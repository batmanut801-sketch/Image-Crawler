//
//  SlideshowView.swift
//  Image Crawler
//
//  Full-screen slideshow for a gallery: the image fitted on black, advancing
//  on a timer while the screen stays awake, with controls that fade out while
//  playing and return on tap.
//

import SwiftUI
import UIKit

struct SlideshowItem: Identifiable, Equatable {
    let sessionID: String
    let imageID: Int64

    var id: String {
        "\(sessionID)-\(imageID)"
    }
}

struct SlideshowRequest: Identifiable {
    let id = UUID()
    let title: String
    let items: [SlideshowItem]
}

struct SlideshowView: View {
    let title: String
    let items: [SlideshowItem]

    static let intervals = [2, 5, 10]

    @Environment(\.dismiss) private var dismiss

    @State private var index = 0
    @State private var isPlaying = true
    @State private var controlsVisible = true
    @State private var intervalSeconds = 5
    @State private var currentImage: UIImage?
    @State private var loadFailed = false
    @State private var hideControlsTask: Task<Void, Never>?

    private struct AdvanceToken: Equatable {
        let isPlaying: Bool
        let intervalSeconds: Int
        let index: Int
    }

    private var advanceToken: AdvanceToken {
        AdvanceToken(isPlaying: isPlaying, intervalSeconds: intervalSeconds, index: index)
    }

    private var currentItem: SlideshowItem? {
        guard items.indices.contains(index) else { return nil }
        return items[index]
    }

    private var positionText: String {
        guard !items.isEmpty else { return "" }
        return "\(min(index + 1, items.count)) of \(items.count)"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            imageLayer
        }
        .contentShape(Rectangle())
        .onTapGesture {
            handleTap()
        }
        .overlay(alignment: .top) {
            topBar
        }
        .overlay(alignment: .bottom) {
            bottomBar
        }
        .preferredColorScheme(.dark)
        .task(id: advanceToken) {
            guard isPlaying, items.count > 1 else { return }
            let seconds = UInt64(max(1, intervalSeconds))
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            index = (index + 1) % items.count
        }
        .task(id: currentItem?.id) {
            guard let item = currentItem else { return }
            loadFailed = false
            let loaded = await loadImage(for: item)
            guard !Task.isCancelled else { return }
            if let loaded {
                currentImage = loaded
            } else {
                currentImage = nil
                loadFailed = true
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            scheduleControlsHide()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            hideControlsTask?.cancel()
        }
    }

    @ViewBuilder
    private var imageLayer: some View {
        if let currentImage {
            Image(uiImage: currentImage)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Slideshow image \(positionText)")
        } else if loadFailed {
            VStack(spacing: 8) {
                Image(systemName: "photo")
                    .font(.largeTitle)
                Text("This image could not be loaded.")
                    .font(.subheadline)
            }
            .foregroundStyle(.white.opacity(0.75))
        } else {
            ProgressView()
                .tint(.white)
        }
    }

    private var topBar: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Text(positionText)
                .monospacedDigit()
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.white.opacity(0.9))
        .shadow(color: .black.opacity(0.7), radius: 4)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .opacity(controlsVisible ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: controlsVisible)
        .allowsHitTesting(false)
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            Button {
                if isPlaying {
                    pause()
                } else {
                    play()
                }
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.18), in: Circle())
            }
            .accessibilityLabel(isPlaying ? "Pause slideshow" : "Play slideshow")

            Picker("Interval", selection: $intervalSeconds) {
                ForEach(SlideshowView.intervals, id: \.self) { seconds in
                    Text("\(seconds)s").tag(seconds)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 150)
            .onChange(of: intervalSeconds) { _, _ in
                if isPlaying {
                    scheduleControlsHide()
                }
            }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.18), in: Circle())
            }
            .accessibilityLabel("Close slideshow")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.55), in: Capsule())
        .padding(.bottom, 12)
        .opacity(controlsVisible ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: controlsVisible)
        .allowsHitTesting(controlsVisible)
    }

    private func handleTap() {
        if isPlaying {
            pause()
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                controlsVisible = true
            }
        }
    }

    private func pause() {
        isPlaying = false
        hideControlsTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            controlsVisible = true
        }
    }

    private func play() {
        isPlaying = true
        scheduleControlsHide()
    }

    private func scheduleControlsHide() {
        hideControlsTask?.cancel()
        guard isPlaying else { return }
        hideControlsTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                controlsVisible = false
            }
        }
    }

    private func loadImage(for item: SlideshowItem) async -> UIImage? {
        let databaseURL = SessionStore.directory(for: item.sessionID).appendingPathComponent(SessionStore.databaseFileName)
        guard let database = try? SessionDatabase(fileURL: databaseURL) else { return nil }
        let data = await database.imageData(id: item.imageID)
        await database.close()
        guard let data else { return nil }
        return UIImage(data: data)
    }
}
