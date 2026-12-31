//
//  AppLockStore.swift
//  Image Crawler
//
//  Whether opening the app asks for Face ID or the passcode.
//

import Foundation
import Combine

final class AppLockStore: ObservableObject {
    @Published var requireFaceID: Bool {
        didSet { save() }
    }

    private static let storageKey = "imagecrawler.requireFaceID.v1"

    init() {
        requireFaceID = UserDefaults.standard.bool(forKey: AppLockStore.storageKey)
    }

    private func save() {
        UserDefaults.standard.set(requireFaceID, forKey: AppLockStore.storageKey)
    }
}
