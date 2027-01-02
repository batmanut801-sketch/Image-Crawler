//
//  Image_CrawlerApp.swift
//  Image Crawler
//

import SwiftUI
import UIKit

@main
struct Image_CrawlerApp: App {
    @StateObject private var settingsStore = SettingsStore()
    @StateObject private var lockStore = AppLockStore()
    @StateObject private var appearanceStore = AppearanceStore()

    init() {
        AppLog.start()
    }

    var body: some Scene {
        WindowGroup {
            AppLockGate {
                ContentView()
            }
            .tint(appearanceStore.accent.color)
            .preferredColorScheme(appearanceStore.appearance.colorScheme)
            .environment(\.appAccentColor, appearanceStore.accent.color)
            .environmentObject(settingsStore)
            .environmentObject(lockStore)
            .environmentObject(appearanceStore)
            .task {
                await RecentlyDeletedCleaner.purgeExpired()
            }
            .onAppear {
                Image_CrawlerApp.applyInterfaceStyle(appearanceStore.appearance)
            }
            .onChange(of: appearanceStore.appearance) { _, newValue in
                Image_CrawlerApp.applyInterfaceStyle(newValue)
            }
        }
    }

    /// Keeps the app's windows, and the system sheets they present, in the
    /// chosen style as well as the SwiftUI views.
    private static func applyInterfaceStyle(_ choice: AppearanceChoice) {
        let style: UIUserInterfaceStyle
        switch choice {
        case .system: style = .unspecified
        case .light: style = .light
        case .dark: style = .dark
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}
