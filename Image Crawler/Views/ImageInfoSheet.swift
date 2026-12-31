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

    @Environment(\.dismiss) private var dismiss
    @State private var copiedTitle: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Image details") {
                    infoRow(title: "Address", value: record.url)
                    infoRow(title: "Source page", value: record.sourcePage.isEmpty ? "No source page saved" : record.sourcePage, copyValue: record.sourcePage)
                    infoRow(title: "Dimensions", value: "\(record.width) × \(record.height) px", copyValue: "\(record.width) × \(record.height)")
                    infoRow(title: "File size", value: ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file), copyValue: ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file))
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
        }
    }

    private func infoRow(title: String, value: String, copyValue: String? = nil) -> some View {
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
}
