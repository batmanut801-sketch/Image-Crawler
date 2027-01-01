//
//  ImportAddressesSheet.swift
//  Image Crawler
//
//  Reads a plain text file of image addresses picked from Files and downloads
//  them straight into a session as if they had been crawled: duplicates by
//  hash are skipped and carried-over tags and auto-tag rules are applied.
//

import SwiftUI
import UniformTypeIdentifiers

struct ImportAddressesSheet: View {
    let database: SessionDatabase
    let userAgent: String
    let onFinished: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var showingPicker = false
    @State private var fileName: String?
    @State private var addresses: [String] = []
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var processed = 0
    @State private var total = 0
    @State private var result: ImportAddressesResult?

    private struct ImportAddressesResult {
        let added: Int
        let skipped: Int
        let failed: Int
    }

    private enum LinkOutcome {
        case added
        case skipped
        case failed
    }

    var body: some View {
        NavigationStack {
            Form {
                if let result {
                    completionSection(result)
                } else {
                    pickerSection
                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                    }
                    if isWorking {
                        progressSection
                    } else {
                        importButtonSection
                    }
                }
            }
            .navigationTitle("Import addresses")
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
            .fileImporter(
                isPresented: $showingPicker,
                allowedContentTypes: [.plainText],
                allowsMultipleSelection: false
            ) { outcome in
                switch outcome {
                case .success(let urls):
                    if let url = urls.first {
                        read(url)
                    }
                case .failure:
                    errorMessage = "The file could not be opened from Files."
                }
            }
        }
    }

    private var pickerSection: some View {
        Section {
            Button {
                showingPicker = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "doc.text")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fileName ?? "Choose a text file")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(fileName == nil ? .secondary : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if fileName != nil {
                            Text("\(addresses.count) \(addresses.count == 1 ? "address" : "addresses")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
        } header: {
            Text("File")
        } footer: {
            Text("One address per line is read from the chosen file. Addresses already in this session are skipped.")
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

    private var importButtonSection: some View {
        Section {
            Button {
                start()
            } label: {
                Text("Import")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(addresses.isEmpty)
        }
    }

    private func completionSection(_ result: ImportAddressesResult) -> some View {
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

    private func read(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url) else {
            fileName = nil
            addresses = []
            errorMessage = "The file could not be read."
            return
        }
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        let parsed = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        fileName = url.lastPathComponent
        addresses = parsed
        if parsed.isEmpty {
            errorMessage = "No image addresses were found in “\(url.lastPathComponent)”."
        } else {
            errorMessage = nil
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
            result = ImportAddressesResult(added: added, skipped: skipped, failed: failed)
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
                sourcePage: "Imported addresses",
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
