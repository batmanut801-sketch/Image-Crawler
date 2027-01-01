//
//  CrawlWidget.swift
//  CrawlWidget
//
//  Home Screen widget showing thumbnails from the newest crawl session, read
//  from the shared App Group container the app writes.
//

import WidgetKit
import SwiftUI
import UIKit

private struct WidgetSnapshotData: Codable {
    let sessionName: String
    let imageCount: Int
    let favouriteCount: Int
    let deletedCount: Int
    let deletedBytes: Int
    let pageCount: Int

    enum CodingKeys: String, CodingKey {
        case sessionName
        case imageCount
        case favouriteCount
        case deletedCount
        case deletedBytes
        case pageCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionName = try container.decode(String.self, forKey: .sessionName)
        imageCount = try container.decode(Int.self, forKey: .imageCount)
        favouriteCount = try container.decodeIfPresent(Int.self, forKey: .favouriteCount) ?? 0
        deletedCount = try container.decodeIfPresent(Int.self, forKey: .deletedCount) ?? 0
        deletedBytes = try container.decodeIfPresent(Int.self, forKey: .deletedBytes) ?? 0
        pageCount = try container.decodeIfPresent(Int.self, forKey: .pageCount) ?? 0
    }
}

private enum WidgetShared {
    static let groupIdentifier = "group.com.organizationName.Image-Crawler.shared"
    static let snapshotFileName = "widget-snapshot.json"
    static let thumbnailCount = 4

    static func thumbnailFileName(_ index: Int) -> String {
        "widget-thumb-\(index).jpg"
    }
}

struct CrawlWidgetEntry: TimelineEntry {
    let date: Date
    let sessionName: String?
    let imageCount: Int
    let favouriteCount: Int
    let deletedCount: Int
    let deletedBytes: Int
    let pageCount: Int
    let images: [UIImage]
}

struct CrawlWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> CrawlWidgetEntry {
        CrawlWidgetEntry(date: Date(), sessionName: "Image Crawler", imageCount: 0, favouriteCount: 0, deletedCount: 0, deletedBytes: 0, pageCount: 0, images: [])
    }

    func getSnapshot(in context: Context, completion: @escaping (CrawlWidgetEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CrawlWidgetEntry>) -> Void) {
        let entry = loadEntry()
        let timeline = Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(1800)))
        completion(timeline)
    }

    private func loadEntry() -> CrawlWidgetEntry {
        let now = Date()
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetShared.groupIdentifier) else {
            return CrawlWidgetEntry(date: now, sessionName: nil, imageCount: 0, favouriteCount: 0, deletedCount: 0, deletedBytes: 0, pageCount: 0, images: [])
        }
        let snapshotURL = container.appendingPathComponent(WidgetShared.snapshotFileName)
        guard let data = try? Data(contentsOf: snapshotURL),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshotData.self, from: data) else {
            return CrawlWidgetEntry(date: now, sessionName: nil, imageCount: 0, favouriteCount: 0, deletedCount: 0, deletedBytes: 0, pageCount: 0, images: [])
        }
        var images: [UIImage] = []
        for index in 0..<WidgetShared.thumbnailCount {
            let fileURL = container.appendingPathComponent(WidgetShared.thumbnailFileName(index))
            if let imageData = try? Data(contentsOf: fileURL), let image = UIImage(data: imageData) {
                images.append(image)
            }
        }
        return CrawlWidgetEntry(date: now, sessionName: snapshot.sessionName, imageCount: snapshot.imageCount, favouriteCount: snapshot.favouriteCount, deletedCount: snapshot.deletedCount, deletedBytes: snapshot.deletedBytes, pageCount: snapshot.pageCount, images: images)
    }
}

struct CrawlWidgetEntryView: View {
    var entry: CrawlWidgetProvider.Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                mediumView
            default:
                smallView
            }
        }
        .containerBackground(for: .widget) {
            Color(.systemBackground)
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let image = entry.images.first {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                if let name = entry.sessionName {
                    HStack(spacing: 4) {
                        Text(name)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if entry.favouriteCount > 0 || entry.deletedCount > 0 || entry.pageCount > 0 {
                            Spacer(minLength: 0)
                            if entry.pageCount > 0 {
                                Label("\(entry.pageCount)", systemImage: "doc.text")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if entry.favouriteCount > 0 {
                                Label("\(entry.favouriteCount)", systemImage: "star.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if entry.deletedCount > 0 {
                                Label("\(entry.deletedCount) · \(byteText(entry.deletedBytes))", systemImage: "trash.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            } else {
                Spacer(minLength: 0)
                Image(systemName: "photo.on.rectangle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("No crawls yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 8) {
            if entry.images.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("No crawls yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 6) {
                    ForEach(Array(entry.images.prefix(4).enumerated()), id: \.offset) { _, image in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .aspectRatio(1, contentMode: .fill)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 1) {
                    if let name = entry.sessionName {
                        Text(name)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        Text("\(entry.imageCount) \(entry.imageCount == 1 ? "image" : "images")")
                        if entry.pageCount > 0 {
                            Label("\(entry.pageCount)", systemImage: "doc.text")
                        }
                        if entry.favouriteCount > 0 {
                            Label("\(entry.favouriteCount)", systemImage: "star.fill")
                        }
                        if entry.deletedCount > 0 {
                            Label("\(entry.deletedCount) · \(byteText(entry.deletedBytes))", systemImage: "trash.fill")
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }
}

struct CrawlWidgetWidget: Widget {
    let kind: String = "com.organizationName.Image-Crawler.crawlwidget.widget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CrawlWidgetProvider()) { entry in
            CrawlWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Latest images")
        .description("Shows images from your latest crawl session.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct CrawlWidgetBundle: WidgetBundle {
    var body: some Widget {
        CrawlWidgetWidget()
    }
}
