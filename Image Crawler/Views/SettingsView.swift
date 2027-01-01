//
//  SettingsView.swift
//  Image Crawler
//

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var lockStore: AppLockStore
    @EnvironmentObject private var appearanceStore: AppearanceStore
    @ObservedObject private var retentionStore = RecentlyDeletedRetentionStore.shared
    @ObservedObject private var notificationStore = CrawlNotificationStore.shared

    var body: some View {
        Form {
            Section {
                Toggle("Require Face ID", isOn: $lockStore.requireFaceID)
            } footer: {
                Text("When on, opening the app or returning to it asks for Face ID or your passcode before showing your crawls.")
            }

            Section {
                Picker("Appearance", selection: $appearanceStore.appearance) {
                    ForEach(AppearanceChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Appearance")
            } footer: {
                Text("System follows the device's light or dark setting. The choice applies to the whole app, including its sheets and the image viewer.")
            }

            Section {
                HStack(spacing: 14) {
                    ForEach(AccentChoice.allCases) { choice in
                        Button {
                            appearanceStore.accent = choice
                        } label: {
                            Circle()
                                .fill(choice.color)
                                .frame(width: 28, height: 28)
                                .overlay {
                                    if appearanceStore.accent == choice {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(choice.title)
                        .accessibilityAddTraits(appearanceStore.accent == choice ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Accent colour")
            } footer: {
                Text("Sets the colour used for buttons, links and highlights across the app.")
            }

            Section {
                Stepper(value: $settingsStore.settings.maxDepth, in: 0...10, step: 1) {
                    valueRow("Max link depth", value: "\(settingsStore.settings.maxDepth)")
                }
                Toggle("Limit to same website", isOn: $settingsStore.settings.sameHostOnly)
                Toggle("Stay inside start folder", isOn: $settingsStore.settings.stayInsideStartFolder)
                Toggle("Ignore query strings", isOn: $settingsStore.settings.ignoreQueryStrings)
            } header: {
                Text("URL depth & scope")
            } footer: {
                Text("Depth 0 crawls only the start page. Each extra level follows the links found on the pages before it. Staying inside the start folder keeps pages within the folder of the start URL. With Ignore query strings on, page addresses that differ only in their ?query part count as the same page.")
            }

            Section {
                Stepper(value: $settingsStore.settings.maxPages, in: 1...5000, step: 10) {
                    valueRow("Max pages", value: "\(settingsStore.settings.maxPages)")
                }
                Stepper(value: $settingsStore.settings.maxPagesPerHost, in: 0...200, step: 5) {
                    valueRow("Pages per host", value: settingsStore.settings.maxPagesPerHost == 0 ? "Off" : "\(settingsStore.settings.maxPagesPerHost)")
                }
                Stepper(value: $settingsStore.settings.maxImages, in: 1...5000, step: 10) {
                    valueRow("Max images", value: "\(settingsStore.settings.maxImages)")
                }
                Stepper(value: $settingsStore.settings.maxImagesPerPage, in: 0...200, step: 5) {
                    valueRow("Images per page", value: settingsStore.settings.maxImagesPerPage == 0 ? "Off" : "\(settingsStore.settings.maxImagesPerPage)")
                }
                Stepper(value: $settingsStore.settings.concurrency, in: 1...32, step: 1) {
                    valueRow("Parallel connections", value: "\(settingsStore.settings.concurrency)")
                }
                Stepper(value: $settingsStore.settings.requestTimeout, in: 3...60, step: 1) {
                    valueRow("Request timeout", value: "\(Int(settingsStore.settings.requestTimeout)) s")
                }
                Stepper(value: $settingsStore.settings.timeLimitMinutes, in: 0...60, step: 1) {
                    valueRow("Time limit", value: settingsStore.settings.timeLimitMinutes == 0 ? "Off" : "\(settingsStore.settings.timeLimitMinutes) min")
                }
                Stepper(value: $settingsStore.settings.dataLimitMegabytes, in: 0...500, step: 10) {
                    valueRow("Data limit", value: settingsStore.settings.dataLimitMegabytes == 0 ? "Off" : "\(settingsStore.settings.dataLimitMegabytes) MB")
                }
            } header: {
                Text("Crawler limits")
            } footer: {
                Text("Parallel connections is how many pages and images are fetched at the same time. Pages per host caps how many pages are crawled from any single host, and Images per page caps how many images are taken from each page. A time limit stops the crawl once that many minutes have passed, and a data limit stops it once that many megabytes of images have been saved; everything found so far stays in the session.")
            }

            Section {
                TextField("Only URLs containing, e.g. gallery, photo", text: $settingsStore.settings.includeTermsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Skip URLs containing, e.g. login, share", text: $settingsStore.settings.excludeTermsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("URL filters")
            } footer: {
                Text("Comma separated terms. When “only” terms are set, a page is crawled only if its address contains one of them. Pages and images containing a “skip” term are ignored.")
            }

            Section {
                Toggle("Images from other hosts", isOn: $settingsStore.settings.allowCrossHostImages)
                Toggle("Skip duplicate images", isOn: $settingsStore.settings.skipDuplicateImages)
                Stepper(value: $settingsStore.settings.minImageBytes, in: 0...5_000_000, step: 1024) {
                    valueRow("Min image size", value: "\(settingsStore.settings.minImageBytes / 1024) KB")
                }
                Stepper(value: $settingsStore.settings.minImageSide, in: 0...4000, step: 50) {
                    valueRow("Min image side", value: settingsStore.settings.minImageSide == 0 ? "Off" : "\(settingsStore.settings.minImageSide) px")
                }
                Stepper(value: $settingsStore.settings.minImageWidth, in: 0...8000, step: 50) {
                    valueRow("Min image width", value: settingsStore.settings.minImageWidth == 0 ? "Off" : "\(settingsStore.settings.minImageWidth) px")
                }
                Stepper(value: $settingsStore.settings.minImageHeight, in: 0...8000, step: 50) {
                    valueRow("Min image height", value: settingsStore.settings.minImageHeight == 0 ? "Off" : "\(settingsStore.settings.minImageHeight) px")
                }
                TextField("Skip image hosts, e.g. ads.example.com, tracker.net", text: $settingsStore.settings.skipHostsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                let blockedCount = CrawlSettings.terms(from: settingsStore.settings.skipHostsText).count
                if blockedCount > 0 {
                    Text(blockedCount == 1 ? "1 host blocked" : "\(blockedCount) hosts blocked")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                TextField("Allowed image hosts, e.g. images.example.com", text: $settingsStore.settings.allowedImageHostsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Toggle("Download JPEG", isOn: $settingsStore.settings.allowJPEG)
                Toggle("Download PNG", isOn: $settingsStore.settings.allowPNG)
                Toggle("Download GIF", isOn: $settingsStore.settings.allowGIF)
                Toggle("Download WebP", isOn: $settingsStore.settings.allowWebP)
            } header: {
                Text("Images")
            } footer: {
                Text("Allowing images from other hosts lets pages pull images hosted on a CDN or a different domain. With duplicate skipping on, an image whose content matches one already saved in the session is not stored again. Skip image hosts is a comma separated list matched against the image's host name, and images from those hosts are ignored. Allowed image hosts, when set, takes images only from the listed hosts and their subdomains, and an empty field allows every host; a host on the skip list is still skipped. The format toggles check the downloaded file's actual type, and switched-off formats are skipped. The minimum width and height are checked after each image has been downloaded, once its real pixel dimensions are known, and an image smaller than either is skipped.")
            }

            Section {
                Toggle("Fill age checks", isOn: $settingsStore.settings.fillAgeGate)
                if settingsStore.settings.fillAgeGate {
                    Stepper(value: $settingsStore.settings.ageGateMonth, in: 1...12) {
                        valueRow("Birth month", value: ageGateMonthName)
                    }
                    Stepper(value: $settingsStore.settings.ageGateDay, in: 1...31) {
                        valueRow("Birth day", value: "\(settingsStore.settings.ageGateDay)")
                    }
                    Stepper(value: $settingsStore.settings.ageGateYear, in: 1900...2015) {
                        valueRow("Birth year", value: "\(settingsStore.settings.ageGateYear)")
                    }
                }
            } header: {
                Text("Age restrictions")
            } footer: {
                Text("When a page asks for a date of birth to enter, the crawler fills in this date, sends the form once and then reads the page behind it. Sites that check age with a script pop-up or a sign-in can still block a crawl.")
            }

            Section {
                Toggle("Respect robots.txt", isOn: $settingsStore.settings.respectRobotsTxt)
                Stepper(value: $settingsStore.settings.hostDelayMilliseconds, in: 0...5000, step: 100) {
                    valueRow("Delay per host", value: settingsStore.settings.hostDelayMilliseconds == 0 ? "Off" : "\(settingsStore.settings.hostDelayMilliseconds) ms")
                }
                Toggle("Open start page first", isOn: $settingsStore.settings.openStartPageFirst)
            } header: {
                Text("Politeness")
            } footer: {
                Text("Before the first request to a website its robots.txt is read, and pages and images it disallows are skipped. The delay waits this long between two requests to the same host. With Open start page first on, the first start address opens in a browser inside the app before each crawl so the site can set its cookies; tap Done there and the crawl uses them.")
            }

            Section {
                NavigationLink {
                    PresetsView()
                } label: {
                    Label("Presets", systemImage: "bookmark")
                }
            } footer: {
                Text("Save named copies of your crawl settings and reuse them when starting a crawl.")
            }

            Section {
                NavigationLink {
                    BlockedHostsView()
                } label: {
                    Label("Blocked hosts", systemImage: "shield")
                }
            } footer: {
                Text("Hosts in the Skip image hosts setting. Future crawls ignore images from them.")
            }

            Section {
                NavigationLink {
                    BackupView()
                } label: {
                    Label("Backup", systemImage: "externaldrive")
                }
            } footer: {
                Text("Back up every session into one archive, or restore a backup archive as new sessions.")
            }

            Section {
                NavigationLink {
                    AutoTagRulesView()
                } label: {
                    Label("Tag rules", systemImage: "wand.and.stars")
                }
            } footer: {
                Text("Rules that tag images automatically when they match a host, format or width, on new crawls and on a session's images.")
            }

            Section {
                NavigationLink {
                    StorageBreakdownView()
                } label: {
                    Label("Storage", systemImage: "internaldrive")
                }
            } footer: {
                Text("Shows how much space your sessions use, with each session's images and recently deleted items.")
            }

            Section {
                NavigationLink {
                    AllBrokenLinksView()
                } label: {
                    Label("Check all image links", systemImage: "link")
                }
            } footer: {
                Text("Asks the network whether the image links of every session still respond and lists the ones that fail, grouped by session.")
            }

            Section {
                NavigationLink {
                    UntaggedImagesView()
                } label: {
                    Label("Untagged images", systemImage: "tag")
                }
            } footer: {
                Text("Lists the images with no tags across every session, grouped by session, so they can be reviewed and given tags.")
            }

            Section {
                Picker("Keep deleted images", selection: $retentionStore.days) {
                    ForEach(RecentlyDeletedRetentionStore.optionDays, id: \.self) { days in
                        Text(RecentlyDeletedRetentionStore.label(for: days)).tag(days)
                    }
                }
            } header: {
                Text("Recently deleted")
            } footer: {
                Text("Recently deleted images are kept for this long. Once that time has passed they are removed for good the next time the app opens. Never keeps them until you clear them yourself.")
            }

            Section {
                Toggle("Notify when finished", isOn: $notificationStore.notifyOnFinish)
            } header: {
                Text("Notifications")
            } footer: {
                Text("Posts a notification naming the session and how many images it saved when a crawl finishes while the app is in the background. No notification is posted while the app is open. The first time you turn it on, iOS asks for notification permission.")
            }

            Section("Request") {
                TextField("User-Agent", text: $settingsStore.settings.userAgent)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section {
                Button("Reset to defaults", role: .destructive) {
                    settingsStore.resetToDefaults()
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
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
        let index = settingsStore.settings.ageGateMonth - 1
        return names.indices.contains(index) ? names[index] : "\(settingsStore.settings.ageGateMonth)"
    }
}
