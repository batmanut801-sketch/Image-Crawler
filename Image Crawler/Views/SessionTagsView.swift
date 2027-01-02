//
//  SessionTagsView.swift
//  Image Crawler
//
//  Every tag of one session, with renaming and deleting applied to all the
//  images that carry the tag.
//

import SwiftUI
import UIKit

struct SessionTagCount: Identifiable {
    let tag: String
    let count: Int

    var id: String { tag }
}

struct SessionTagsView: View {
    enum TagSort: String, CaseIterable, Identifiable {
        case name = "Name A–Z"
        case mostImages = "Most images"

        var id: String { rawValue }
    }

    let database: SessionDatabase
    let onChanged: () -> Void
    var onOpenTag: ((String) -> Void)? = nil

    @State private var tags: [SessionTagCount] = []
    @State private var sort: TagSort = .name
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var renamingTag: SessionTagCount?
    @State private var renameText = ""
    @State private var tagToDelete: SessionTagCount?
    @State private var sharePayload: SharePayload?
    @State private var searchText = ""
    @State private var copiedNotice: String?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if tags.isEmpty {
                emptyState
            } else if visibleTags.isEmpty {
                ContentUnavailableView {
                    Label("No matches", systemImage: "tag")
                } description: {
                    Text("No tag matches “\(query)”.")
                } actions: {
                    Button("Clear search") {
                        searchText = ""
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    ForEach(visibleTags) { item in
                        row(item)
                            .contextMenu {
                                Button {
                                    copyTag(item.tag)
                                } label: {
                                    Label("Copy tag", systemImage: "doc.on.doc")
                                }
                            }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .overlay(alignment: .bottom) {
            if let copiedNotice {
                Text(copiedNotice)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .navigationTitle("Tags")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search tags")
        .toolbar {
            if !tags.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(TagSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort tags")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportCSV()
                    } label: {
                        Image(systemName: "tablecells")
                    }
                    .disabled(visibleTags.isEmpty)
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copySummary()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .disabled(visibleTags.isEmpty)
                    .accessibilityLabel("Copy summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareTags()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(visibleTags.isEmpty)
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

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var visibleTags: [SessionTagCount] {
        guard !query.isEmpty else { return sortedTags }
        return sortedTags.filter { $0.tag.lowercased().contains(query) }
    }

    private var sortedTags: [SessionTagCount] {
        switch sort {
        case .name:
            return tags.sorted { $0.tag.localizedCaseInsensitiveCompare($1.tag) == .orderedAscending }
        case .mostImages:
            return tags.sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag < $1.tag }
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
            Button {
                AppLog.log("Opened session images for tag “\(item.tag)”")
                onOpenTag?(item.tag)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.tag)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(item.count) \(item.count == 1 ? "image" : "images")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show images tagged \(item.tag)")
            .accessibilityHint("Opens this session's images filtered to this tag")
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

    private func copyTag(_ tag: String) {
        guard !tag.isEmpty else { return }
        UIPasteboard.general.string = tag
        let message = "Tag copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func copySummary() {
        let listed = visibleTags
        guard !listed.isEmpty else { return }
        let text = listed.map { item in
            "\(item.tag) — \(item.count) \(item.count == 1 ? "image" : "images")"
        }.joined(separator: "\n")
        UIPasteboard.general.string = text
        let message = "Copied \(listed.count) \(listed.count == 1 ? "tag" : "tags")"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func shareTags() {
        let listed = visibleTags
        guard !listed.isEmpty else { return }
        let lines = listed.map { item in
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

    private func exportCSV() {
        let listed = visibleTags
        guard !listed.isEmpty else { return }
        var lines: [[String]] = [["Tag", "Images"]]
        for item in listed {
            lines.append([item.tag, "\(item.count)"])
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("session-tags.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func loadTags() async -> [SessionTagCount] {
        let counts = await database.tagCounts()
        return counts.map { SessionTagCount(tag: $0.tag, count: $0.count) }
    }

    private func commitRename(_ item: SessionTagCount) {
        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        renamingTag = nil
        guard !newName.isEmpty, newName != item.tag, !isWorking else { return }
        AppLog.log("Renaming tag “\(item.tag)” to “\(newName)”")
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
        AppLog.log("Deleting tag “\(item.tag)” from the session")
        isWorking = true
        Task { @MainActor in
            _ = await database.deleteTag(item.tag)
            tags = await loadTags()
            isWorking = false
            onChanged()
        }
    }
}
