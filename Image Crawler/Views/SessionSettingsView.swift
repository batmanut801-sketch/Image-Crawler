//
//  SessionSettingsView.swift
//  Image Crawler
//
//  Editor for the crawl settings stored with one saved session; the next
//  Continue uses whatever is saved here.
//

import SwiftUI

struct SessionSettingsView: View {
    let database: SessionDatabase
    let onSaved: (CrawlSettings) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var settings: CrawlSettings
    @State private var isSaving = false
    @State private var showingPresetPrompt = false
    @State private var presetName = ""

    init(database: SessionDatabase, initialSettings: CrawlSettings, onSaved: @escaping (CrawlSettings) -> Void) {
        self.database = database
        self.onSaved = onSaved
        _settings = State(initialValue: initialSettings)
    }

    var body: some View {
        Form {
            Section {
                Stepper(value: $settings.maxDepth, in: 0...10, step: 1) {
                    valueRow("Max link depth", value: "\(settings.maxDepth)")
                }
                Toggle("Limit to same website", isOn: $settings.sameHostOnly)
                Toggle("Stay inside start folder", isOn: $settings.stayInsideStartFolder)
                Toggle("Ignore query strings", isOn: $settings.ignoreQueryStrings)
            } header: {
                Text("URL depth & scope")
            } footer: {
                Text("Depth 0 crawls only the start page. Each extra level follows the links found on the pages before it. Staying inside the start folder keeps pages within the folder of the start URL. With Ignore query strings on, page addresses that differ only in their ?query part count as the same page.")
            }

            Section {
                Stepper(value: $settings.maxPages, in: 1...5000, step: 10) {
                    valueRow("Max pages", value: "\(settings.maxPages)")
                }
                Stepper(value: $settings.maxPagesPerHost, in: 0...200, step: 5) {
                    valueRow("Pages per host", value: settings.maxPagesPerHost == 0 ? "Off" : "\(settings.maxPagesPerHost)")
                }
                Stepper(value: $settings.maxImages, in: 1...5000, step: 10) {
                    valueRow("Max images", value: "\(settings.maxImages)")
                }
                Stepper(value: $settings.maxImagesPerPage, in: 0...200, step: 5) {
                    valueRow("Images per page", value: settings.maxImagesPerPage == 0 ? "Off" : "\(settings.maxImagesPerPage)")
                }
                Stepper(value: $settings.concurrency, in: 1...32, step: 1) {
                    valueRow("Parallel connections", value: "\(settings.concurrency)")
                }
                Stepper(value: $settings.requestTimeout, in: 3...60, step: 1) {
                    valueRow("Request timeout", value: "\(Int(settings.requestTimeout)) s")
                }
                Stepper(value: $settings.timeLimitMinutes, in: 0...60, step: 1) {
                    valueRow("Time limit", value: settings.timeLimitMinutes == 0 ? "Off" : "\(settings.timeLimitMinutes) min")
                }
                Stepper(value: $settings.dataLimitMegabytes, in: 0...500, step: 10) {
                    valueRow("Data limit", value: settings.dataLimitMegabytes == 0 ? "Off" : "\(settings.dataLimitMegabytes) MB")
                }
            } header: {
                Text("Crawler limits")
            } footer: {
                Text("Parallel connections is how many pages and images are fetched at the same time. Pages per host caps how many pages are crawled from any single host, and Images per page caps how many images are taken from each page. A time limit stops the crawl once that many minutes have passed, and a data limit stops it once that many megabytes of images have been saved; everything found so far stays in the session.")
            }

            Section {
                TextField("Only URLs containing, e.g. gallery, photo", text: $settings.includeTermsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Skip URLs containing, e.g. login, share", text: $settings.excludeTermsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("URL filters")
            } footer: {
                Text("Comma separated terms. When “only” terms are set, a page is crawled only if its address contains one of them. Pages and images containing a “skip” term are ignored.")
            }

            Section {
                Toggle("Images from other hosts", isOn: $settings.allowCrossHostImages)
                Toggle("Skip duplicate images", isOn: $settings.skipDuplicateImages)
                Stepper(value: $settings.minImageBytes, in: 0...5_000_000, step: 1024) {
                    valueRow("Min image size", value: "\(settings.minImageBytes / 1024) KB")
                }
                Stepper(value: $settings.minImageSide, in: 0...4000, step: 50) {
                    valueRow("Min image side", value: settings.minImageSide == 0 ? "Off" : "\(settings.minImageSide) px")
                }
                Stepper(value: $settings.minImageWidth, in: 0...8000, step: 50) {
                    valueRow("Min image width", value: settings.minImageWidth == 0 ? "Off" : "\(settings.minImageWidth) px")
                }
                Stepper(value: $settings.minImageHeight, in: 0...8000, step: 50) {
                    valueRow("Min image height", value: settings.minImageHeight == 0 ? "Off" : "\(settings.minImageHeight) px")
                }
                TextField("Skip image hosts, e.g. ads.example.com, tracker.net", text: $settings.skipHostsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                let blockedCount = CrawlSettings.terms(from: settings.skipHostsText).count
                if blockedCount > 0 {
                    Text(blockedCount == 1 ? "1 host blocked" : "\(blockedCount) hosts blocked")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                TextField("Allowed image hosts, e.g. images.example.com", text: $settings.allowedImageHostsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Toggle("Download JPEG", isOn: $settings.allowJPEG)
                Toggle("Download PNG", isOn: $settings.allowPNG)
                Toggle("Download GIF", isOn: $settings.allowGIF)
                Toggle("Download WebP", isOn: $settings.allowWebP)
            } header: {
                Text("Images")
            } footer: {
                Text("Allowing images from other hosts lets pages pull images hosted on a CDN or a different domain. With duplicate skipping on, an image whose content matches one already saved in the session is not stored again. Skip image hosts is a comma separated list matched against the image's host name, and images from those hosts are ignored. Allowed image hosts, when set, takes images only from the listed hosts and their subdomains, and an empty field allows every host; a host on the skip list is still skipped. The format toggles check the downloaded file's actual type, and switched-off formats are skipped. The minimum width and height are checked after each image has been downloaded, once its real pixel dimensions are known, and an image smaller than either is skipped.")
            }

            Section {
                Toggle("Fill age checks", isOn: $settings.fillAgeGate)
                if settings.fillAgeGate {
                    Stepper(value: $settings.ageGateMonth, in: 1...12) {
                        valueRow("Birth month", value: ageGateMonthName)
                    }
                    Stepper(value: $settings.ageGateDay, in: 1...31) {
                        valueRow("Birth day", value: "\(settings.ageGateDay)")
                    }
                    Stepper(value: $settings.ageGateYear, in: 1900...2015) {
                        valueRow("Birth year", value: "\(settings.ageGateYear)")
                    }
                }
            } header: {
                Text("Age restrictions")
            } footer: {
                Text("When a page asks for a date of birth to enter, the crawler fills in this date, sends the form once and then reads the page behind it. Sites that check age with a script pop-up or a sign-in can still block a crawl.")
            }

            Section {
                Toggle("Respect robots.txt", isOn: $settings.respectRobotsTxt)
                Stepper(value: $settings.hostDelayMilliseconds, in: 0...5000, step: 100) {
                    valueRow("Delay per host", value: settings.hostDelayMilliseconds == 0 ? "Off" : "\(settings.hostDelayMilliseconds) ms")
                }
                Toggle("Open start page first", isOn: $settings.openStartPageFirst)
            } header: {
                Text("Politeness")
            } footer: {
                Text("Before the first request to a website its robots.txt is read, and pages and images it disallows are skipped. The delay waits this long between two requests to the same host. With Open start page first on, the first start address opens in a browser inside the app before each crawl so the site can set its cookies; tap Done there and the crawl uses them.")
            }

            Section("Request") {
                TextField("User-Agent", text: $settings.userAgent)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section {
                Button {
                    presetName = ""
                    showingPresetPrompt = true
                } label: {
                    Label("Save as preset", systemImage: "bookmark")
                }
            } footer: {
                Text("Stores these settings as a named preset in the Presets screen. The session's own saved settings are not changed.")
            }
        }
        .navigationTitle("Session settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    save()
                }
                .disabled(isSaving)
            }
        }
        .alert("Save preset", isPresented: $showingPresetPrompt) {
            TextField("Preset name", text: $presetName)
            Button("Save") {
                PresetStore.shared.add(name: presetName, settings: settings)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the session's settings under this name.")
        }
    }

    private func valueRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var ageGateMonthName: String {
        let names = DateFormatter().monthSymbols ?? []
        let index = settings.ageGateMonth - 1
        return names.indices.contains(index) ? names[index] : "\(settings.ageGateMonth)"
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        let toSave = settings
        Task { @MainActor in
            if let data = try? JSONEncoder().encode(toSave), let json = String(data: data, encoding: .utf8) {
                await database.setMeta("settings", json)
            }
            onSaved(toSave)
            isSaving = false
            dismiss()
        }
    }
}
