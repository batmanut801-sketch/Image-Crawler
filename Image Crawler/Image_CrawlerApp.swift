//
//  Image_CrawlerApp.swift
//  Image Crawler
//

import SwiftUI

@main
struct Image_CrawlerApp: App {
    @StateObject private var settingsStore = SettingsStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settingsStore)
        }
    }
}
