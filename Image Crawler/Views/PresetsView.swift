//
//  PresetsView.swift
//  Image Crawler
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum PresetSort: String, CaseIterable, Identifiable {
    case customOrder = "Custom order"
    case name = "Name A–Z"

    var id: String { rawValue }
}

struct PresetsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @ObservedObject private var presetStore = PresetStore.shared
    @Environment(\.appAccentColor) private var accent

    @State private var showingNamePrompt = false
    @State private var presetName = ""
    @State private var showingRenamePrompt = false
    @State private var renameTarget: CrawlPreset?
    @State private var renameText = ""
    @State private var showingImporter = false
    @State private var sharePayload: SharePayload?
    @State private var message: String?
    @State private var notice: String?
    @State private var searchText = ""
    @State private var sort: PresetSort = .customOrder
    @State private var showingCompare = false

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredPresets: [CrawlPreset] {
        let matched: [CrawlPreset]
        if query.isEmpty {
            matched = presetStore.presets
        } else {
            matched = presetStore.presets.filter { preset in
                if preset.name.lowercased().contains(query) { return true }
                return (preset.addresses ?? []).contains { $0.lowercased().contains(query) }
            }
        }
        let ordered: [CrawlPreset]
        if sort == .name {
            ordered = matched.sorted { lhs, rhs in
                lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        } else {
            ordered = matched
        }
        return ordered.filter { presetStore.isPinned($0.id) } + ordered.filter { !presetStore.isPinned($0.id) }
    }

    var body: some View {
        Group {
            if presetStore.presets.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    if filteredPresets.isEmpty {
                        noMatchState
                    } else {
                        List {
                            ForEach(filteredPresets) { preset in
                                PresetRow(
                                    preset: preset,
                                    isDefault: presetStore.defaultPresetID == preset.id,
                                    isPinned: presetStore.isPinned(preset.id)
                                )
                                    .contextMenu {
                                        Button {
                                            sharePreset(preset)
                                        } label: {
                                            Label("Share", systemImage: "square.and.arrow.up")
                                        }
                                        Button {
                                            renameTarget = preset
                                            renameText = preset.name
                                            showingRenamePrompt = true
                                        } label: {
                                            Label("Rename", systemImage: "pencil")
                                        }
                                        Button {
                                            duplicatePreset(preset)
                                        } label: {
                                            Label("Duplicate", systemImage: "plus.square.on.square")
                                        }
                                        Button {
                                            saveForLater(of: preset)
                                        } label: {
                                            Label("Save for later", systemImage: "clock")
                                        }
                                        Button {
                                            copyAddresses(of: preset)
                                        } label: {
                                            Label("Copy addresses", systemImage: "doc.on.doc")
                                        }
                                        Button {
                                            presetStore.setPinned(preset.id, pinned: !presetStore.isPinned(preset.id))
                                        } label: {
                                            Label(
                                                presetStore.isPinned(preset.id) ? "Unpin" : "Pin",
                                                systemImage: presetStore.isPinned(preset.id) ? "pin.slash" : "pin"
                                            )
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
                                let ids = Set(offsets.map { filteredPresets[$0].id })
                                let fullOffsets = IndexSet(presetStore.presets.indices.filter { ids.contains(presetStore.presets[$0].id) })
                                presetStore.delete(at: fullOffsets)
                            }
                        }
                        .listStyle(.insetGrouped)
                        .scrollContentBackground(.hidden)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let notice {
                Text(notice)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .navigationTitle("Presets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !presetStore.presets.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(PresetSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort presets")
                }
            }
            if !filteredPresets.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copySummary()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareSummary()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share as text")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCompare = true
                } label: {
                    Image(systemName: "square.split.2x1")
                }
                .disabled(presetStore.presets.count < 2)
                .accessibilityLabel("Compare presets")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingImporter = true
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .accessibilityLabel("Import preset")
            }
        }
        .navigationDestination(isPresented: $showingCompare) {
            PresetCompareView()
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    importPreset(from: url)
                }
            case .failure:
                message = "The file could not be opened from Files."
            }
        }
        .alert("Preset", isPresented: Binding(
            get: { message != nil },
            set: { isOn in
                if !isOn { message = nil }
            }
        )) {
            Button("OK", role: .cancel) {
                message = nil
            }
        } message: {
            Text(message ?? "")
        }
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

    private func presetAddresses(_ preset: CrawlPreset) -> [String] {
        (preset.addresses ?? []).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func saveForLater(of preset: CrawlPreset) {
        let addresses = presetAddresses(preset)
        guard !addresses.isEmpty else {
            showNotice("This preset carries no addresses")
            return
        }
        var added = 0
        for address in addresses where CrawlLaterStore.shared.add(address) {
            added += 1
        }
        showNotice("Added \(added) \(added == 1 ? "address" : "addresses") to Crawl later")
    }

    private func copyAddresses(of preset: CrawlPreset) {
        let addresses = presetAddresses(preset)
        guard !addresses.isEmpty else {
            showNotice("This preset carries no addresses")
            return
        }
        UIPasteboard.general.string = addresses.joined(separator: "\n")
        showNotice("Copied \(addresses.count) \(addresses.count == 1 ? "address" : "addresses")")
    }

    private func duplicatePreset(_ preset: CrawlPreset) {
        let copyName = "\(preset.name) copy"
        presetStore.add(
            name: copyName,
            settings: preset.settings,
            addresses: preset.addresses ?? []
        )
        showNotice("Duplicated as “\(copyName)”")
    }

    private func presetBlocks(_ listed: [CrawlPreset]) -> [String] {
        listed.map { preset in
            var lines: [String] = ["\(preset.name)"]
            if presetStore.defaultPresetID == preset.id {
                lines.append("Default preset")
            }
            lines.append(preset.settings.summary)
            if let addresses = preset.addresses, !addresses.isEmpty {
                lines.append("Addresses:")
                lines.append(contentsOf: addresses)
            }
            return lines.joined(separator: "\n")
        }
    }

    private func copySummary() {
        let listed = filteredPresets
        guard !listed.isEmpty else { return }
        UIPasteboard.general.string = presetBlocks(listed).joined(separator: "\n\n")
        showNotice(listed.count == 1 ? "Copied 1 preset" : "Copied \(listed.count) presets")
    }

    private func shareSummary() {
        let listed = filteredPresets
        guard !listed.isEmpty else { return }
        let text = presetBlocks(listed).joined(separator: "\n\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("crawl-presets.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            showNotice("Could not write the file.")
        }
    }

    private func sharePreset(_ preset: CrawlPreset) {
        let file = PresetTransferFile(
            format: PresetTransferFile.formatIdentifier,
            version: PresetTransferFile.currentVersion,
            name: preset.name,
            settings: preset.settings,
            addresses: preset.addresses
        )
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(file)
            let cleaned = preset.name
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .joined(separator: "-")
            let fileName = cleaned.isEmpty ? "crawl-preset.json" : "preset-\(cleaned).json"
            let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
            try data.write(to: fileURL, options: .atomic)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            message = "Could not prepare the preset file."
        }
    }

    private func importPreset(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        do {
            let data = try Data(contentsOf: url)
            let file = try JSONDecoder().decode(PresetTransferFile.self, from: data)
            guard file.format == PresetTransferFile.formatIdentifier,
                  file.version <= PresetTransferFile.currentVersion else {
                message = "This file is not a valid Image Crawler preset."
                return
            }
            let trimmed = file.name.trimmingCharacters(in: .whitespacesAndNewlines)
            presetStore.add(name: trimmed.isEmpty ? "Imported preset" : trimmed, settings: file.settings, addresses: file.addresses ?? [])
            showNotice("Preset imported")
        } catch {
            message = "This file is not a valid Image Crawler preset."
        }
    }

    private func showNotice(_ text: String) {
        notice = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if notice == text {
                notice = nil
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search presets", text: $searchText)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var noMatchState: some View {
        VStack(spacing: 12) {
            Text("No preset matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button("Clear search") {
                searchText = ""
            }
            .buttonStyle(.borderedProminent)
            Spacer(minLength: 0)
        }
        .padding(.top, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
    var isPinned: Bool = false

    @Environment(\.appAccentColor) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Pinned")
                }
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
