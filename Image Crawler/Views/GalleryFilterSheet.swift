//
//  GalleryFilterSheet.swift
//  Image Crawler
//
//  A shared filter for the image galleries: the formats to keep and the
//  smallest width, height or file size an image may have. The sheet edits the
//  filter, the chip bar shows what is active and removes single filters, and
//  the store keeps each gallery's choice for as long as the app is open.
//

import SwiftUI

enum GalleryImageFormat: String, CaseIterable, Identifiable {
    case jpeg = "JPEG"
    case png = "PNG"
    case gif = "GIF"
    case webp = "WebP"
    case svg = "SVG"

    var id: String { rawValue }

    /// Works the format out from the stored label, falling back to the image's
    /// address, so an image saved without a useful MIME type still matches.
    static func detect(label: String?, url: String) -> GalleryImageFormat? {
        switch (label ?? "").uppercased() {
        case "JPEG", "JPG": return .jpeg
        case "PNG": return .png
        case "GIF": return .gif
        case "WEBP": return .webp
        case "SVG": return .svg
        default: break
        }
        let pathExtension = URL(string: url)?.pathExtension.lowercased() ?? ""
        switch pathExtension {
        case "jpg", "jpeg": return .jpeg
        case "png": return .png
        case "gif": return .gif
        case "webp": return .webp
        case "svg": return .svg
        default: return nil
        }
    }
}

enum GalleryFilterChip: Identifiable, Equatable {
    case format(GalleryImageFormat)
    case minWidth(Int)
    case minHeight(Int)
    case minSize(Int)

    var id: String {
        switch self {
        case .format(let format): return "format-\(format.rawValue)"
        case .minWidth: return "min-width"
        case .minHeight: return "min-height"
        case .minSize: return "min-size"
        }
    }

    var title: String {
        switch self {
        case .format(let format): return format.rawValue
        case .minWidth(let width): return "Width ≥ \(width) px"
        case .minHeight(let height): return "Height ≥ \(height) px"
        case .minSize(let kilobytes): return "Size ≥ \(kilobytes) KB"
        }
    }

    var systemImage: String {
        switch self {
        case .format: return "photo"
        case .minWidth, .minHeight: return "arrow.up.left.and.arrow.down.right"
        case .minSize: return "internaldrive"
        }
    }
}

struct GalleryFilter: Equatable {
    var formats: Set<GalleryImageFormat> = []
    var minWidth: Int = 0
    var minHeight: Int = 0
    var minSizeKB: Int = 0

    var isEmpty: Bool {
        formats.isEmpty && minWidth == 0 && minHeight == 0 && minSizeKB == 0
    }

    func matches(_ record: ImageRecord, formatLabel: String?) -> Bool {
        if minWidth > 0 && record.width < minWidth { return false }
        if minHeight > 0 && record.height < minHeight { return false }
        if minSizeKB > 0 && record.byteSize < minSizeKB * 1024 { return false }
        if !formats.isEmpty {
            guard let format = GalleryImageFormat.detect(label: formatLabel, url: record.url),
                  formats.contains(format) else { return false }
        }
        return true
    }

    var chips: [GalleryFilterChip] {
        var result: [GalleryFilterChip] = []
        for format in GalleryImageFormat.allCases where formats.contains(format) {
            result.append(.format(format))
        }
        if minWidth > 0 { result.append(.minWidth(minWidth)) }
        if minHeight > 0 { result.append(.minHeight(minHeight)) }
        if minSizeKB > 0 { result.append(.minSize(minSizeKB)) }
        return result
    }

    mutating func remove(_ chip: GalleryFilterChip) {
        switch chip {
        case .format(let format): formats.remove(format)
        case .minWidth: minWidth = 0
        case .minHeight: minHeight = 0
        case .minSize: minSizeKB = 0
        }
    }
}

/// Keeps each gallery's filter for as long as the app stays open.
final class GalleryFilterStore {
    static let shared = GalleryFilterStore()

    private var filters: [String: GalleryFilter] = [:]

    private init() {}

    func filter(for key: String) -> GalleryFilter {
        filters[key] ?? GalleryFilter()
    }

    func set(_ filter: GalleryFilter, for key: String) {
        if filter.isEmpty {
            filters.removeValue(forKey: key)
        } else {
            filters[key] = filter
        }
    }
}

struct GalleryFilterSheet: View {
    @Binding var filter: GalleryFilter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(GalleryImageFormat.allCases) { format in
                        Button {
                            toggle(format)
                        } label: {
                            HStack {
                                Text(format.rawValue)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 8)
                                if filter.formats.contains(format) {
                                    Image(systemName: "checkmark")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(format.rawValue)\(filter.formats.contains(format) ? ", chosen" : "")")
                    }
                } header: {
                    Text("Format")
                } footer: {
                    Text("With no format chosen every format is shown.")
                }

                Section {
                    Stepper(value: $filter.minWidth, in: 0...8000, step: 100) {
                        minimumRow("Min width", value: filter.minWidth == 0 ? "Off" : "\(filter.minWidth) px")
                    }
                    Stepper(value: $filter.minHeight, in: 0...8000, step: 100) {
                        minimumRow("Min height", value: filter.minHeight == 0 ? "Off" : "\(filter.minHeight) px")
                    }
                    Stepper(value: $filter.minSizeKB, in: 0...20000, step: 50) {
                        minimumRow("Min file size", value: filter.minSizeKB == 0 ? "Off" : "\(filter.minSizeKB) KB")
                    }
                } header: {
                    Text("Minimum size")
                }
            }
            .navigationTitle("Filter images")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") {
                        filter = GalleryFilter()
                    }
                    .disabled(filter.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func toggle(_ format: GalleryImageFormat) {
        if filter.formats.contains(format) {
            filter.formats.remove(format)
        } else {
            filter.formats.insert(format)
        }
    }

    private func minimumRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

/// The active filters shown above a gallery grid, each with its own remove
/// button.
struct GalleryFilterChipBar: View {
    @Binding var filter: GalleryFilter
    @Environment(\.appAccentColor) private var accent

    var body: some View {
        if !filter.chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(filter.chips) { chip in
                        Button {
                            filter.remove(chip)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: chip.systemImage)
                                    .font(.caption2)
                                Text(chip.title)
                                    .font(.footnote.weight(.medium))
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(accent.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(chip.title) filter")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
        }
    }
}
