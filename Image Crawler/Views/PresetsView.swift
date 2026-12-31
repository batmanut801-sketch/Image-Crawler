//
//  PresetsView.swift
//  Image Crawler
//

import SwiftUI

struct PresetsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @ObservedObject private var presetStore = PresetStore.shared

    @State private var showingNamePrompt = false
    @State private var presetName = ""

    var body: some View {
        Group {
            if presetStore.presets.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(presetStore.presets) { preset in
                        PresetRow(preset: preset)
                    }
                    .onDelete { offsets in
                        presetStore.delete(at: offsets)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Presets")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            saveBar
        }
        .alert("Save preset", isPresented: $showingNamePrompt) {
            TextField("Preset name", text: $presetName)
            Button("Save") {
                presetStore.add(name: presetName, settings: settingsStore.settings)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the current crawl settings under this name.")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bookmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No presets yet")
                .font(.headline)
            Text("Save your crawl settings as a preset and apply them to a new crawl in one tap.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private var saveBar: some View {
        Button {
            presetName = ""
            showingNamePrompt = true
        } label: {
            Label("Save current settings", systemImage: "bookmark")
                .frame(maxWidth: .infinity)
                .frame(minHeight: 30)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

struct PresetRow: View {
    let preset: CrawlPreset

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(preset.name)
                .font(.headline)
                .lineLimit(1)
            Text(preset.settings.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}
