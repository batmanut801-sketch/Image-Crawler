//
//  AppearanceStore.swift
//  Image Crawler
//
//  The accent colour chosen in Settings, saved in UserDefaults and applied as
//  the app's tint.
//

import SwiftUI
import Combine

enum AccentChoice: String, CaseIterable, Identifiable {
    case teal
    case indigo
    case orange
    case pink
    case graphite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .teal: return "Teal"
        case .indigo: return "Indigo"
        case .orange: return "Orange"
        case .pink: return "Pink"
        case .graphite: return "Graphite"
        }
    }

    var color: Color {
        switch self {
        case .teal: return Color(red: 0.04, green: 0.55, blue: 0.55)
        case .indigo: return Color(red: 0.30, green: 0.32, blue: 0.75)
        case .orange: return Color(red: 0.90, green: 0.48, blue: 0.12)
        case .pink: return Color(red: 0.85, green: 0.28, blue: 0.48)
        case .graphite: return Color(red: 0.34, green: 0.35, blue: 0.38)
        }
    }
}

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

final class AppearanceStore: ObservableObject {
    @Published var accent: AccentChoice {
        didSet { save() }
    }

    @Published var appearance: AppearanceChoice {
        didSet { save() }
    }

    private static let storageKey = "imagecrawler.accent.v1"
    private static let appearanceKey = "imagecrawler.appearance.v1"

    init() {
        if let stored = UserDefaults.standard.string(forKey: AppearanceStore.storageKey),
           let choice = AccentChoice(rawValue: stored) {
            accent = choice
        } else {
            accent = .teal
        }
        if let stored = UserDefaults.standard.string(forKey: AppearanceStore.appearanceKey),
           let choice = AppearanceChoice(rawValue: stored) {
            appearance = choice
        } else {
            appearance = .system
        }
    }

    private func save() {
        UserDefaults.standard.set(accent.rawValue, forKey: AppearanceStore.storageKey)
        UserDefaults.standard.set(appearance.rawValue, forKey: AppearanceStore.appearanceKey)
    }
}

private struct AppAccentColorKey: EnvironmentKey {
    static let defaultValue: Color = AccentChoice.teal.color
}

extension EnvironmentValues {
    var appAccentColor: Color {
        get { self[AppAccentColorKey.self] }
        set { self[AppAccentColorKey.self] = newValue }
    }
}
