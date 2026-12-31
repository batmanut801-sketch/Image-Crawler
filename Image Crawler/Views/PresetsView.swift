//
//  PresetsView.swift
//  Image Crawler
//

import SwiftUI

struct PresetsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @ObservedObject private var presetStore = PresetStore.shared
    @Environment(\.appAccentColor) private var accent

    @State private var showingNamePrompt = false
    @State private var presetName = ""
    @State private var showingRenamePrompt = false
    @State private var renameTarget: CrawlPreset?
    @State private var renameText = ""

    var body: some View {
        Group {
            if presetStore.presets.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(presetStore.presets) { preset in
                        PresetRow(preset: preset, isDefault: presetStore.defaultPresetID == preset.id)
                            .contextMenu {
                                Button {
                                    renameTarget = preset
                                    renameText = preset.name
                                    showingRenamePrompt = true
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                if presetStore.defaultPresetID == preset.id {
                                    Button {
                                        presetStore.setDefault(nil)
                                    } label: {
                                        Label("Remove Default", systemImage: "bookmark.slash")
                                    }
                                } else {
                                    Button {
                                        presetStore.setDefault(preset.id)
                                    } label: {
                                        Label("Default", systemImage: "bookmark.fill")
                                    }
                                }
                            }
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
        .alert("Rename preset", isPresented: $showingRenamePrompt) {
            TextField("Preset name", text: $renameText)
            Button("Save") {
                if let target = renameTarget {
                    presetStore.rename(id: target.id, to: renameText)
                }
                renameTarget = nil
            }
            Button("Cancel", role: .cancel) {
                renameTarget = nil
            }
        } message: {
            Text("The preset keeps its settings and default marking.")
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
    var isDefault: Bool = false

    @Environment(\.appAccentColor) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(preset.name)
                    .font(.headline)
                    .lineLimit(1)
                if isDefault {
                    Text("Default")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.15), in: Capsule())
                }
            }
            Text(preset.settings.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}
