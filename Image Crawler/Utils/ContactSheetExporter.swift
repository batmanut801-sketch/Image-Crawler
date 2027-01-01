//
//  ContactSheetExporter.swift
//  Image Crawler
//
//  Builds a printable multi-page PDF contact sheet: a grid of thumbnails with
//  each image's index, dimensions, file size and source URL, under a header
//  naming the session and its date. Every page holds a fixed number of images.
//

import Foundation
import UIKit

struct ContactSheetSection {
    let sessionID: String
    let sessionName: String
    let sessionDate: Date
    let records: [ImageRecord]
}

enum ContactSheetPaper: String, CaseIterable, Identifiable {
    case a4 = "A4"
    case usLetter = "US Letter"

    var id: String { rawValue }

    /// Page size in points at 72 dpi.
    var pageSize: CGSize {
        switch self {
        case .a4: return CGSize(width: 595.2, height: 841.8)
        case .usLetter: return CGSize(width: 612, height: 792)
        }
    }
}

struct ContactSheetLayout: Equatable {
    var columns: Int
    var paper: ContactSheetPaper

    static let standard = ContactSheetLayout(columns: 3, paper: .a4)
    static let columnOptions = [2, 3, 4]
    static let rows = 4

    var imagesPerPage: Int {
        columns * ContactSheetLayout.rows
    }
}

enum ContactSheetError: Error, LocalizedError {
    case empty
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .empty:
            return "There are no images to put on a contact sheet."
        case .failed(let message):
            return message
        }
    }
}

enum ContactSheetExporter {
    private struct Entry {
        let index: Int
        let record: ImageRecord
    }

    private struct PagePlan {
        let sectionTitle: String
        let sessionDate: Date
        let entries: [Entry]
    }

    static func export(sections: [ContactSheetSection], documentTitle: String, filePrefix: String, layout: ContactSheetLayout = .standard) async throws -> URL {
        var plans: [PagePlan] = []
        var counter = 0
        for section in sections where !section.records.isEmpty {
            var start = 0
            let records = section.records
            while start < records.count {
                let end = min(start + layout.imagesPerPage, records.count)
                var entries: [Entry] = []
                for record in records[start..<end] {
                    counter += 1
                    entries.append(Entry(index: counter, record: record))
                }
                plans.append(PagePlan(sectionTitle: section.sessionName, sessionDate: section.sessionDate, entries: entries))
                start = end
            }
        }
        guard !plans.isEmpty else { throw ContactSheetError.empty }

        let exportedAt = Date()
        let title = documentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let data: Data = try await Task.detached(priority: .userInitiated) {
            try renderPDF(plans: plans, documentTitle: title, exportedAt: exportedAt, layout: layout)
        }.value

        let fileManager = FileManager.default
        let cleaned = sanitizedName(documentTitle)
        let archiveName = cleaned.isEmpty ? "\(filePrefix).pdf" : "\(filePrefix)-\(cleaned).pdf"
        let destination = fileManager.temporaryDirectory.appendingPathComponent(archiveName)
        do {
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try data.write(to: destination, options: .atomic)
        } catch {
            throw ContactSheetError.failed("Could not write the contact sheet PDF.")
        }
        return destination
    }

    // MARK: - Rendering

    private static func renderPDF(plans: [PagePlan], documentTitle: String, exportedAt: Date, layout: ContactSheetLayout) throws -> Data {
        let pageRect = CGRect(origin: .zero, size: layout.paper.pageSize)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: documentTitle.isEmpty ? "Contact sheet" : documentTitle,
            kCGPDFContextCreator as String: "Image Crawler"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)
        return renderer.pdfData { context in
            for (offset, plan) in plans.enumerated() {
                context.beginPage()
                drawPage(plan, pageNumber: offset + 1, totalPages: plans.count, exportedAt: exportedAt, layout: layout, in: pageRect)
            }
        }
    }

    private static func drawPage(_ plan: PagePlan, pageNumber: Int, totalPages: Int, exportedAt: Date, layout: ContactSheetLayout, in pageRect: CGRect) {
        let margin: CGFloat = 32
        let headerHeight: CGFloat = 54
        let footerHeight: CGFloat = 16
        let gap: CGFloat = 10
        let columns = max(1, layout.columns)
        let rows = ContactSheetLayout.rows
        let contentWidth = pageRect.width - margin * 2
        let contentRect = CGRect(
            x: margin,
            y: margin + headerHeight,
            width: contentWidth,
            height: pageRect.height - margin * 2 - headerHeight - footerHeight
        )
        let cellWidth = (contentRect.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let cellHeight = (contentRect.height - gap * CGFloat(rows - 1)) / CGFloat(rows)

        // Header: session name on the left, its date on the right.
        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: UIColor.black
        ]
        let captionAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 8.5, weight: .regular),
            .foregroundColor: UIColor.darkGray
        ]
        let dateAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10, weight: .medium),
            .foregroundColor: UIColor.darkGray
        ]
        let titleRect = CGRect(x: margin, y: margin, width: contentWidth - 130, height: 20)
        (plan.sectionTitle as NSString).draw(in: titleRect, withAttributes: titleAttributes)
        let dateText = formattedDate(plan.sessionDate)
        let dateSize = (dateText as NSString).size(withAttributes: dateAttributes)
        let dateRect = CGRect(x: pageRect.width - margin - dateSize.width, y: margin + 3, width: dateSize.width, height: 14)
        (dateText as NSString).draw(in: dateRect, withAttributes: dateAttributes)
        let caption = "Contact sheet · exported \(formattedDateTime(exportedAt))"
        (caption as NSString).draw(in: CGRect(x: margin, y: margin + 22, width: contentWidth, height: 12), withAttributes: captionAttributes)
        UIColor(white: 0.8, alpha: 1).setFill()
        UIBezierPath(rect: CGRect(x: margin, y: margin + headerHeight - 8, width: contentWidth, height: 0.6)).fill()

        // Cells: a thumbnail above its details.
        let infoAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 8.5, weight: .semibold),
            .foregroundColor: UIColor.black
        ]
        let urlAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 7, weight: .regular),
            .foregroundColor: UIColor.darkGray
        ]
        let cellTextHeight: CGFloat = 40

        for (position, entry) in plan.entries.enumerated() {
            let column = position % columns
            let row = position / columns
            let cell = CGRect(
                x: contentRect.minX + CGFloat(column) * (cellWidth + gap),
                y: contentRect.minY + CGFloat(row) * (cellHeight + gap),
                width: cellWidth,
                height: cellHeight
            )
            let thumbRect = CGRect(x: cell.minX, y: cell.minY, width: cell.width, height: max(20, cell.height - cellTextHeight - 4))
            UIColor(white: 0.95, alpha: 1).setFill()
            UIBezierPath(roundedRect: thumbRect, cornerRadius: 4).fill()
            if let image = UIImage(data: entry.record.thumbData), image.size.width > 0, image.size.height > 0 {
                image.draw(in: aspectFit(size: image.size, inside: thumbRect.insetBy(dx: 2, dy: 2)))
            }

            let record = entry.record
            let sizeText = ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file)
            let infoLine = "#\(entry.index) · \(record.width) × \(record.height) px · \(sizeText)"
            let infoRect = CGRect(x: cell.minX, y: thumbRect.maxY + 5, width: cell.width, height: 11)
            (infoLine as NSString).draw(in: infoRect, withAttributes: infoAttributes)
            let urlRect = CGRect(x: cell.minX, y: infoRect.maxY + 2, width: cell.width, height: cellTextHeight - 16)
            (record.url as NSString).draw(
                with: urlRect,
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: urlAttributes,
                context: nil
            )
        }

        // Footer: page number.
        let footerAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 8, weight: .regular),
            .foregroundColor: UIColor.darkGray
        ]
        let footerText = "Page \(pageNumber) of \(totalPages)"
        let footerSize = (footerText as NSString).size(withAttributes: footerAttributes)
        let footerRect = CGRect(
            x: (pageRect.width - footerSize.width) / 2,
            y: pageRect.height - margin - 9,
            width: footerSize.width,
            height: 10
        )
        (footerText as NSString).draw(in: footerRect, withAttributes: footerAttributes)
    }

    private static func aspectFit(size: CGSize, inside rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, rect.width > 0, rect.height > 0 else { return rect }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(
            x: rect.midX - fitted.width / 2,
            y: rect.midY - fitted.height / 2,
            width: fitted.width,
            height: fitted.height
        )
    }

    // MARK: - Helpers

    private static func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    private static func formattedDateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private static func sanitizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }
}
