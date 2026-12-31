//
//  ThumbnailCache.swift
//  Image Crawler
//

import UIKit

final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSNumber, UIImage>()

    private init() {
        cache.countLimit = 600
    }

    func image(for record: ImageRecord) -> UIImage? {
        let key = NSNumber(value: record.id)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let image = UIImage(data: record.thumbData) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
