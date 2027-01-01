//
//  TrimSmallImagesSheet.swift
//  Image Crawler
//
//  Chooses minimum width, height and file size for the images of one session
//  or every session, says how many fall below them and moves those images to
//  recently deleted.
//

import SwiftUI

struct TrimSource: Identifiable {
    let id: String
    let name: String
    let records: [ImageRecord]
}

struct TrimSmallImagesSheet: View {
    let sources: [TrimSource]
    let onTrim: ([(sessionID: String, ids: [Int64])]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent

    @State private var minWidth: Int
    @State private var minHeight: Int
    @State private var minSizeKB: Int
    @State private var confirming = false

    init(sources: [TrimSource], onTrim: @escaping ([(sessionID: String, ids: [Int64])]) -> Void) {
        self.sources = sources
        self.onTrim = onTrim
        let saved = TrimThresholdStore.current
        _minWidth = State(initialValue: saved.minWidth)
        _minHeight = State(initialValue: saved.minHeight)
        _minSizeKB = State(initialValue: saved.minSizeKB)
    }

    private var totalRecordCount: Int {
        sources.reduce(0) { $0 + $1.records.count }
    }

    private var matching: [(sessionID: String, ids: [Int64])] {
        sources.compactMap { source in
            let ids = source.records.filter { record in
                if minWidth > 0 && record.width < minWidth { return true }
                if minHeight > 0 && record.height < minHeight { return true }
                if minSizeKB > 0 && record.byteSize < minSizeKB * 1024 { return true }
                return false
            }.map { $0.id }
            return ids.isEmpty ? nil : (sessionID: source.id, ids: ids)
        }
    }

    private var matchingCount: Int {
        matching.reduce(0) { $0 + $1.ids.count }
    }

    private var isSingleSession: Bool {
        sources.count <= 1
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
                    Text(isSingleSession
                         ? "Images below any of these minimums are moved to the session's recently deleted list, where they can be restored."
                         : "Images below any of these minimums are moved to each session's recently deleted list, where they can be restored.")
                }

                Section {
                    Text(countText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(matchingCount == 0 ? Color.secondary : accent)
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
                    Button(matchingCount == 0 ? "Trim" : "Trim \(matchingCount)") {
                        confirming = true
                    }
                    .fontWeight(.semibold)
                    .disabled(matchingCount == 0)
                }
            }
            .confirmationDialog(
                trimTitle,
                isPresented: $confirming,
                titleVisibility: .visible
            ) {
                Button("Move to recently deleted", role: .destructive) {
                    let results = matching
                    TrimThresholdStore.save(TrimThresholds(minWidth: minWidth, minHeight: minHeight, minSizeKB: minSizeKB))
                    dismiss()
                    onTrim(results)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(isSingleSession
                     ? "They are kept in the session's recently deleted list and can be restored from there."
                     : "They are kept in each session's recently deleted list and can be restored from there.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var countText: String {
        if totalRecordCount == 0 {
            return isSingleSession ? "This session has no images." : "There are no images to trim."
        }
        let count = matchingCount
        if count == 0 {
            return "No images fall below these minimums."
        }
        let noun = count == 1 ? "image falls" : "images fall"
        if isSingleSession {
            return "\(count) of \(totalRecordCount) \(noun) below these minimums."
        }
        let sessionCount = matching.count
        return "\(count) of \(totalRecordCount) \(noun) below these minimums across \(sessionCount) \(sessionCount == 1 ? "session" : "sessions")."
    }

    private var trimTitle: String {
        let count = matchingCount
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
