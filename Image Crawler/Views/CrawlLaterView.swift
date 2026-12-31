//
//  CrawlLaterView.swift
//  Image Crawler
//
//  Start addresses saved to crawl later, newest first.
//

import SwiftUI

struct CrawlLaterView: View {
    private struct CrawlTarget: Identifiable {
        let id = UUID()
        let address: String
    }

    @ObservedObject private var store = CrawlLaterStore.shared
    @State private var inputText = ""
    @State private var target: CrawlTarget?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 0) {
                inputField
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                if store.addresses.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(store.addresses, id: \.self) { address in
                            row(address)
                                .listRowBackground(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color(.secondarySystemGroupedBackground))
                                )
                                .listRowSeparator(.hidden)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        store.remove(address)
                                    } label: {
                                        Label("Remove", systemImage: "trash")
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
        .navigationTitle("Crawl later")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $target) { item in
            NewCrawlView(initialAddress: item.address)
        }
    }

    private var inputField: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("https://example.com", text: $inputText)
                    .font(.subheadline)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        addAddress()
                    }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Button("Add") {
                addAddress()
            }
            .buttonStyle(.borderedProminent)
            .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            Image(systemName: "bookmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Nothing saved yet")
                .font(.headline)
            Text("Add an address above to keep it here until you want to crawl it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }

    private func row(_ address: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(address)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(host(of: address))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Crawl") {
                target = CrawlTarget(address: address)
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }

    private func host(of address: String) -> String {
        guard let host = URL(string: address)?.host, !host.isEmpty else { return address }
        return host
    }

    private func addAddress() {
        guard store.add(inputText) else { return }
        inputText = ""
    }
}
