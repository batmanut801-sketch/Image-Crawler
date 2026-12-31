//
//  GalleryThumbnailStore.swift
//  Image Crawler
//
//  The thumbnail size chosen for the gallery, saved in UserDefaults so the
//  choice carries over between sessions and app launches.
//

import Foundation

enum GalleryThumbnailStore {
    private static let storageKey = "imagecrawler.galleryThumbnailSize.v1"

    static func load() -> SessionDetailView.ThumbnailSize {
        if let stored = UserDefaults.standard.string(forKey: storageKey),
           let size = SessionDetailView.ThumbnailSize(rawValue: stored) {
            return size
        }
        return .medium
    }

    static func save(_ size: SessionDetailView.ThumbnailSize) {
        UserDefaults.standard.set(size.rawValue, forKey: storageKey)
    }
}
