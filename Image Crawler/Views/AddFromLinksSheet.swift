//
//  AddFromLinksSheet.swift
//  Image Crawler
//
//  Pastes several image addresses at once and downloads them straight into a
//  session as if they had been crawled: duplicates by hash are skipped and
//  carried-over tags and auto-tag rules are applied.
//

import SwiftUI

struct AddFromLinksSheet: View {
    let database: SessionDatabase
    let userAgent: String
    let onFinished: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var isWorking = false
    @State private var processed = 0
    @State private var total = 0
    @State private var result: AddLinksResult?

    private struct AddLinksResult {
        let added: Int
        let skipped: Int
        let failed: Int
    }

    private enum LinkOutcome {
        case added
        case skipped
        case failed
    }

    private var addresses: [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let result {
                    completionSection(result)
                } else {
                    inputSection
                    if isWorking {
                        progressSection
                    } else {
                        addButtonSection
                    }
                }
            }
            .navigationTitle("Add from links")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isWorking)
            .toolbar {
                if result == nil && !isWorking {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") {
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private var inputSection: some View {
        Section {
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("https://example.com/photo1.jpg\nhttps://example.com/photo2.png")
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .frame(minHeight: 170)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .disabled(isWorking)
            }
        } header: {
            Text("Image addresses")
        } footer: {
            Text("Paste one image address per line. Addresses already in this session are skipped.")
        }
    }

    private var progressSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: Double(processed), total: Double(max(total, 1)))
                Text("Downloading \(min(processed + 1, total)) of \(total)…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.vertical, 4)
        }
    }

    private var addButtonSection: some View {
        Section {
            Button {
                start()
            } label: {
                Text("Add")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(addresses.isEmpty)
        }
    }

    private func completionSection(_ result: AddLinksResult) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Finished", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                resultRow("Added", count: result.added, color: .primary)
                resultRow("Skipped", count: result.skipped, color: .secondary)
                resultRow("Failed", count: result.failed, color: result.failed > 0 ? .orange : .secondary)
            }
            .padding(.vertical, 4)
            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        } header: {
            Text("Result")
        }
    }

    private func resultRow(_ title: String, count: Int, color: Color) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text("\(count)")
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    private func start() {
        let list = addresses
        guard !list.isEmpty, !isWorking else { return }
        isWorking = true
        processed = 0
        total = list.count
        Task { @MainActor in
            let rules = AutoTagRuleStore.enabledRulesSnapshot()
            let carryOver = await TagCarryOver.load()
            var added = 0
            var skipped = 0
            var failed = 0
            for line in list {
                guard let url = URL(string: line) else {
                    failed += 1
                    processed += 1
                    continue
                }
                let scheme = url.scheme?.lowercased()
                guard scheme == "http" || scheme == "https" else {
                    failed += 1
                    processed += 1
                    continue
                }
                switch await download(url: url, rules: rules, carryOver: carryOver) {
                case .added:
                    added += 1
                case .skipped:
                    skipped += 1
                case .failed:
                    failed += 1
                }
                processed += 1
            }
            isWorking = false
            result = AddLinksResult(added: added, skipped: skipped, failed: failed)
            onFinished()
        }
    }

    private func download(url: URL, rules: [AutoTagRule], carryOver: TagCarryOver) async -> LinkOutcome {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.6", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return .failed
            }
            guard !data.isEmpty, data.count <= 30_000_000 else {
                return .failed
            }
            guard let info = ImageDecoding.inspect(data: data) else {
                return .failed
            }
            let thumb = ImageDecoding.thumbnailData(from: data, maxPixel: 360) ?? (data.count < 300_000 ? data : Data())
            let headerMime = (http.mimeType ?? "").lowercased()
            let mime = headerMime.isEmpty ? (info.typeIdentifier ?? "image") : headerMime
            let hash = ImageDecoding.contentHash(of: data)
            let outcome = await database.insertImage(
                url: url.absoluteString,
                sourcePage: "Added from links",
                mime: mime,
                byteSize: data.count,
                width: info.width,
                height: info.height,
                hash: hash,
                skipDuplicates: true,
                data: data,
                thumb: thumb
            )
            switch outcome {
            case .inserted(let imageID):
                var tags = Set<String>()
                if !carryOver.isEmpty {
                    tags.formUnion(carryOver.tags(url: url.absoluteString, hash: hash))
                }
                if !rules.isEmpty {
                    tags.formUnion(AutoTagMatcher.tags(
                        for: url.absoluteString,
                        width: info.width,
                        formatLabel: formatLabel(for: data),
                        rules: rules
                    ))
                }
                if !tags.isEmpty {
                    await database.setTags(ids: [imageID], tags: Array(tags))
                }
                return .added
            case .duplicateHash, .duplicateURL:
                return .skipped
            case .failed:
                return .failed
            }
        } catch {
            return .failed
        }
    }

    private func formatLabel(for data: Data) -> String {
        switch ImageDecoding.format(of: data) {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .gif: return "GIF"
        case .webp: return "WebP"
        case .other: return "Other"
        }
    }
}
