//
//  RecentlyDeletedView.swift
//  Image Crawler
//
//  Images deleted from a session, kept so they can be restored.
//

import SwiftUI
import UIKit

struct RecentlyDeletedView: View {
    enum DeletedSort: String, CaseIterable, Identifiable {
        case newest = "Newest deleted"
        case oldest = "Oldest deleted"
        case largest = "Largest file"

        var id: String { rawValue }
    }

    let database: SessionDatabase
    let onRestored: () -> Void

    @State private var records: [DeletedImageRecord] = []
    @State private var isLoading = true
    @State private var workingID: Int64?
    @State private var searchText = ""
    @State private var sort: DeletedSort = .newest

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredRecords: [DeletedImageRecord] {
        let matches: [DeletedImageRecord]
        if query.isEmpty {
            matches = records
        } else {
            matches = records.filter { record in
                record.url.lowercased().contains(query) || record.sourcePage.lowercased().contains(query)
            }
        }
        switch sort {
        case .newest:
            return matches.sorted { lhs, rhs in
                if lhs.deletedAt != rhs.deletedAt { return lhs.deletedAt > rhs.deletedAt }
                return lhs.id > rhs.id
            }
        case .oldest:
            return matches.sorted { lhs, rhs in
                if lhs.deletedAt != rhs.deletedAt { return lhs.deletedAt < rhs.deletedAt }
                return lhs.id < rhs.id
            }
        case .largest:
            return matches.sorted { lhs, rhs in
                if lhs.byteSize != rhs.byteSize { return lhs.byteSize > rhs.byteSize }
                return lhs.deletedAt > rhs.deletedAt
            }
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if records.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    if filteredRecords.isEmpty {
                        VStack(spacing: 12) {
                            Text("No deleted image matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            Button("Clear search") {
                                searchText = ""
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 32)
                        Spacer(minLength: 0)
                    } else {
                        List {
                            ForEach(filteredRecords) { record in
                                row(record)
                            }
                        }
                        .listStyle(.insetGrouped)
                        .scrollContentBackground(.hidden)
                    }
                }
            }
        }
        .navigationTitle("Recently deleted")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !records.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(DeletedSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort deleted images")
                }
            }
            if !filteredRecords.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear all") {
                        clearAll()
                    }
                }
            }
        }
        .task { await load() }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search deleted images", text: $searchText)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Nothing deleted")
                .font(.headline)
            Text("Images you delete from this session are kept here so you can restore them.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private func row(_ record: DeletedImageRecord) -> some View {
        HStack(spacing: 12) {
            thumbnail(record)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(record.width) × \(record.height)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Text(ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Restore") {
                restore(record)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(workingID != nil)
        }
        .padding(.vertical, 2)
    }

    private func thumbnail(_ record: DeletedImageRecord) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(.tertiarySystemFill))
            if let image = UIImage(data: record.thumbData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func load() async {
        records = await database.deletedImages()
        isLoading = false
    }

    private func restore(_ record: DeletedImageRecord) {
        guard workingID == nil else { return }
        workingID = record.id
        Task { @MainActor in
            await database.restoreDeletedImage(id: record.id)
            records = await database.deletedImages()
            workingID = nil
            onRestored()
        }
    }

    private func clearAll() {
        guard workingID == nil else { return }
        Task { @MainActor in
            await database.clearDeletedImages()
            records = await database.deletedImages()
            onRestored()
        }
    }
}
