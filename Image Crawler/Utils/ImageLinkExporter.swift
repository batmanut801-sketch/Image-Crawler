//
//  ImageLinkExporter.swift
//  Image Crawler
//
//  Writes a session's image links as a plain text file: one URL per line,
//  with each image's dimensions and tags as comment lines above it.
//

import Foundation

enum ImageLinkExportError: Error, LocalizedError {
    case noImages
    case failed

    var errorDescription: String? {
        switch self {
        case .noImages:
            return "This session has no images to export."
        case .failed:
            return "Could not write the addresses file."
        }
    }
}

enum ImageLinkExporter {
    static func export(sessionName: String, records: [ImageRecord], tagsByImage: [Int64: [String]]) throws -> URL {
        guard !records.isEmpty else { throw ImageLinkExportError.noImages }
        let title = sessionName.trimmingCharacters(in: .whitespacesAndNewlines)

        var lines: [String] = []
        if !title.isEmpty {
            lines.append("# \(title) — \(records.count) image\(records.count == 1 ? "" : "s")")
            lines.append("")
        }
        for record in records {
            if record.width > 0 && record.height > 0 {
                lines.append("# \(record.width)×\(record.height)")
            }
            let tags = (tagsByImage[record.id] ?? []).sorted()
            if !tags.isEmpty {
                lines.append("# Tags: \(tags.joined(separator: ", "))")
            }
            lines.append(record.url)
            lines.append("")
        }

        let text = lines.joined(separator: "\n")
        let fileManager = FileManager.default
        let cleaned = sanitizedName(title)
        let name = cleaned.isEmpty ? "image-links.txt" : "image-links-\(cleaned).txt"
        let destination = fileManager.temporaryDirectory.appendingPathComponent(name)
        do {
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try Data(text.utf8).write(to: destination, options: .atomic)
        } catch {
            throw ImageLinkExportError.failed
        }
        return destination
    }

    private static func sanitizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }
}
