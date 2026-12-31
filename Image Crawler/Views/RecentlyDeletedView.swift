//
//  RecentlyDeletedView.swift
//  Image Crawler
//
//  Images deleted from a session, kept so they can be restored.
//

import SwiftUI
import UIKit

struct RecentlyDeletedView: View {
    let database: SessionDatabase
    let onRestored: () -> Void

    @State private var records: [DeletedImageRecord] = []
    @State private var isLoading = true
    @State private var workingID: Int64?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if isLoading {
                ProgressView()
            } else if records.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(records) { record in
                        row(record)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle("Recently deleted")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !records.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear all") {
                        clearAll()
                    }
                }
            }
        }
        .task { await load() }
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
