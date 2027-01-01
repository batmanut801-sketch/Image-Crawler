//
//  TrimSmallImagesSheet.swift
//  Image Crawler
//
//  Chooses minimum width, height and file size for a session's images, says
//  how many fall below them and moves those images to recently deleted.
//

import SwiftUI

struct TrimSmallImagesSheet: View {
    let records: [ImageRecord]
    let onTrim: ([Int64]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent

    @State private var minWidth = 300
    @State private var minHeight = 300
    @State private var minSizeKB = 50
    @State private var confirming = false

    private var matchingIDs: [Int64] {
        records.filter { record in
            if minWidth > 0 && record.width < minWidth { return true }
            if minHeight > 0 && record.height < minHeight { return true }
            if minSizeKB > 0 && record.byteSize < minSizeKB * 1024 { return true }
            return false
        }.map { $0.id }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $minWidth, in: 0...8000, step: 100) {
                        row("Min width", value: minWidth == 0 ? "Off" : "\(minWidth) px")
                    }
                    Stepper(value: $minHeight, in: 0...8000, step: 100) {
                        row("Min height", value: minHeight == 0 ? "Off" : "\(minHeight) px")
                    }
                    Stepper(value: $minSizeKB, in: 0...20000, step: 50) {
                        row("Min file size", value: minSizeKB == 0 ? "Off" : "\(minSizeKB) KB")
                    }
                } header: {
                    Text("Minimums")
                } footer: {
                    Text("Images below any of these minimums are moved to the session's recently deleted list, where they can be restored.")
                }

                Section {
                    Text(countText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(matchingIDs.isEmpty ? Color.secondary : accent)
                }
            }
            .navigationTitle("Trim small images")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(matchingIDs.count == 0 ? "Trim" : "Trim \(matchingIDs.count)") {
                        confirming = true
                    }
                    .fontWeight(.semibold)
                    .disabled(matchingIDs.isEmpty)
                }
            }
            .confirmationDialog(
                trimTitle,
                isPresented: $confirming,
                titleVisibility: .visible
            ) {
                Button("Move to recently deleted", role: .destructive) {
                    let ids = matchingIDs
                    dismiss()
                    onTrim(ids)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("They are kept in the session's recently deleted list and can be restored from there.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var countText: String {
        if records.isEmpty {
            return "This session has no images."
        }
        let count = matchingIDs.count
        if count == 0 {
            return "No images fall below these minimums."
        }
        return count == 1
            ? "1 of \(records.count) image falls below these minimums."
            : "\(count) of \(records.count) images fall below these minimums."
    }

    private var trimTitle: String {
        let count = matchingIDs.count
        return count == 1 ? "Move 1 image to recently deleted?" : "Move \(count) images to recently deleted?"
    }

    private func row(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}
