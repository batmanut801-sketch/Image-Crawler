//
//  SessionTagsView.swift
//  Image Crawler
//
//  Every tag of one session, with renaming and deleting applied to all the
//  images that carry the tag.
//

import SwiftUI

struct SessionTagCount: Identifiable {
    let tag: String
    let count: Int

    var id: String { tag }
}

struct SessionTagsView: View {
    let database: SessionDatabase
    let onChanged: () -> Void

    @State private var tags: [SessionTagCount] = []
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var renamingTag: SessionTagCount?
    @State private var renameText = ""
    @State private var tagToDelete: SessionTagCount?
    @State private var sharePayload: SharePayload?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if tags.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(tags) { item in
                        row(item)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle("Tags")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !tags.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareTags()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share tags")
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .task { await load() }
        .alert("Rename tag", isPresented: renameAlertBinding, presenting: renamingTag) { item in
            TextField("New label", text: $renameText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save") {
                commitRename(item)
            }
            Button("Cancel", role: .cancel) {
                renamingTag = nil
            }
        } message: { item in
            Text("The new label is applied to every image carrying “\(item.tag)”.")
        }
        .alert("Delete tag?", isPresented: deleteAlertBinding, presenting: tagToDelete) { item in
            Button("Delete", role: .destructive) {
                delete(item)
            }
            Button("Cancel", role: .cancel) {
                tagToDelete = nil
            }
        } message: { item in
            Text("“\(item.tag)” is removed from \(item.count) \(item.count == 1 ? "image" : "images").")
        }
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(get: { renamingTag != nil }, set: { if !$0 { renamingTag = nil } })
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(get: { tagToDelete != nil }, set: { if !$0 { tagToDelete = nil } })
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tag")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No tags yet")
                .font(.headline)
            Text("Tags added to images in this session are listed here so they can be renamed or deleted.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private func row(_ item: SessionTagCount) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.tag)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(item.count) \(item.count == 1 ? "image" : "images")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button {
                renameText = item.tag
                renamingTag = item
            } label: {
                Image(systemName: "pencil")
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Rename \(item.tag)")
            Button {
                tagToDelete = item
            } label: {
                Image(systemName: "trash")
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .accessibilityLabel("Delete \(item.tag)")
        }
        .padding(.vertical, 2)
        .disabled(isWorking)
    }

    private func load() async {
        tags = await loadTags()
        isLoading = false
    }

    private func shareTags() {
        guard !tags.isEmpty else { return }
        let lines = tags.map { item in
            "\(item.tag) — \(item.count) \(item.count == 1 ? "image" : "images")"
        }
        let text = lines.joined(separator: "\n")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("session-tags.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func loadTags() async -> [SessionTagCount] {
        let counts = await database.tagCounts()
        return counts.map { SessionTagCount(tag: $0.tag, count: $0.count) }
    }

    private func commitRename(_ item: SessionTagCount) {
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        renamingTag = nil
        guard !newName.isEmpty, newName != item.tag, !isWorking else { return }
        isWorking = true
        Task { @MainActor in
            _ = await database.renameTag(item.tag, to: newName)
            tags = await loadTags()
            isWorking = false
            onChanged()
        }
    }

    private func delete(_ item: SessionTagCount) {
        tagToDelete = nil
        guard !isWorking else { return }
        isWorking = true
        Task { @MainActor in
            _ = await database.deleteTag(item.tag)
            tags = await loadTags()
            isWorking = false
            onChanged()
        }
    }
}
