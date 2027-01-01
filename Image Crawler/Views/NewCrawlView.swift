//
//  NewCrawlView.swift
//  Image Crawler
//

import SwiftUI
import UniformTypeIdentifiers

struct NewCrawlView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settingsStore: SettingsStore
    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var presetStore = PresetStore.shared
    @ObservedObject private var recentStore = RecentAddressStore.shared

    @State private var urlText = ""
    @State private var nameText = ""
    @State private var selectedPresetID: UUID?
    @State private var didApplyDefaultPreset = false
    @State private var starting = false
    @State private var errorMessage: String?
    @State private var run: CrawlRun?
    @State private var firstPageRequest: FirstPageRequest?
    @State private var pendingStart: PendingStart?
    @State private var showingSitemapPrompt = false
    @State private var sitemapAddress = ""
    @State private var isImportingSitemap = false
    @State private var sitemapMessage: String?
    @State private var showingAddressFilePicker = false
    @State private var addressFileMessage: String?
    @State private var showingSiteGroups = false
    @State private var siteGroupMessage: String?

    private struct PendingStart {
        let urls: [URL]
        let sessionName: String
        let settings: CrawlSettings
    }

    private let initialSettings: CrawlSettings?

    init(initialSettings: CrawlSettings? = nil, initialAddress: String? = nil) {
        self.initialSettings = initialSettings
        _urlText = State(initialValue: initialAddress ?? "")
    }

    var body: some View {
        NavigationStack {
            Group {
                if let run {
                    LiveCrawlView(run: run, onDone: { dismiss() })
                } else {
                    form
                }
            }
            .onDisappear {
                run?.stop()
            }
            .onAppear {
                applyDefaultPresetIfNeeded()
            }
            .sheet(item: $firstPageRequest, onDismiss: {
                startPendingCrawl()
            }) { request in
                FirstPageBrowserView(request: request) { proceed in
                    if !proceed {
                        pendingStart = nil
                        starting = false
                    }
                    firstPageRequest = nil
                }
            }
            .alert("Import sitemap", isPresented: $showingSitemapPrompt) {
                TextField("https://example.com/sitemap.xml", text: $sitemapAddress)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Import") { importSitemap() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Enter the address of a sitemap.xml file. Its page addresses are added to the start addresses.")
            }
            .fileImporter(
                isPresented: $showingAddressFilePicker,
                allowedContentTypes: [.plainText],
                allowsMultipleSelection: false
            ) { outcome in
                switch outcome {
                case .success(let urls):
                    if let url = urls.first {
                        importAddressFile(url)
                    }
                case .failure:
                    errorMessage = "The file could not be opened from Files."
                }
            }
            .sheet(isPresented: $showingSiteGroups) {
                SiteGroupsView { group in
                    applySiteGroup(group)
                }
            }
        }
    }

    private func applyDefaultPresetIfNeeded() {
        guard !didApplyDefaultPreset else { return }
        didApplyDefaultPreset = true
        if let initialSettings {
            settingsStore.settings = initialSettings
            return
        }
        if let preset = presetStore.defaultPreset() {
            selectedPresetID = preset.id
            applyPreset(preset)
        }
    }

    private func applyPreset(_ preset: CrawlPreset) {
        settingsStore.settings = preset.settings
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty, let addresses = preset.addresses, !addresses.isEmpty {
            urlText = addresses.joined(separator: "\n")
        }
    }

    private var form: some View {
        Form {
            Section {
                TextField("https://example.com\nhttps://another.example.org", text: $urlText, axis: .vertical)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .lineLimit(1...6)
                let blockedHosts = blockedStartHosts
                if !blockedHosts.isEmpty {
                    ForEach(Array(blockedHosts.enumerated()), id: \.element) { index, host in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                            Text("\(host) is blocked, so its images will be skipped.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            Button("Unblock") { unblock(host) }
                                .font(.footnote.weight(.semibold))
                                .buttonStyle(.borderless)
                            if index == 0 {
                                NavigationLink {
                                    BlockedHostsView()
                                } label: {
                                    Text("Blocked hosts")
                                        .font(.footnote.weight(.semibold))
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
                if !recentStore.addresses.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(recentStore.addresses, id: \.self) { address in
                                Button {
                                    applyRecent(address)
                                } label: {
                                    Label(address, systemImage: "clock.arrow.circlepath")
                                        .font(.footnote)
                                        .foregroundStyle(accent)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: 240, alignment: .leading)
                                        .background(accent.opacity(0.12), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
                Button {
                    sitemapAddress = ""
                    showingSitemapPrompt = true
                } label: {
                    HStack {
                        Label("Import sitemap", systemImage: "globe")
                        if isImportingSitemap {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isImportingSitemap)
                if let sitemapMessage {
                    Label(sitemapMessage, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
                Button {
                    showingAddressFilePicker = true
                } label: {
                    Label("Import addresses", systemImage: "doc.text")
                }
                if let addressFileMessage {
                    Label(addressFileMessage, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
                Button {
                    showingSiteGroups = true
                } label: {
                    Label("Site groups", systemImage: "square.grid.2x2")
                }
                if let siteGroupMessage {
                    Label(siteGroupMessage, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            } header: {
                Text("Start URLs")
            } footer: {
                Text(recentStore.addresses.isEmpty ? "One address per line. Every address is crawled into the same session with the same settings." : "One address per line. Every address is crawled into the same session with the same settings. Tap a recent address to reuse it.")
            }

            Section("Session name") {
                TextField(defaultName.isEmpty ? "Optional" : defaultName, text: $nameText)
            }

            Section {
                if presetStore.presets.isEmpty {
                    Text("No presets saved yet")
                        .foregroundStyle(.secondary)
                } else {
                    Menu {
                        Button("None") {
                            selectedPresetID = nil
                        }
                        ForEach(presetStore.presets) { preset in
                            Button(preset.name) {
                                selectedPresetID = preset.id
                                applyPreset(preset)
                            }
                        }
                    } label: {
                        HStack {
                            Label(selectedPresetName ?? "Choose a preset", systemImage: "bookmark")
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Preset")
            } footer: {
                Text("Picking a preset applies its settings to this crawl.")
            }

            Section {
                NavigationLink {
                    SettingsView()
                } label: {
                    HStack {
                        Label("Crawl settings", systemImage: "slider.horizontal.3")
                        Spacer()
                        Text(settingsStore.settings.summary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Depth, page and image limits, threads, URL filters and image rules.")
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button(action: startCrawl) {
                    HStack {
                        Spacer()
                        if starting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Label("Start crawl", systemImage: "play.fill")
                        }
                        Spacer()
                    }
                    .frame(minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .disabled(starting || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("New Crawl")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { dismiss() }
            }
        }
    }

    private var selectedPresetName: String? {
        guard let selectedPresetID else { return nil }
        return presetStore.presets.first { $0.id == selectedPresetID }?.name
    }

    private var blockedStartHosts: [String] {
        let entries = settingsStore.settings.skipHosts
        guard !entries.isEmpty else { return [] }
        var hosts: [String] = []
        for line in urlText.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
            guard let url = URL(string: candidate), let host = url.host?.lowercased(), !host.isEmpty else { continue }
            hosts.append(host)
        }
        guard !hosts.isEmpty else { return [] }
        var matches: [String] = []
        for entry in entries {
            let blocked = entry.hasPrefix("www.") ? String(entry.dropFirst(4)) : entry
            guard !blocked.isEmpty else { continue }
            if hosts.contains(where: { $0 == blocked || $0.hasSuffix("." + blocked) }), !matches.contains(entry) {
                matches.append(entry)
            }
        }
        return matches
    }

    private func unblock(_ entry: String) {
        let remaining = CrawlSettings.terms(from: settingsStore.settings.skipHostsText).filter { $0 != entry }
        settingsStore.settings.skipHostsText = remaining.joined(separator: ", ")
    }

    private func applyRecent(_ address: String) {
        let existing = urlText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if existing.isEmpty {
            urlText = address
        } else if !existing.contains(address) {
            urlText = (existing + [address]).joined(separator: "\n")
        }
    }

    private func importSitemap() {
        let address = sitemapAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, !isImportingSitemap else { return }
        isImportingSitemap = true
        sitemapMessage = nil
        errorMessage = nil
        let userAgent = settingsStore.settings.userAgent
        Task { @MainActor in
            do {
                let result = try await SitemapImporter.importPageURLs(from: address, userAgent: userAgent)
                let added = addAddresses(result.pageURLs.map { $0.absoluteString })
                let total = result.pageURLs.count
                if added == 0 {
                    sitemapMessage = "All \(total) page addresses from the sitemap are already listed."
                } else if added == total {
                    sitemapMessage = "Added \(added) address\(added == 1 ? "" : "es") from the sitemap."
                } else {
                    sitemapMessage = "Added \(added) new address\(added == 1 ? "" : "es") from the sitemap (\(total - added) already listed)."
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            isImportingSitemap = false
        }
    }

    private func importAddressFile(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        addressFileMessage = nil
        errorMessage = nil
        guard let data = try? Data(contentsOf: url) else {
            errorMessage = "The file could not be read."
            return
        }
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        var usable: [String] = []
        var seen = Set<String>()
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
            guard let parsed = URL(string: candidate),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = parsed.host,
                  !host.isEmpty else { continue }
            if seen.insert(parsed.absoluteString).inserted {
                usable.append(parsed.absoluteString)
            }
        }
        guard !usable.isEmpty else {
            errorMessage = "No usable addresses were found in “\(url.lastPathComponent)”."
            return
        }
        let added = addAddresses(usable)
        let total = usable.count
        if added == 0 {
            addressFileMessage = "All \(total) address\(total == 1 ? "" : "es") from the file \(total == 1 ? "is" : "are") already listed."
        } else if added == total {
            addressFileMessage = "Added \(added) address\(added == 1 ? "" : "es") from the file."
        } else {
            addressFileMessage = "Added \(added) new address\(added == 1 ? "" : "es") from the file (\(total - added) already listed)."
        }
    }

    private func applySiteGroup(_ group: SiteGroup) {
        sitemapMessage = nil
        addressFileMessage = nil
        errorMessage = nil
        let added = addAddresses(group.sites)
        let total = group.sites.count
        if added == 0 {
            siteGroupMessage = "All \(total) address\(total == 1 ? "" : "es") from “\(group.name)” are already listed."
        } else if added == total {
            siteGroupMessage = "Added \(added) address\(added == 1 ? "" : "es") from “\(group.name)”."
        } else {
            siteGroupMessage = "Added \(added) new address\(added == 1 ? "" : "es") from “\(group.name)” (\(total - added) already listed)."
        }
    }

    private func addAddresses(_ addresses: [String]) -> Int {
        var lines = urlText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var seen = Set(lines)
        var added = 0
        for address in addresses where seen.insert(address).inserted {
            lines.append(address)
            added += 1
        }
        if added > 0 {
            urlText = lines.joined(separator: "\n")
        }
        return added
    }

    private func parseStartURLs() -> [URL]? {
        var seen = Set<String>()
        var urls: [URL] = []
        for line in urlText.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
            guard let url = URL(string: candidate),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = url.host,
                  !host.isEmpty else {
                return nil
            }
            if seen.insert(url.absoluteString).inserted {
                urls.append(url)
            }
        }
        return urls.isEmpty ? nil : urls
    }

    private var defaultName: String {
        guard let urls = parseStartURLs(), let first = urls.first else { return "" }
        let host = first.host ?? "Crawl"
        return urls.count > 1 ? "\(host) +\(urls.count - 1)" : host
    }

    private func startCrawl() {
        guard !starting, run == nil else { return }
        guard let urls = parseStartURLs() else {
            errorMessage = "Enter at least one valid http or https address, one per line."
            return
        }
        errorMessage = nil
        starting = true
        let typedName = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstHost = urls[0].host ?? "Crawl"
        let fallbackName = urls.count > 1 ? "\(firstHost) +\(urls.count - 1)" : firstHost
        let sessionName = typedName.isEmpty ? fallbackName : typedName
        let settings = settingsStore.settings
        if let request = FirstPageRequest.make(urls: urls, settings: settings) {
            pendingStart = PendingStart(urls: urls, sessionName: sessionName, settings: settings)
            firstPageRequest = request
            return
        }
        beginCrawl(urls: urls, sessionName: sessionName, settings: settings)
    }

    private func startPendingCrawl() {
        guard let pending = pendingStart else { return }
        pendingStart = nil
        starting = true
        beginCrawl(urls: pending.urls, sessionName: pending.sessionName, settings: pending.settings)
    }

    private func beginCrawl(urls: [URL], sessionName: String, settings: CrawlSettings) {
        Task { @MainActor in
            do {
                let session = try await SessionStore.create(name: sessionName, startURLs: urls, settings: settings)
                RecentAddressStore.shared.record(urls)
                let crawlRun = CrawlRun(startURLs: urls, sessionName: sessionName, sessionID: session.id, settings: settings, database: session.database)
                self.run = crawlRun
                self.starting = false
                crawlRun.start()
            } catch {
                self.errorMessage = error.localizedDescription
                self.starting = false
            }
        }
    }
}
