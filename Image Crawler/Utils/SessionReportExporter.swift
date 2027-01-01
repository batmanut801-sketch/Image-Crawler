//
//  SessionReportExporter.swift
//  Image Crawler
//
//  Writes a session's overview as a printable A4 PDF report: the session name,
//  note and date at the top, then the totals, HTTP results, depth, formats and
//  top hosts the overview shows.
//

import Foundation
import UIKit

struct SessionReportData {
    let name: String
    let note: String
    let date: Date
    let stats: SessionStats
}

enum SessionReportError: Error, LocalizedError {
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}

enum SessionReportExporter {
    static func export(report: SessionReportData) async throws -> URL {
        let exportedAt = Date()
        let data: Data = try await Task.detached(priority: .userInitiated) {
            renderPDF(report: report, exportedAt: exportedAt)
        }.value

        let fileManager = FileManager.default
        let cleaned = sanitizedName(report.name)
        let fileName = cleaned.isEmpty ? "session-report.pdf" : "session-report-\(cleaned).pdf"
        let destination = fileManager.temporaryDirectory.appendingPathComponent(fileName)
        do {
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try data.write(to: destination, options: .atomic)
        } catch {
            throw SessionReportError.failed("Could not write the session report PDF.")
        }
        return destination
    }

    // MARK: - Rendering

    private static func renderPDF(report: SessionReportData, exportedAt: Date) -> Data {
        let pageSize = CGSize(width: 595.2, height: 841.8)
        let margin: CGFloat = 40
        let footerHeight: CGFloat = 18
        let contentWidth = pageSize.width - margin * 2
        let pageBottom = pageSize.height - margin - footerHeight
        let title = report.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled crawl" : report.name

        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "\(title) — session report",
            kCGPDFContextCreator as String: "Image Crawler"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize), format: format)

        let headingAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: UIColor.black
        ]
        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10, weight: .regular),
            .foregroundColor: UIColor.black
        ]
        let valueAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: UIColor.black
        ]
        let captionAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 8.5, weight: .regular),
            .foregroundColor: UIColor.darkGray
        ]

        return renderer.pdfData { context in
            var pageNumber = 0
            var y: CGFloat = margin

            func drawFooter() {
                let footer = "Image Crawler session report" as NSString
                footer.draw(at: CGPoint(x: margin, y: pageSize.height - margin - 10), withAttributes: captionAttributes)
                let pageText = "Page \(pageNumber)" as NSString
                let size = pageText.size(withAttributes: captionAttributes)
                pageText.draw(at: CGPoint(x: pageSize.width - margin - size.width, y: pageSize.height - margin - 10), withAttributes: captionAttributes)
            }

            func startPage(continued: Bool) {
                context.beginPage()
                pageNumber += 1
                y = margin
                if continued {
                    var attrs = headingAttributes
                    attrs[.font] = UIFont.systemFont(ofSize: 11, weight: .semibold)
                    let text = "\(title) — continued" as NSString
                    let style = NSMutableParagraphStyle()
                    style.lineBreakMode = .byTruncatingTail
                    attrs[.paragraphStyle] = style
                    text.draw(with: CGRect(x: margin, y: y, width: contentWidth, height: 15), options: [.usesLineFragmentOrigin], attributes: attrs, context: nil)
                    y += 19
                    UIColor(white: 0.8, alpha: 1).setFill()
                    UIBezierPath(rect: CGRect(x: margin, y: y, width: contentWidth, height: 0.6)).fill()
                    y += 12
                }
            }

            func newPageIfNeeded(_ needed: CGFloat) {
                if y + needed > pageBottom {
                    drawFooter()
                    startPage(continued: true)
                }
            }

            func textHeight(_ text: String, width: CGFloat, attributes: [NSAttributedString.Key: Any]) -> CGFloat {
                let bounds = (text as NSString).boundingRect(
                    with: CGSize(width: width, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin],
                    attributes: attributes,
                    context: nil
                )
                return ceil(bounds.height)
            }

            func drawParagraph(_ text: String, width: CGFloat, attributes: [NSAttributedString.Key: Any]) {
                let height = textHeight(text, width: width, attributes: attributes)
                newPageIfNeeded(height)
                (text as NSString).draw(
                    with: CGRect(x: margin, y: y, width: width, height: height),
                    options: [.usesLineFragmentOrigin],
                    attributes: attributes,
                    context: nil
                )
                y += height
            }

            func drawTableRow(_ cells: [String], widths: [CGFloat], attributes: [NSAttributedString.Key: Any]) {
                var x = margin
                for (index, cell) in cells.enumerated() {
                    let fraction = index < widths.count ? widths[index] : 0
                    let columnWidth = contentWidth * fraction
                    let isLast = index == cells.count - 1
                    let style = NSMutableParagraphStyle()
                    style.lineBreakMode = .byTruncatingTail
                    style.alignment = isLast ? .right : .left
                    var attrs = attributes
                    attrs[.paragraphStyle] = style
                    (cell as NSString).draw(in: CGRect(x: x, y: y, width: columnWidth - (isLast ? 0 : 8), height: 13), withAttributes: attrs)
                    x += columnWidth
                }
            }

            func drawKeyValueSection(_ sectionTitle: String, rows: [(String, String)]) {
                newPageIfNeeded(34)
                (sectionTitle as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: headingAttributes)
                y += 19
                for (label, value) in rows {
                    newPageIfNeeded(15)
                    (label as NSString).draw(with: CGRect(x: margin, y: y, width: contentWidth * 0.7, height: 14), options: [.usesLineFragmentOrigin], attributes: bodyAttributes, context: nil)
                    let valueText = value as NSString
                    let valueSize = valueText.size(withAttributes: valueAttributes)
                    valueText.draw(at: CGPoint(x: pageSize.width - margin - valueSize.width, y: y), withAttributes: valueAttributes)
                    y += 15
                }
                y += 8
            }

            func drawTableSection(_ sectionTitle: String, headers: [String], rows: [[String]], widths: [CGFloat], emptyText: String) {
                newPageIfNeeded(40)
                (sectionTitle as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: headingAttributes)
                y += 19
                if rows.isEmpty {
                    drawParagraph(emptyText, width: contentWidth, attributes: captionAttributes)
                    y += 10
                    return
                }
                // Header row
                drawTableRow(headers, widths: widths, attributes: captionAttributes)
                y += 15
                UIColor(white: 0.82, alpha: 1).setFill()
                UIBezierPath(rect: CGRect(x: margin, y: y - 3, width: contentWidth, height: 0.5)).fill()
                for row in rows {
                    newPageIfNeeded(15)
                    drawTableRow(row, widths: widths, attributes: bodyAttributes)
                    y += 15
                }
                y += 8
            }

            // Page 1
            startPage(continued: false)
            let titleAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20, weight: .semibold),
                .foregroundColor: UIColor.black
            ]
            let dateFormatter = DateFormatter()
            dateFormatter.dateStyle = .medium
            dateFormatter.timeStyle = .short
            drawParagraph(title, width: contentWidth, attributes: titleAttributes)
            y += 4
            drawParagraph("Session created \(dateFormatter.string(from: report.date)) · Exported \(dateFormatter.string(from: exportedAt))", width: contentWidth, attributes: captionAttributes)
            y += 10

            let trimmedNote = report.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedNote.isEmpty {
                let noteWidth = contentWidth - 24
                let noteHeight = textHeight(trimmedNote, width: noteWidth, attributes: bodyAttributes)
                let boxHeight = noteHeight + 32
                newPageIfNeeded(boxHeight + 8)
                let boxRect = CGRect(x: margin, y: y, width: contentWidth, height: boxHeight)
                UIColor(white: 0.95, alpha: 1).setFill()
                UIBezierPath(roundedRect: boxRect, cornerRadius: 6).fill()
                ("Note" as NSString).draw(at: CGPoint(x: margin + 12, y: y + 9), withAttributes: captionAttributes)
                (trimmedNote as NSString).draw(
                    with: CGRect(x: margin + 12, y: y + 23, width: noteWidth, height: noteHeight),
                    options: [.usesLineFragmentOrigin],
                    attributes: bodyAttributes,
                    context: nil
                )
                y += boxHeight + 14
            }

            let stats = report.stats
            let byteText = { (bytes: Int) in
                ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
            }

            drawKeyValueSection("Totals", rows: [
                ("Images", "\(stats.imageCount)"),
                ("Storage", byteText(stats.totalBytes)),
                ("Pages", "\(stats.pageCount)"),
                ("Duplicates skipped", "\(stats.duplicatesSkipped)")
            ])

            drawKeyValueSection("HTTP results", rows: [
                ("2xx success", "\(stats.status2xx)"),
                ("3xx redirect", "\(stats.status3xx)"),
                ("4xx client error", "\(stats.status4xx)"),
                ("5xx server error", "\(stats.status5xx)"),
                ("No response", "\(stats.statusNone)")
            ])

            drawTableSection(
                "Depth",
                headers: ["Depth", "Pages", "Images"],
                rows: stats.depthRows.map { ["\($0.depth)", "\($0.pageCount)", "\($0.imageCount)"] },
                widths: [0.4, 0.3, 0.3],
                emptyText: "No pages were recorded."
            )

            drawTableSection(
                "Formats",
                headers: ["Format", "Images", "Size"],
                rows: stats.formatCounts.map { [$0.format, "\($0.imageCount)", byteText($0.bytes)] },
                widths: [0.4, 0.3, 0.3],
                emptyText: "No images were saved."
            )

            drawTableSection(
                "Top hosts",
                headers: ["Host", "Images"],
                rows: stats.topHosts.map { [$0.host, "\($0.imageCount)"] },
                widths: [0.7, 0.3],
                emptyText: "No image hosts were recorded."
            )

            drawFooter()
        }
    }

    // MARK: - Helpers

    private static func sanitizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }
}
