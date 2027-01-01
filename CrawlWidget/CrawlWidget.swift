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
import AppIntents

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
        StarredImageWidget()
    }
}



// MARK: - Starred image widget

private struct StarredWidgetData: Codable {
    struct Session: Codable {
        let id: String
        let name: String
        let thumbnails: [String]
    }

    let sessions: [Session]
}

private enum StarredWidgetShared {
    static let groupIdentifier = "group.com.organizationName.Image-Crawler.shared"
    static let snapshotFileName = "starred-widget.json"

    static func loadData() -> StarredWidgetData {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier),
              let raw = try? Data(contentsOf: container.appendingPathComponent(snapshotFileName)),
              let data = try? JSONDecoder().decode(StarredWidgetData.self, from: raw) else {
            return StarredWidgetData(sessions: [])
        }
        return data
    }

    static func image(named fileName: String) -> UIImage? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier) else {
            return nil
        }
        guard let data = try? Data(contentsOf: container.appendingPathComponent(fileName)) else {
            return nil
        }
        return UIImage(data: data)
    }
}

struct StarredSessionEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Session"
    static var defaultQuery = StarredSessionQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct StarredSessionQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [StarredSessionEntity] {
        suggested().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [StarredSessionEntity] {
        suggested()
    }

    private func suggested() -> [StarredSessionEntity] {
        var result = [StarredSessionEntity(id: "all", name: "Any session")]
        for session in StarredWidgetShared.loadData().sessions {
            result.append(StarredSessionEntity(id: session.id, name: session.name))
        }
        return result
    }
}

struct StarredImageConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Starred image"
    static var description = IntentDescription("Shows a random starred image.")

    @Parameter(title: "Session")
    var scope: StarredSessionEntity?
}

struct StarredImageEntry: TimelineEntry {
    let date: Date
    let image: UIImage?
    let sessionName: String?
}

struct StarredImageProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StarredImageEntry {
        StarredImageEntry(date: Date(), image: nil, sessionName: nil)
    }

    func snapshot(for configuration: StarredImageConfigurationIntent, in context: Context) async -> StarredImageEntry {
        if let first = picks(for: configuration).first {
            return first
        }
        return StarredImageEntry(date: Date(), image: nil, sessionName: nil)
    }

    func timeline(for configuration: StarredImageConfigurationIntent, in context: Context) async -> Timeline<StarredImageEntry> {
        let now = Date()
        let available = picks(for: configuration)
        guard !available.isEmpty else {
            return Timeline(
                entries: [StarredImageEntry(date: now, image: nil, sessionName: nil)],
                policy: .after(now.addingTimeInterval(3600))
            )
        }
        let slots = 6
        var entries: [StarredImageEntry] = []
        for slot in 0..<slots {
            let pick = available[slot % available.count]
            entries.append(StarredImageEntry(
                date: now.addingTimeInterval(Double(slot) * 3600),
                image: pick.image,
                sessionName: pick.sessionName
            ))
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(Double(slots) * 3600)))
    }

    /// The starred images in the chosen scope, shuffled so each pick differs.
    private func picks(for configuration: StarredImageConfigurationIntent) -> [StarredImageEntry] {
        let data = StarredWidgetShared.loadData()
        let scopeID = configuration.scope?.id
        let sessions = data.sessions.filter { session in
            guard let scopeID, scopeID != "all" else { return true }
            return session.id == scopeID
        }
        var results: [StarredImageEntry] = []
        for session in sessions {
            for fileName in session.thumbnails {
                if let image = StarredWidgetShared.image(named: fileName) {
                    results.append(StarredImageEntry(date: Date(), image: image, sessionName: session.name))
                }
            }
        }
        return results.shuffled()
    }
}

struct StarredImageWidgetEntryView: View {
    var entry: StarredImageProvider.Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) {
                if family == .accessoryCircular || family == .accessoryRectangular {
                    Color.clear
                } else {
                    Color(.systemBackground)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            circularView
        case .accessoryRectangular:
            rectangularView
        default:
            homeView
        }
    }

    private var homeView: some View {
        Group {
            if let image = entry.image {
                ZStack(alignment: .bottomLeading) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                        if let name = entry.sessionName {
                            Text(name)
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 3)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "star")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("No starred images")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var circularView: some View {
        Group {
            if let image = entry.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(Circle())
            } else {
                Image(systemName: "star")
                    .font(.title3)
            }
        }
    }

    private var rectangularView: some View {
        HStack(spacing: 8) {
            if let image = entry.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    if let name = entry.sessionName {
                        Text(name)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    Text("Starred image")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: "star")
                    .font(.title3)
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("No starred images")
                        .font(.headline)
                        .lineLimit(1)
                    Text("Star an image to show it here")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StarredImageWidget: Widget {
    let kind: String = "com.organizationName.Image-Crawler.starredimage.widget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: StarredImageConfigurationIntent.self, provider: StarredImageProvider()) { entry in
            StarredImageWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Starred image")
        .description("Shows one of your starred images at random, changing on its timeline.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}