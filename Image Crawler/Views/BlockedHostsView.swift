//
//  BlockedHostsView.swift
//  Image Crawler
//
//  Every host in the Skip image hosts setting, with an add field and
//  an Unblock action on each row.
//

import SwiftUI
import UIKit

struct BlockedHostsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @State private var inputText = ""
    @State private var searchText = ""
    @State private var sharePayload: SharePayload?
    @State private var copiedNotice: String?

    private var blockedHosts: [String] {
        var seen: Set<String> = []
        return CrawlSettings.terms(from: settingsStore.settings.skipHostsText).filter { seen.insert($0).inserted }
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredHosts: [String] {
        guard !query.isEmpty else { return blockedHosts }
        return blockedHosts.filter { $0.lowercased().contains(query) }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 0) {
                inputField
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                if blockedHosts.isEmpty {
                    emptyState
                } else {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    if filteredHosts.isEmpty {
                        noMatchCard
                            .padding(.horizontal, 16)
                        Spacer(minLength: 0)
                    } else {
                        List {
                            ForEach(filteredHosts, id: \.self) { host in
                                row(host)
                                    .listRowBackground(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(Color(.secondarySystemGroupedBackground))
                                    )
                                    .listRowSeparator(.hidden)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            unblock(host)
                                        } label: {
                                            Label("Unblock", systemImage: "hand.raised.slash")
                                        }
                                    }
                                    .contextMenu {
                                        Button {
                                            copyHost(host)
                                        } label: {
                                            Label("Copy host", systemImage: "doc.on.doc")
                                        }
                                    }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .listRowSpacing(10)
                    }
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
                    .transition(.opacity)
            }
        }
        .navigationTitle("Blocked hosts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !blockedHosts.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareHosts()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share blocked hosts")
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
    }

    private func shareHosts() {
        let hosts = blockedHosts
        guard !hosts.isEmpty else { return }
        let text = hosts.joined(separator: "\n")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("blocked-hosts.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            sharePayload = nil
        }
    }

    private var inputField: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("ads.example.com", text: $inputText)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        addHost()
                    }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Button("Add") {
                addHost()
            }
            .buttonStyle(.borderedProminent)
            .disabled(trimmedInput.isEmpty)
        }
    }

    private var trimmedInput: String {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search blocked hosts", text: $searchText)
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
        VStack(alignment: .leading, spacing: 10) {
            Text("No blocked host matches “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Clear search") {
                searchText = ""
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            Image(systemName: "shield")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No blocked hosts")
                .font(.headline)
            Text("Add a host above and future crawls will ignore its images.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }

    private func row(_ host: String) -> some View {
        HStack(spacing: 12) {
            Text(host)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Button("Unblock") {
                unblock(host)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func addHost() {
        let name = trimmedInput.lowercased()
        guard !name.isEmpty else { return }
        var hosts = CrawlSettings.terms(from: settingsStore.settings.skipHostsText)
        if !hosts.contains(name) {
            hosts.append(name)
            settingsStore.settings.skipHostsText = hosts.joined(separator: ", ")
        }
        inputText = ""
    }

    private func copyHost(_ host: String) {
        UIPasteboard.general.string = host
        let message = "Host copied"
        copiedNotice = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedNotice == message {
                copiedNotice = nil
            }
        }
    }

    private func unblock(_ host: String) {
        let remaining = CrawlSettings.terms(from: settingsStore.settings.skipHostsText).filter { $0 != host }
        settingsStore.settings.skipHostsText = remaining.joined(separator: ", ")
    }
}
