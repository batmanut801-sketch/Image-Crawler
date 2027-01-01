//
//  ImageViewer.swift
//  Image Crawler
//
//  Full-screen pager over a session's images. Swipe between images, pinch to
//  zoom the current one, and keep Save and Share in the bottom bar.
//

import SwiftUI
import UIKit

struct ImageViewer: View {
    let records: [ImageRecord]
    private let initialID: Int64
    let database: SessionDatabase

    @Environment(\.dismiss) private var dismiss

    @State private var currentID: Int64?
    @State private var images: [Int64: UIImage] = [:]
    @State private var animatedImages: [Int64: UIImage] = [:]
    @State private var shareFiles: [Int64: URL] = [:]
    @State private var failed = Set<Int64>()
    @State private var zoomedID: Int64?
    @State private var savedNotice = false
    @State private var starred: Set<Int64>
    @State private var showingInfo = false
    @State private var showingTagPrompt = false
    @State private var tagText = ""
    @State private var sessionName: String?
    @State private var toastMessage: String?
    @State private var browserTarget: BrowserTarget?
    @State private var pendingBrowserURL: URL?

    init(records: [ImageRecord], initialID: Int64, database: SessionDatabase) {
        self.records = records
        self.initialID = initialID
        self.database = database
        _currentID = State(initialValue: initialID)
        _starred = State(initialValue: Set(records.filter { $0.favourite }.map { $0.id }))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(records) { record in
                            page(for: record, size: proxy.size)
                                .id(record.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $currentID)
                .scrollIndicators(.hidden)
                .scrollDisabled(zoomedID != nil)
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .topTrailing) {
            closeButton
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 10) {
                tagButton
                copyButton
            }
        }
        .overlay(alignment: .top) {
            if let toastMessage {
                Text(toastMessage)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.65), in: Capsule())
                    .padding(.top, 70)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            bottomBar
        }
        .sheet(isPresented: $showingTagPrompt) {
            TagEntrySheet(
                title: "Tag image",
                message: "Labels are stored with the image in this session. Leave empty to remove tags.",
                text: $tagText
            ) {
                applyTags()
            }
        }
        .onChange(of: currentID) { _, _ in
            savedNotice = false
            recordViewing(currentRecord)
        }
        .task {
            if sessionName == nil {
                sessionName = await database.meta("name") ?? "Untitled crawl"
            }
            recordViewing(currentRecord)
        }
        .sheet(item: $browserTarget) { target in
            InAppBrowserView(url: target.url)
        }
        .sheet(isPresented: $showingInfo, onDismiss: {
            if let url = pendingBrowserURL {
                pendingBrowserURL = nil
                browserTarget = BrowserTarget(url: url)
            }
        }) {
            if let record = currentRecord {
                ImageInfoSheet(record: record, database: database) { url in
                    pendingBrowserURL = url
                }
            }
        }
    }

    private var tagButton: some View {
        Button {
            openTagPrompt()
        } label: {
            Image(systemName: "tag")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(10)
                .background(Color.black.opacity(0.45), in: Circle())
        }
        .padding(16)
        .accessibilityLabel("Tag image")
    }

    private var copyButton: some View {
        Button {
            copyCurrentImage()
        } label: {
            Image(systemName: "photo.on.rectangle")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(10)
                .background(Color.black.opacity(0.45), in: Circle())
        }
        .padding(.top, 16)
        .padding(.bottom, 16)
        .padding(.trailing, 16)
        .accessibilityLabel("Copy image")
    }

    private func copyCurrentImage() {
        guard let record = currentRecord else { return }
        Task { @MainActor in
            guard let data = await database.imageData(id: record.id), let image = UIImage(data: data) else {
                showToast("Could not load the image")
                return
            }
            UIPasteboard.general.image = image
            showToast("Copied 1 image")
        }
    }

    private func showToast(_ message: String) {
        toastMessage = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    private func recordViewing(_ record: ImageRecord?) {
        guard let record else { return }
        let sessionID = database.fileURL.deletingLastPathComponent().lastPathComponent
        guard FileManager.default.fileExists(atPath: SessionStore.directory(for: sessionID).path) else { return }
        ViewedImageStore.shared.record(
            sessionID: sessionID,
            sessionName: sessionName ?? "Untitled crawl",
            record: record
        )
    }

    private func openTagPrompt() {
        guard let record = currentRecord else { return }
        Task { @MainActor in
            let existing = await database.tags(for: record.id)
            tagText = existing.joined(separator: ", ")
            showingTagPrompt = true
        }
    }

    private func applyTags() {
        guard let record = currentRecord else { return }
        let tags = CrawlSettings.terms(from: tagText)
        Task {
            await database.setTags(ids: [record.id], tags: tags)
        }
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.largeTitle)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white)
        }
        .padding(16)
        .accessibilityLabel("Close")
    }

    @ViewBuilder
    private func page(for record: ImageRecord, size: CGSize) -> some View {
        Group {
            if let animated = animatedImages[record.id] {
                AnimatedImageView(animatedImage: animated)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .contentShape(Rectangle())
            } else if let image = images[record.id] {
                ZoomableImage(image: image, containerSize: size, isZoomed: zoomBinding(for: record.id))
            } else if failed.contains(record.id) {
                VStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                    Text("The image could not be loaded.")
                }
                .foregroundStyle(.white)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: record.id) {
            await loadImage(for: record.id)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if let record = currentRecord {
                Text(record.url)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)

                HStack(spacing: 8) {
                    Button {
                        toggleStar(for: record)
                    } label: {
                        Label(starred.contains(record.id) ? "Remove star" : "Star image", systemImage: starred.contains(record.id) ? "star.fill" : "star")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .accessibilityLabel(starred.contains(record.id) ? "Remove star" : "Star image")

                    Button {
                        saveToPhotos()
                    } label: {
                        Label(savedNotice ? "Saved" : "Save", systemImage: savedNotice ? "checkmark" : "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .disabled(images[record.id] == nil)

                    if let shareURL = shareFiles[record.id] {
                        ShareLink(item: shareURL) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }

                    if let pageURL = sourcePageURL(for: record) {
                        Button {
                            browserTarget = BrowserTarget(url: pageURL)
                        } label: {
                            Label("Open source page", systemImage: "globe")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .accessibilityLabel("Open source page")
                    }

                    Button {
                        showingInfo = true
                    } label: {
                        Label("Image details", systemImage: "info.circle")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .accessibilityLabel("Image details")
                }
                .padding(.horizontal, 16)

                Text("\(positionText(for: record)) · \(record.width) × \(record.height) · \(byteText(for: record))")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background(Color.black.opacity(0.55))
    }

    private var currentRecord: ImageRecord? {
        let id = currentID ?? initialID
        return records.first { $0.id == id } ?? records.first
    }

    private func positionText(for record: ImageRecord) -> String {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return "" }
        return "\(index + 1) of \(records.count)"
    }

    private func byteText(for record: ImageRecord) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file)
    }

    private func zoomBinding(for id: Int64) -> Binding<Bool> {
        Binding(
            get: { zoomedID == id },
            set: { isOn in
                if isOn {
                    zoomedID = id
                } else if zoomedID == id {
                    zoomedID = nil
                }
            }
        )
    }

    private func sourcePageURL(for record: ImageRecord) -> URL? {
        let trimmed = record.sourcePage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    private func loadImage(for id: Int64) async {
        if images[id] != nil || failed.contains(id) { return }
        guard let data = await database.imageData(id: id) else {
            failed.insert(id)
            return
        }
        if let animated = ImageDecoding.animatedImage(from: data) {
            animatedImages[id] = animated
            images[id] = animated
        } else {
            guard let decoded = UIImage(data: data) else {
                failed.insert(id)
                return
            }
            images[id] = decoded
        }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("crawl-\(id).\(ImageViewer.fileExtension(for: data))")
        if (try? data.write(to: fileURL)) != nil {
            shareFiles[id] = fileURL
        }
    }

    private func toggleStar(for record: ImageRecord) {
        let newValue = !starred.contains(record.id)
        if newValue {
            starred.insert(record.id)
        } else {
            starred.remove(record.id)
        }
        Task {
            await database.setFavourite(ids: [record.id], value: newValue)
        }
    }

    private func saveToPhotos() {
        guard let record = currentRecord, let image = images[record.id] else { return }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        savedNotice = true
    }

    private static func fileExtension(for data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if data.starts(with: Array("GIF8".utf8)) { return "gif" }
        if data.starts(with: [0x52, 0x49, 0x46, 0x46]) { return "webp" }
        return "jpg"
    }
}

/// Shows an animated UIImage (a multi-frame GIF) fitted to its frame and playing
/// while the page is on screen.
struct AnimatedImageView: UIViewRepresentable {
    let animatedImage: UIImage

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        view.backgroundColor = .clear
        view.image = animatedImage
        view.startAnimating()
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        if uiView.image !== animatedImage {
            uiView.image = animatedImage
            uiView.startAnimating()
        }
    }
}

/// One page of the pager: a fitted image that can be pinched and, once zoomed,
/// dragged around within the page.
struct ZoomableImage: View {
    let image: UIImage
    let containerSize: CGSize
    @Binding var isZoomed: Bool

    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .scaleEffect(scale)
            .offset(offset)
            .frame(width: containerSize.width, height: containerSize.height)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(magnifyGesture)
            .gesture(dragGesture, including: scale > 1 ? .gesture : .none)
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let proposed = baseScale * value.magnification
                let clamped = min(max(proposed, 1), 6)
                scale = clamped
                if clamped <= 1 {
                    offset = .zero
                }
                isZoomed = clamped > 1.01
            }
            .onEnded { _ in
                if scale <= 1.01 {
                    scale = 1
                    baseScale = 1
                    offset = .zero
                    baseOffset = .zero
                    isZoomed = false
                } else {
                    clampOffset()
                    baseScale = scale
                    baseOffset = offset
                    isZoomed = true
                }
            }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(width: baseOffset.width + value.translation.width,
                                height: baseOffset.height + value.translation.height)
                clampOffset()
            }
            .onEnded { _ in
                baseOffset = offset
            }
    }

    private func clampOffset() {
        let maxX = max(0, (containerSize.width * (scale - 1)) / 2)
        let maxY = max(0, (containerSize.height * (scale - 1)) / 2)
        offset = CGSize(width: min(max(offset.width, -maxX), maxX),
                        height: min(max(offset.height, -maxY), maxY))
    }
}
