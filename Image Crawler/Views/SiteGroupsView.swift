//
//  SiteGroupsView.swift
//  Image Crawler
//
//  Lists built-in and custom groups of sites and adds their addresses to a new
//  crawl, with a sheet for creating and deleting custom groups.
//

import SwiftUI
import UniformTypeIdentifiers

private enum SiteGroupKindFilter: String, CaseIterable, Identifiable {
    case all
    case custom
    case builtIn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All groups"
        case .custom: return "Custom groups"
        case .builtIn: return "Built-in groups"
        }
    }
}

struct SiteGroupsView: View {
    let onAdd: (SiteGroup) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var store = SiteGroupStore.shared
    @State private var editor: GroupEditorRequest?
    @State private var deleteTarget: SiteGroup?
    @State private var renameTarget: SiteGroup?
    @State private var renameText = ""
    @State private var searchText = ""
    @State private var sharePayload: SharePayload?
    @State private var showingImporter = false
    @State private var importMessage: String?
    @State private var copiedNotice: String?
    @State private var showingCompare = false
    @State private var sortByName = false
    @State private var kindFilter: SiteGroupKindFilter = .all
    @State private var brokenLinksGroup: SiteGroup?
    @State private var showingAllBrokenLinks = false

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var orderedGroups: [SiteGroup] {
        let builtIns = SiteGroupStore.builtInGroups
        let pinned = store.customGroups.filter { store.isPinned($0.id) }
        let rest = store.customGroups.filter { !store.isPinned($0.id) }
        return builtIns + ordered(pinned) + ordered(rest)
    }

    private func ordered(_ list: [SiteGroup]) -> [SiteGroup] {
        guard sortByName else { return list }
        return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var kindFilteredGroups: [SiteGroup] {
        let groups = orderedGroups
        switch kindFilter {
        case .all:
            return groups
        case .custom:
            return groups.filter { !$0.isBuiltIn }
        case .builtIn:
            return groups.filter { $0.isBuiltIn }
        }
    }

    private var matchingGroups: [SiteGroup] {
        let query = trimmedQuery
        let groups = kindFilteredGroups
        guard !query.isEmpty else { return groups }
        return groups.filter { group in
            group.name.localizedCaseInsensitiveContains(query)
                || group.sites.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if kindFilter != .all {
                    Section {
                        filterChip(kindFilter.title)
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                if matchingGroups.isEmpty {
                    ContentUnavailableView.search(text: trimmedQuery)
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(matchingGroups) { group in
                            groupRow(group)
                        }
                    } header: {
                        Text("Site groups")
                    } footer: {
                        Text("Add a group's addresses to the Start URLs. Built-in groups collect popular sites; custom groups you create can be edited or deleted.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search groups or sites")
            .navigationTitle("Site groups")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sortByName) {
                            Text("Custom order").tag(false)
                            Text("Name A to Z").tag(true)
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort groups")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Filter", selection: $kindFilter) {
                            ForEach(SiteGroupKindFilter.allCases) { kind in
                                Text(kind.title).tag(kind)
                            }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filter groups")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        AppLog.log("Opening site group comparison")
                        showingCompare = true
                    } label: {
                        Image(systemName: "square.split.2x1")
                    }
                    .disabled(store.groups.count < 2)
                    .accessibilityLabel("Compare groups")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingImporter = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .accessibilityLabel("Import groups")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportCSV()
                    } label: {
                        Image(systemName: "tablecells")
                    }
                    .disabled(matchingGroups.isEmpty)
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareGroups()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(matchingGroups.isEmpty)
                    .accessibilityLabel("Share site groups")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        AppLog.log("Checking the addresses of every listed site group")
                        showingAllBrokenLinks = true
                    } label: {
                        Image(systemName: "link")
                    }
                    .disabled(matchingGroups.isEmpty)
                    .accessibilityLabel("Check all groups")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        savePreset()
                    } label: {
                        Image(systemName: "bookmark")
                    }
                    .disabled(matchingGroups.isEmpty)
                    .accessibilityLabel("Save all groups as a preset")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editor = GroupEditorRequest(id: "new", group: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New group")
                }
            }
            .sheet(item: $editor) { request in
                NewSiteGroupSheet(group: request.group) { name, sites in
                    if let group = request.group {
                        return store.updateGroup(id: group.id, name: name, sites: sites)
                    }
                    return store.addGroup(name: name, sites: sites)
                }
            }
            .sheet(item: $sharePayload) { payload in
                ActivityView(items: payload.urls)
            }
            .sheet(item: $brokenLinksGroup) { group in
                SiteGroupBrokenLinksView(groupName: group.name, addresses: group.sites)
            }
            .sheet(isPresented: $showingAllBrokenLinks) {
                SiteGroupsBrokenLinksView(groups: matchingGroups.map {
                    SiteGroupAddressSet(id: $0.id, name: $0.name, addresses: $0.sites)
                })
            }
            .navigationDestination(isPresented: $showingCompare) {
                SiteGroupCompareView()
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.plainText],
                allowsMultipleSelection: false
            ) { outcome in
                switch outcome {
                case .success(let urls):
                    if let url = urls.first {
                        importGroups(from: url)
                    }
                case .failure:
                    importMessage = "The file could not be opened from Files."
                }
            }
            .alert("Import groups", isPresented: Binding(
                get: { importMessage != nil },
                set: { isOn in
                    if !isOn { importMessage = nil }
                }
            )) {
                Button("OK", role: .cancel) {
                    importMessage = nil
                }
            } message: {
                Text(importMessage ?? "")
            }
            .alert("Rename group", isPresented: Binding(
                get: { renameTarget != nil },
                set: { isOn in
                    if !isOn { renameTarget = nil }
                }
            )) {
                TextField("Group name", text: $renameText)
                    .textInputAutocapitalization(.words)
                Button("Cancel", role: .cancel) {
                    renameTarget = nil
                }
                Button("Save") {
                    if let group = renameTarget {
                        renameGroup(group)
                    }
                    renameTarget = nil
                }
            } message: {
                Text("Enter a new name for this group. Its addresses stay the same.")
            }
            .confirmationDialog(
                deleteTarget.map { "Delete “\($0.name)”?" } ?? "Delete group?",
                isPresented: Binding(
                    get: { deleteTarget != nil },
                    set: { isOn in
                        if !isOn { deleteTarget = nil }
                    }
                ),
                titleVisibility: .visible,
                presenting: deleteTarget
            ) { group in
                Button("Delete", role: .destructive) {
                    store.deleteGroup(group)
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Removes this custom group. Addresses already added to a crawl stay.")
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
        }
    }

    private func filterChip(_ name: String) -> some View {
        HStack {
            Button {
                kindFilter = .all
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .font(.caption2)
                    Text(name)
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(name) filter")
            Spacer(minLength: 0)
        }
    }

    private func copyAddresses(of group: SiteGroup) {
        guard !group.sites.isEmpty else { return }
        UIPasteboard.general.string = group.sites.joined(separator: "\n")
        let message = "Copied \(group.sites.count) \(group.sites.count == 1 ? "address" : "addresses")"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func saveForLater(of group: SiteGroup) {
        guard !group.sites.isEmpty else { return }
        var added = 0
        for site in group.sites where CrawlLaterStore.shared.add(site) {
            added += 1
        }
        copiedNotice = "Added \(added) \(added == 1 ? "address" : "addresses") to Crawl later"
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == "Added \(added) \(added == 1 ? "address" : "addresses") to Crawl later" {
                copiedNotice = nil
            }
        }
    }

    private func duplicateGroup(_ group: SiteGroup) {
        guard let copy = store.addGroup(name: "\(group.name) copy", sites: group.sites) else { return }
        let message = "Created “\(copy.name)”"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func renameGroup(_ group: SiteGroup) {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showNotice("Enter a name for the group")
            return
        }
        guard store.updateGroup(id: group.id, name: trimmed, sites: group.sites) != nil else {
            showNotice("The group could not be renamed")
            return
        }
        showNotice("Renamed to “\(trimmed)”")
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

    private func savePreset() {
        let listed = matchingGroups
        guard !listed.isEmpty else { return }
        let addresses = SiteGroupStore.normalizedSites(listed.flatMap { $0.sites })
        guard !addresses.isEmpty else {
            showNotice("No addresses to save")
            return
        }
        let name: String
        if listed.count == 1 {
            name = listed[0].name
        } else {
            name = "Site groups (\(listed.count) groups)"
        }
        PresetStore.shared.add(name: name, settings: CrawlSettings(), addresses: addresses)
        showNotice("Preset “\(name)” saved")
    }

    private func shareGroups() {
        let listed = matchingGroups
        guard !listed.isEmpty else { return }
        var blocks: [String] = []
        for group in listed {
            blocks.append(([group.name] + group.sites).joined(separator: "\n"))
        }
        let text = blocks.joined(separator: "\n\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("site-groups.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private func exportCSV() {
        let listed = matchingGroups
        guard !listed.isEmpty else { return }
        var lines: [[String]] = [["Group", "Address"]]
        for group in listed {
            for site in group.sites {
                lines.append([group.name, site])
            }
        }
        let csv = lines.map { line in line.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("site-groups.csv")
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

    private func importGroups(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url) else {
            importMessage = "The file could not be read."
            return
        }
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        var groups: [(name: String, sites: [String])] = []
        var currentName: String?
        var currentLines: [String] = []
        func flushCurrent() {
            guard let name = currentName else { return }
            let sites = SiteGroupStore.normalizedSites(currentLines)
            if !sites.isEmpty {
                groups.append((name: name, sites: sites))
            }
            currentName = nil
            currentLines = []
        }
        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                flushCurrent()
            } else if currentName == nil {
                if !trimmed.hasPrefix("#") {
                    currentName = trimmed
                }
            } else {
                currentLines.append(trimmed)
            }
        }
        flushCurrent()
        guard !groups.isEmpty else {
            importMessage = "No usable groups were found in “\(url.lastPathComponent)”."
            return
        }
        var added = 0
        for group in groups where store.addGroup(name: group.name, sites: group.sites) != nil {
            added += 1
        }
        let total = groups.count
        if added == total {
            importMessage = "Added \(added) group\(added == 1 ? "" : "s") from the file."
        } else {
            importMessage = "Added \(added) of \(total) groups from the file."
        }
    }

    private func visibleSites(for group: SiteGroup) -> [String] {
        let query = trimmedQuery
        guard !query.isEmpty, !group.name.localizedCaseInsensitiveContains(query) else { return group.sites }
        return group.sites.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    private func groupRow(_ group: SiteGroup) -> some View {
        DisclosureGroup {
            ForEach(visibleSites(for: group), id: \.self) { site in
                Text(site)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Button {
                AppLog.log("Added site group “\(group.name)” (\(group.sites.count) addresses) to a new crawl")
                onAdd(group)
                dismiss()
            } label: {
                Label("Add all \(group.sites.count) addresses", systemImage: "plus.circle")
                    .font(.subheadline.weight(.medium))
            }
            Button {
                copyAddresses(of: group)
            } label: {
                Label("Copy addresses", systemImage: "doc.on.doc")
                    .font(.subheadline)
            }
            if !group.isBuiltIn {
                Button {
                    editor = GroupEditorRequest(id: group.id, group: group)
                } label: {
                    Label("Edit group", systemImage: "pencil")
                        .font(.subheadline)
                }
                Button(role: .destructive) {
                    deleteTarget = group
                } label: {
                    Label("Delete group", systemImage: "trash")
                        .font(.subheadline)
                }
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if store.isPinned(group.id) {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Pinned")
                        }
                        Text(group.name)
                            .font(.headline)
                    }
                    Text("\(group.sites.count) \(group.sites.count == 1 ? "site" : "sites")\(group.isBuiltIn ? "" : " · Custom")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
        }
        .contextMenu {
            Button {
                AppLog.log("Added site group “\(group.name)” (\(group.sites.count) addresses) to a new crawl")
                onAdd(group)
                dismiss()
            } label: {
                Label("Add all addresses", systemImage: "plus.circle")
            }
            Button {
                copyAddresses(of: group)
            } label: {
                Label("Copy addresses", systemImage: "doc.on.doc")
            }
            Button {
                saveForLater(of: group)
            } label: {
                Label("Save for later", systemImage: "clock")
            }
            Button {
                AppLog.log("Checking image links of site group “\(group.name)”")
                brokenLinksGroup = group
            } label: {
                Label("Check image links", systemImage: "link")
            }
            .disabled(group.sites.isEmpty)
            if !group.isBuiltIn {
                Button {
                    editor = GroupEditorRequest(id: group.id, group: group)
                } label: {
                    Label("Edit group", systemImage: "pencil")
                }
                Button {
                    renameText = group.name
                    renameTarget = group
                } label: {
                    Label("Rename group", systemImage: "text.cursor")
                }
                Button {
                    duplicateGroup(group)
                } label: {
                    Label("Duplicate group", systemImage: "plus.square.on.square")
                }
                Button {
                    store.setPinned(group.id, pinned: !store.isPinned(group.id))
                } label: {
                    Label(
                        store.isPinned(group.id) ? "Unpin group" : "Pin group",
                        systemImage: store.isPinned(group.id) ? "pin.slash" : "pin"
                    )
                }
                Button(role: .destructive) {
                    deleteTarget = group
                } label: {
                    Label("Delete group", systemImage: "trash")
                }
            }
        }
    }
}

private struct GroupEditorRequest: Identifiable {
    let id: String
    let group: SiteGroup?
}

struct NewSiteGroupSheet: View {
    let group: SiteGroup?
    let onCreate: (String, [String]) -> SiteGroup?

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var sitesText: String
    @State private var errorMessage: String?

    init(group: SiteGroup? = nil, onCreate: @escaping (String, [String]) -> SiteGroup?) {
        self.group = group
        self.onCreate = onCreate
        _name = State(initialValue: group?.name ?? "")
        _sitesText = State(initialValue: group?.sites.joined(separator: "\n") ?? "")
    }

    private var isEditing: Bool {
        group != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Group name") {
                    TextField("Group name", text: $name)
                        .textInputAutocapitalization(.words)
                }
                Section {
                    TextEditor(text: $sitesText)
                        .frame(minHeight: 140)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Sites")
                } footer: {
                    Text("One address per line. Only http and https addresses are kept.")
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit group" : "New group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isEditing ? "Save" : "Add") {
                        create()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func create() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Enter a name for the group."
            return
        }
        let sites = SiteGroupStore.normalizedSites(sitesText.components(separatedBy: .newlines))
        guard !sites.isEmpty else {
            errorMessage = "Enter at least one valid http or https address, one per line."
            return
        }
        guard onCreate(trimmedName, sites) != nil else {
            errorMessage = isEditing ? "The group could not be updated." : "The group could not be created."
            return
        }
        dismiss()
    }
}
