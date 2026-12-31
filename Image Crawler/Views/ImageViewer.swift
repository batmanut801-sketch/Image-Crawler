//
//  ImageViewer.swift
//  Image Crawler
//

import SwiftUI

struct ImageViewer: View {
    let record: ImageRecord
    let database: SessionDatabase

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var shareURL: URL?
    @State private var savedNotice = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(.vertical, 72)
            } else if isLoading {
                ProgressView()
                    .tint(.white)
            } else {
                Text("The image could not be loaded.")
                    .foregroundStyle(.white)
            }
        }
        .overlay(alignment: .topTrailing) {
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
        .overlay(alignment: .bottom) {
            bottomBar
        }
        .task { await load() }
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            Text(record.url)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            HStack(spacing: 12) {
                Button {
                    saveToPhotos()
                } label: {
                    Label(savedNotice ? "Saved" : "Save", systemImage: savedNotice ? "checkmark" : "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .disabled(image == nil)

                if let shareURL {
                    ShareLink(item: shareURL) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            }
            .padding(.horizontal, 16)

            Text("\(record.width) × \(record.height) · \(byteText)")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background(Color.black.opacity(0.55))
    }

    private var byteText: String {
        ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file)
    }

    private func saveToPhotos() {
        guard let image else { return }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        savedNotice = true
    }

    private func load() async {
        guard let data = await database.imageData(id: record.id) else {
            isLoading = false
            return
        }
        image = UIImage(data: data)
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("crawl-\(record.id).\(fileExtension(for: data))")
        if (try? data.write(to: fileURL)) != nil {
            shareURL = fileURL
        }
        isLoading = false
    }

    private func fileExtension(for data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if data.starts(with: Array("GIF8".utf8)) { return "gif" }
        if data.starts(with: [0x52, 0x49, 0x46, 0x46]) { return "webp" }
        return "jpg"
    }
}
