//
//  NewCrawlView.swift
//  Image Crawler
//

import SwiftUI

struct NewCrawlView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var urlText = ""
    @State private var nameText = ""
    @State private var starting = false
    @State private var errorMessage: String?
    @State private var run: CrawlRun?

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
        }
    }

    private var form: some View {
        Form {
            Section {
                TextField("https://example.com", text: $urlText)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(startCrawl)
            } header: {
                Text("Start URL")
            } footer: {
                Text("The address the crawl begins at. http and https both work.")
            }

            Section("Session name") {
                TextField(defaultName.isEmpty ? "Optional" : defaultName, text: $nameText)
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

    private var normalizedText: String {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        if trimmed.contains("://") { return trimmed }
        return "https://" + trimmed
    }

    private var defaultName: String {
        guard let url = URL(string: normalizedText), url.scheme != nil else { return "" }
        return url.host ?? ""
    }

    private var parsedURL: URL? {
        let text = normalizedText
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    private func startCrawl() {
        guard !starting, run == nil else { return }
        guard let url = parsedURL else {
            errorMessage = "Enter a valid http or https address."
            return
        }
        errorMessage = nil
        starting = true
        let typedName = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        let sessionName = typedName.isEmpty ? (url.host ?? "Crawl") : typedName
        let settings = settingsStore.settings
        Task { @MainActor in
            do {
                let session = try await SessionStore.create(name: sessionName, startURL: url.absoluteString, settings: settings)
                let crawlRun = CrawlRun(startURL: url, sessionName: sessionName, settings: settings, database: session.database)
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
