//
//  SiteGroupsView.swift
//  Image Crawler
//
//  Lists built-in and custom groups of sites and adds their addresses to a new
//  crawl, with a sheet for creating and deleting custom groups.
//

import SwiftUI

struct SiteGroupsView: View {
    let onAdd: (SiteGroup) -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = SiteGroupStore.shared
    @State private var editor: GroupEditorRequest?
    @State private var deleteTarget: SiteGroup?
    @State private var searchText = ""
    @State private var sharePayload: SharePayload?

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingGroups: [SiteGroup] {
        let query = trimmedQuery
        guard !query.isEmpty else { return store.groups }
        return store.groups.filter { group in
            group.name.localizedCaseInsensitiveContains(query)
                || group.sites.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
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
        }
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
                onAdd(group)
                dismiss()
            } label: {
                Label("Add all \(group.sites.count) addresses", systemImage: "plus.circle")
                    .font(.subheadline.weight(.medium))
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
                    Text(group.name)
                        .font(.headline)
                    Text("\(group.sites.count) \(group.sites.count == 1 ? "site" : "sites")\(group.isBuiltIn ? "" : " · Custom")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
        }
        .contextMenu {
            Button {
                onAdd(group)
                dismiss()
            } label: {
                Label("Add all addresses", systemImage: "plus.circle")
            }
            if !group.isBuiltIn {
                Button {
                    editor = GroupEditorRequest(id: group.id, group: group)
                } label: {
                    Label("Edit group", systemImage: "pencil")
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
