//
//  CompareView.swift
//  Image Crawler
//
//  Two chosen images shown side by side, equal panes, no zoom, with captions
//  and swap and close controls in the shared bottom bar.
//

import SwiftUI
import UIKit

struct ComparePair: Identifiable, Hashable {
    let first: ImageRecord
    let second: ImageRecord

    var id: String { "\(first.id)-\(second.id)" }
}

struct CompareView: View {
    let first: ImageRecord
    let second: ImageRecord
    let database: SessionDatabase

    @Environment(\.dismiss) private var dismiss
    @State private var images: [Int64: UIImage] = [:]
    @State private var swapped = false

    private var leftRecord: ImageRecord { swapped ? second : first }
    private var rightRecord: ImageRecord { swapped ? first : second }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                pane(for: leftRecord)
                Rectangle()
                    .fill(Color.white.opacity(0.25))
                    .frame(width: 1)
                pane(for: rightRecord)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomBar
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Compare")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task { await load() }
    }

    private func pane(for record: ImageRecord) -> some View {
        Group {
            if let image = images[record.id] {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(8)
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                caption(for: leftRecord)
                caption(for: rightRecord)
            }
            .padding(.horizontal, 16)

            HStack(spacing: 12) {
                Button {
                    swapped.toggle()
                } label: {
                    Label("Swap", systemImage: "arrow.left.arrow.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.white)

                Button {
                    dismiss()
                } label: {
                    Label("Close", systemImage: "xmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background(Color.black.opacity(0.6))
    }

    private func caption(for record: ImageRecord) -> some View {
        Text("\(record.width) × \(record.height) · \(ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file))")
            .font(.caption)
            .foregroundStyle(.white.opacity(0.85))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private func load() async {
        guard images.isEmpty else { return }
        for record in [first, second] {
            if let data = await database.imageData(id: record.id), let image = UIImage(data: data) {
                images[record.id] = image
            }
        }
    }
}
