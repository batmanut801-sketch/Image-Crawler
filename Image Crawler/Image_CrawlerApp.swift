//
//  Image_CrawlerApp.swift
//  Image Crawler
//

import SwiftUI

@main
struct Image_CrawlerApp: App {
    @StateObject private var settingsStore = SettingsStore()
    @StateObject private var lockStore = AppLockStore()

    var body: some Scene {
        WindowGroup {
            AppLockGate {
                ContentView()
            }
            .environmentObject(settingsStore)
            .environmentObject(lockStore)
        }
    }
}
