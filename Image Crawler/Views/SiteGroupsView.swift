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
    @State private var showingNewGroup = false
    @State private var deleteTarget: SiteGroup?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.groups) { group in
                        groupRow(group)
                    }
                } header: {
                    Text("Site groups")
                } footer: {
                    Text("Add a group's addresses to the Start URLs. Built-in groups collect popular sites; custom groups you create can be deleted.")
                }
            }
            .listStyle(.insetGrouped)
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
                        showingNewGroup = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New group")
                }
            }
            .sheet(isPresented: $showingNewGroup) {
                NewSiteGroupSheet { name, sites in
                    store.addGroup(name: name, sites: sites)
                }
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

    private func groupRow(_ group: SiteGroup) -> some View {
        DisclosureGroup {
            ForEach(group.sites, id: \.self) { site in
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
                Button(role: .destructive) {
                    deleteTarget = group
                } label: {
                    Label("Delete group", systemImage: "trash")
                }
            }
        }
    }
}

struct NewSiteGroupSheet: View {
    let onCreate: (String, [String]) -> SiteGroup?

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var sitesText = ""
    @State private var errorMessage: String?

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
            .navigationTitle("New group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add") {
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
            errorMessage = "The group could not be created."
            return
        }
        dismiss()
    }
}
