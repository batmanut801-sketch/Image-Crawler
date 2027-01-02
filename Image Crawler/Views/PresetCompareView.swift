//
//  PresetCompareView.swift
//  Image Crawler
//
//  Two crawl presets compared: their settings, the start addresses only the
//  first preset carries, only the second carries and those both carry, with
//  the presets pickable at the top.
//

import SwiftUI

enum PresetCompareSort: String, CaseIterable, Identifiable {
    case comparisonOrder = "Comparison order"
    case addressAZ = "Address A to Z"

    var id: String { rawValue }
}

struct PresetCompareView: View {
    private enum PickerSlot: String, Identifiable {
        case first
        case second

        var id: String { rawValue }
    }

    private struct CrawlLaunch: Identifiable {
        let id = UUID()
        let addresses: String
        let settings: CrawlSettings
    }

    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var presetStore = PresetStore.shared

    @State private var firstID: UUID?
    @State private var secondID: UUID?
    @State private var pickerSlot: PickerSlot?
    @State private var copiedNotice: String?
    @State private var sharePayload: SharePayload?
    @State private var browserTarget: BrowserTarget?
    @State private var searchText = ""
    @State private var sort: PresetCompareSort = .comparisonOrder
    @State private var crawlLaunch: CrawlLaunch?

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var presets: [CrawlPreset] {
        presetStore.presets
    }

    private var firstPreset: CrawlPreset? {
        guard let firstID else { return nil }
        return presets.first { $0.id == firstID }
    }

    private var secondPreset: CrawlPreset? {
        guard let secondID else { return nil }
        return presets.first { $0.id == secondID }
    }

    private var onlyFirst: [String] {
        guard let first = firstPreset, let second = secondPreset else { return [] }
        let shared = Set(addresses(of: second))
        return addresses(of: first).filter { !shared.contains($0) }
    }

    private var onlySecond: [String] {
        guard let first = firstPreset, let second = secondPreset else { return [] }
        let shared = Set(addresses(of: first))
        return addresses(of: second).filter { !shared.contains($0) }
    }

    private var both: [String] {
        guard let first = firstPreset, let second = secondPreset else { return [] }
        let shared = Set(addresses(of: first))
        return addresses(of: second).filter { shared.contains($0) }
    }

    private var shownOnlyFirst: [String] {
        filtered(onlyFirst)
    }

    private var shownOnlySecond: [String] {
        filtered(onlySecond)
    }

    private var shownBoth: [String] {
        filtered(both)
    }

    private var hasNoShownMatches: Bool {
        guard !query.isEmpty else { return false }
        return shownOnlyFirst.isEmpty && shownOnlySecond.isEmpty && shownBoth.isEmpty
    }

    private func filtered(_ addresses: [String]) -> [String] {
        let matched: [String]
        if query.isEmpty {
            matched = addresses
        } else {
            matched = addresses.filter { $0.lowercased().contains(query) }
        }
        switch sort {
        case .comparisonOrder:
            return matched
        case .addressAZ:
            return matched.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        }
    }

    private func sectionEmptyText(_ plain: String) -> String {
        query.isEmpty ? plain : "No matching addresses"
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if let first = firstPreset, let second = secondPreset {
                ScrollView {
                    VStack(spacing: 16) {
                        pickerRow(first: first, second: second)
                        searchField
                        if hasNoShownMatches {
                            noMatchCard
                        } else if onlyFirst.isEmpty && onlySecond.isEmpty {
                            sameAddressesCard
                        } else {
                            sectionCard(title: "Only in A", addresses: shownOnlyFirst, emptyText: sectionEmptyText("Nothing only in A"), showsSaveForLater: true, sourcePreset: first)
                            sectionCard(title: "Only in B", addresses: shownOnlySecond, emptyText: sectionEmptyText("Nothing only in B"), showsSaveForLater: true, sourcePreset: second)
                            sectionCard(title: "In both", addresses: shownBoth, emptyText: sectionEmptyText("Nothing in both"))
                        }
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView {
                    Label("Nothing to compare", systemImage: "square.split.2x1")
                } description: {
                    Text("Save a second preset to compare two sets of crawl settings and addresses.")
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let copiedNotice {
                Text(copiedNotice)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .navigationTitle("Compare presets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(PresetCompareSort.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .disabled(firstPreset == nil || secondPreset == nil)
                .accessibilityLabel("Sort addresses")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    shareComparison()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(firstPreset == nil || secondPreset == nil)
                .accessibilityLabel("Share comparison")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    exportCSV()
                } label: {
                    Image(systemName: "tablecells")
                }
                .disabled(firstPreset == nil || secondPreset == nil)
                .accessibilityLabel("Export CSV")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    copyComparison()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .disabled(firstPreset == nil || secondPreset == nil)
                .accessibilityLabel("Copy summary")
            }
        }
        .onAppear {
            selectDefaultsIfNeeded()
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .sheet(item: $browserTarget) { target in
            InAppBrowserView(url: target.url)
        }
        .sheet(item: $crawlLaunch) { launch in
            NewCrawlView(initialSettings: launch.settings, initialAddress: launch.addresses)
        }
        .sheet(item: $pickerSlot) { slot in
            PresetComparePicker(
                presets: presets,
                excludedID: slot == .first ? secondID : firstID
            ) { picked in
                if slot == .first {
                    firstID = picked
                } else {
                    secondID = picked
                }
                pickerSlot = nil
            }
        }
    }

    private func addresses(of preset: CrawlPreset) -> [String] {
        (preset.addresses ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func selectDefaultsIfNeeded() {
        let all = presets
        if firstID == nil || !all.contains(where: { $0.id == firstID }) {
            firstID = all.first?.id
        }
        if secondID == nil || secondID == firstID || !all.contains(where: { $0.id == secondID }) {
            secondID = all.first { $0.id != firstID }?.id
        }
    }

    private func comparisonText() -> String? {
        guard let first = firstPreset, let second = secondPreset else { return nil }
        let firstAddresses = addresses(of: first)
        let secondAddresses = addresses(of: second)
        let lines: [String] = [
            "Image Crawler — preset comparison",
            "",
            "Preset A: \(first.name) (\(firstAddresses.count) \(firstAddresses.count == 1 ? "address" : "addresses"))",
            "Settings A: \(first.settings.summary)",
            "Preset B: \(second.name) (\(secondAddresses.count) \(secondAddresses.count == 1 ? "address" : "addresses"))",
            "Settings B: \(second.settings.summary)",
            "",
            "Only in A: \(onlyFirst.count)",
            "Only in B: \(onlySecond.count)",
            "In both: \(both.count)"
        ]
        return lines.joined(separator: "\n").appending("\n")
    }

    private func copyComparison() {
        guard let text = comparisonText() else { return }
        UIPasteboard.general.string = text
        let message = "Comparison copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func shareComparison() {
        guard let text = comparisonText() else { return }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("preset-comparison.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func exportCSV() {
        guard let first = firstPreset, let second = secondPreset else { return }
        var lines: [[String]] = [["Section", "Preset", "Address"]]
        for address in onlyFirst {
            lines.append(["Only in A", first.name, address])
        }
        for address in onlySecond {
            lines.append(["Only in B", second.name, address])
        }
        for address in both {
            lines.append(["In both", first.name, address])
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("preset-comparison.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func exportSectionCSV(_ addresses: [String], sectionTitle: String, preset: CrawlPreset) {
        guard !addresses.isEmpty else {
            showNotice("\(sectionTitle) holds no addresses")
            return
        }
        var lines: [[String]] = [["Section", "Preset", "Address"]]
        for address in addresses {
            lines.append([sectionTitle, preset.name, address])
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileName = "preset-comparison-" + sectionTitle.lowercased().replacingOccurrences(of: " ", with: "-") + ".csv"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    // MARK: - Search

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search addresses", text: $searchText)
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

    private var noMatchCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No addresses match your search")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("None of the addresses in this comparison contain the text typed.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Clear search") {
                searchText = ""
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    // MARK: - Picker cards

    private func pickerRow(first: CrawlPreset, second: CrawlPreset) -> some View {
        HStack(spacing: 12) {
            pickerCard(label: "Preset A", preset: first) {
                pickerSlot = .first
            }
            pickerCard(label: "Preset B", preset: second) {
                pickerSlot = .second
            }
        }
    }

    private func pickerCard(label: String, preset: CrawlPreset, action: @escaping () -> Void) -> some View {
        let count = addresses(of: preset).count
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(label.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(preset.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(count) \(count == 1 ? "address" : "addresses")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(preset.settings.summary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sections

    private var sameAddressesCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Both presets hold the same addresses")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("\(shownBoth.count) \(shownBoth.count == 1 ? "address is" : "addresses are") shared and neither preset has one the other does not.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func saveForLater(_ addresses: [String], sectionTitle: String) {
        guard !addresses.isEmpty else {
            showNotice("\(sectionTitle) holds no addresses")
            return
        }
        var added = 0
        for address in addresses where CrawlLaterStore.shared.add(address) {
            added += 1
        }
        showNotice("Added \(added) \(added == 1 ? "address" : "addresses") to Crawl later")
    }

    private func copyAddresses(_ addresses: [String], sectionTitle: String) {
        guard !addresses.isEmpty else {
            showNotice("\(sectionTitle) holds no addresses")
            return
        }
        UIPasteboard.general.string = addresses.joined(separator: "\n")
        showNotice(addresses.count == 1 ? "Copied 1 address" : "Copied \(addresses.count) addresses")
    }

    private func crawlSection(_ addresses: [String], sectionTitle: String, preset: CrawlPreset) {
        guard !addresses.isEmpty else {
            showNotice("\(sectionTitle) holds no addresses")
            return
        }
        crawlLaunch = CrawlLaunch(addresses: addresses.joined(separator: "\n"), settings: preset.settings)
    }

    private func saveSectionAsPreset(_ addresses: [String], sectionTitle: String, preset: CrawlPreset) {
        guard !addresses.isEmpty else {
            showNotice("\(sectionTitle) holds no addresses")
            return
        }
        let name = "\(preset.name) — \(sectionTitle)"
        presetStore.add(name: name, settings: preset.settings, addresses: addresses)
        showNotice("Preset “\(name)” saved")
    }

    private func shareSection(_ addresses: [String], sectionTitle: String) {
        guard !addresses.isEmpty else {
            showNotice("\(sectionTitle) holds no addresses")
            return
        }
        let text = addresses.joined(separator: "\n") + "\n"
        let fileName = sectionTitle.lowercased().replacingOccurrences(of: " ", with: "-") + ".txt"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func showNotice(_ message: String) {
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func addressRow(_ address: String) -> some View {
        Button {
            openInBrowser(address)
        } label: {
            HStack(spacing: 8) {
                Text(address)
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Image(systemName: "globe")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open \(address) in browser")
    }

    private func openInBrowser(_ address: String) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil else { return }
        browserTarget = BrowserTarget(url: url)
    }

    @ViewBuilder
    private func sectionActionButtons(addresses: [String], title: String, preset: CrawlPreset?) -> some View {
        Button {
            saveForLater(addresses, sectionTitle: title)
        } label: {
            Label("Save for later", systemImage: "clock")
                .font(.footnote.weight(.medium))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        Button {
            copyAddresses(addresses, sectionTitle: title)
        } label: {
            Label("Copy addresses", systemImage: "doc.on.doc")
                .font(.footnote.weight(.medium))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        Button {
            shareSection(addresses, sectionTitle: title)
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
                .font(.footnote.weight(.medium))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        if let preset {
            Button {
                crawlSection(addresses, sectionTitle: title, preset: preset)
            } label: {
                Label("Crawl these addresses", systemImage: "play.fill")
                    .font(.footnote.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button {
                saveSectionAsPreset(addresses, sectionTitle: title, preset: preset)
            } label: {
                Label("Save as preset", systemImage: "bookmark")
                    .font(.footnote.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button {
                exportSectionCSV(addresses, sectionTitle: title, preset: preset)
            } label: {
                Label("Export CSV", systemImage: "tablecells")
                    .font(.footnote.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func sectionCard(title: String, addresses: [String], emptyText: String, showsSaveForLater: Bool = false, sourcePreset: CrawlPreset? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer(minLength: 8)
                Text("\(addresses.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.15), in: Capsule())
            }
            if addresses.isEmpty {
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(addresses.enumerated()), id: \.offset) { index, address in
                    if index > 0 {
                        Divider()
                    }
                    addressRow(address)
                }
            }
            if showsSaveForLater {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        sectionActionButtons(addresses: addresses, title: title, preset: sourcePreset)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        sectionActionButtons(addresses: addresses, title: title, preset: sourcePreset)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }
}

private struct PresetComparePicker: View {
    let presets: [CrawlPreset]
    let excludedID: UUID?
    let onPick: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var candidates: [CrawlPreset] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let others = presets.filter { $0.id != excludedID }
        guard !query.isEmpty else { return others }
        return others.filter { $0.name.lowercased().contains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if candidates.isEmpty {
                    Text("No other preset to compare with yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(candidates) { preset in
                        Button {
                            onPick(preset.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Text(preset.name)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text("\((preset.addresses ?? []).count)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search presets")
            .navigationTitle("Compare with")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}
