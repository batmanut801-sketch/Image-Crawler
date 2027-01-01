//
//  Image_CrawlerApp.swift
//  Image Crawler
//

import SwiftUI

@main
struct Image_CrawlerApp: App {
    @StateObject private var settingsStore = SettingsStore()
    @StateObject private var lockStore = AppLockStore()
    @StateObject private var appearanceStore = AppearanceStore()

    var body: some Scene {
        WindowGroup {
            AppLockGate {
                ContentView()
            }
            .tint(appearanceStore.accent.color)
            .environment(\.appAccentColor, appearanceStore.accent.color)
            .environmentObject(settingsStore)
            .environmentObject(lockStore)
            .environmentObject(appearanceStore)
            .task {
                await RecentlyDeletedCleaner.purgeExpired()
            }
        }
    }
}
