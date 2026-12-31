//
//  ImageInfoSheet.swift
//  Image Crawler
//
//  Details for one saved image, with a copy button on every value.
//

import SwiftUI
import UIKit

struct ImageInfoSheet: View {
    let record: ImageRecord
    let database: SessionDatabase
    let onOpenInBrowser: (URL) -> Void

    @Environment(\.appAccentColor) private var accent
    @Environment(\.dismiss) private var dismiss
    @State private var copiedTitle: String?
    @State private var tags: [String] = []
    @State private var tagsLoaded = false
    @State private var newTagText = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Image details") {
                    infoRow(title: "Address", value: record.url, openURL: webURL(record.url))
                    infoRow(title: "Source page", value: record.sourcePage.isEmpty ? "No source page saved" : record.sourcePage, copyValue: record.sourcePage)
                    infoRow(title: "Dimensions", value: "\(record.width) × \(record.height) px", copyValue: "\(record.width) × \(record.height)")
                    infoRow(title: "File size", value: ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file), copyValue: ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file))
                }
                Section("Tags") {
                    if !tagsLoaded {
                        ProgressView()
                    } else if tags.isEmpty {
                        Text("No tags yet. Add one below.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(tags, id: \.self) { tag in
                                    HStack(spacing: 4) {
                                        Text(tag)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(accent)
                                        Button {
                                            removeTag(tag)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(accent)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Remove \(tag)")
                                    }
                                    .padding(.leading, 10)
                                    .padding(.trailing, 7)
                                    .padding(.vertical, 5)
                                    .background(accent.opacity(0.15), in: Capsule())
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    HStack(spacing: 8) {
                        TextField("Add tags, comma separated", text: $newTagText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit {
                                addTags()
                            }
                        Button("Add") {
                            addTags()
                        }
                        .buttonStyle(.borderless)
                        .disabled(newTagText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Image details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .task {
                tags = await database.tags(for: record.id)
                tagsLoaded = true
            }
        }
    }

    private func addTags() {
        let added = CrawlSettings.terms(from: newTagText)
        guard !added.isEmpty else { return }
        let merged = tags + added
        newTagText = ""
        Task { @MainActor in
            await database.setTags(ids: [record.id], tags: merged)
            tags = await database.tags(for: record.id)
        }
    }

    private func removeTag(_ tag: String) {
        let remaining = tags.filter { $0 != tag }
        Task { @MainActor in
            await database.setTags(ids: [record.id], tags: remaining)
            tags = await database.tags(for: record.id)
        }
    }

    private func infoRow(title: String, value: String, copyValue: String? = nil, openURL: URL? = nil) -> some View {
        let clipboardValue = copyValue ?? value
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.footnote)
                    .textSelection(.enabled)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if let openURL {
                Button {
                    dismiss()
                    onOpenInBrowser(openURL)
                } label: {
                    Image(systemName: "globe")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Open in browser")
            }
            Button {
                UIPasteboard.general.string = clipboardValue
                copiedTitle = title
                Task {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if copiedTitle == title {
                        copiedTitle = nil
                    }
                }
            } label: {
                Image(systemName: copiedTitle == title ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .disabled(clipboardValue.isEmpty)
            .accessibilityLabel("Copy \(title)")
        }
    }

    private func webURL(_ string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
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
}
