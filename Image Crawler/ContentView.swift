//
//  ContentView.swift
//  Image Crawler
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            SessionsView()
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(SettingsStore())
}
