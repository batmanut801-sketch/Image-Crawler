//
//  TagEntrySheet.swift
//  Image Crawler
//
//  The prompt used wherever labels are entered. Above the field it shows the
//  tags already used anywhere in the app as one-tap suggestions, filtered by
//  what is being typed, without changing what saving does.
//

import SwiftUI

@MainActor
final class KnownTagsStore: ObservableObject {
    static let shared = KnownTagsStore()

    @Published private(set) var tags: [String] = []
    private var loaded = false
    private var isLoading = false

    private init() {}

    /// Reads the tags of every session the first time a prompt needs them.
    func loadIfNeeded() async {
        guard !loaded, !isLoading else { return }
        isLoading = true
        let found = await KnownTagsStore.readAllTags()
        tags = found
        loaded = true
        isLoading = false
        AppLog.log("Loaded \(found.count) known tags for suggestions")
    }

    /// Adds labels that were just saved so they are suggested straight away.
    func remember(_ labels: [String]) {
        guard !labels.isEmpty else { return }
        var merged = Set(tags)
        var changed = false
        for label in labels {
            let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !normalized.isEmpty, merged.insert(normalized).inserted else { continue }
            changed = true
        }
        if changed {
            tags = merged.sorted()
        }
    }

    private nonisolated static func readAllTags() async -> [String] {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: SessionStore.rootDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var unique = Set<String>()
        for entry in entries {
            let databaseURL = entry.appendingPathComponent(SessionStore.databaseFileName)
            guard fileManager.fileExists(atPath: databaseURL.path),
                  let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            unique.formUnion(await database.allTags())
            await database.close()
        }
        return unique.sorted()
    }
}

enum TagSuggestion {
    /// Puts a suggested tag in place of the part of the text being typed,
    /// keeping the labels already there and skipping duplicates.
    static func adding(_ tag: String, to text: String) -> String {
        var labels = text.components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let loweredTag = tag.lowercased()
        if let last = labels.last, loweredTag.hasPrefix(last.lowercased()) {
            // The label at the end was being typed: the suggestion completes it.
            labels.removeLast()
        }
        if !labels.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
            labels.append(tag)
        }
        return labels.joined(separator: ", ")
    }

    /// The known tags that match what is being typed, leaving out the labels
    /// already entered.
    static func suggestions(from allTags: [String], for text: String) -> [String] {
        let parts = text.components(separatedBy: ",")
        var completed = Set<String>()
        for part in parts.dropLast() {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !trimmed.isEmpty {
                completed.insert(trimmed)
            }
        }
        let partial = (parts.last ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let candidates = allTags.filter { tag in
            let lowered = tag.lowercased()
            guard !completed.contains(lowered) else { return false }
            if partial.isEmpty { return true }
            return lowered.contains(partial)
        }
        guard !partial.isEmpty else { return candidates }
        let prefix = candidates.filter { $0.lowercased().hasPrefix(partial) }
        let partialMatches = candidates.filter { !$0.lowercased().hasPrefix(partial) }
        return prefix + partialMatches
    }
}

/// The one-tap tag suggestions used wherever labels are typed.
struct TagSuggestionChips: View {
    @Binding var text: String

    @ObservedObject private var knownTags = KnownTagsStore.shared
    @ObservedObject private var tagColors = TagColorStore.shared
    @ObservedObject private var starredTags = StarredTagStore.shared
    @Environment(\.appAccentColor) private var accent

    var body: some View {
        Group {
            let suggestions = starredTags.starredFirst(TagSuggestion.suggestions(from: knownTags.tags, for: text))
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { tag in
                            Button {
                                AppLog.log("Selected tag suggestion “\(tag)”")
                                text = TagSuggestion.adding(tag, to: text)
                            } label: {
                                suggestionLabel(tag)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add tag \(tag)")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .task {
            await knownTags.loadIfNeeded()
            await tagColors.loadIfNeeded()
        }
    }

    private func suggestionLabel(_ tag: String) -> some View {
        let color = tagColors.color(for: tag)?.color ?? accent
        return Text(tag)
            .font(.footnote.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(color.opacity(0.14), in: Capsule())
    }
}

struct TagEntrySheet: View {
    let title: String
    let message: String
    @Binding var text: String
    let onSave: () -> Void

    @ObservedObject private var knownTags = KnownTagsStore.shared
    @ObservedObject private var tagColors = TagColorStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccentColor) private var accent
    @FocusState private var isEditing: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Comma separated labels", text: $text)
                        .focused($isEditing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                } footer: {
                    Text(message)
                }

                Section {
                    if TagSuggestion.suggestions(from: knownTags.tags, for: text).isEmpty {
                        Text(knownTags.tags.isEmpty
                             ? "Tags you add show up here for next time."
                             : "No other tags match what you are typing.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        TagSuggestionChips(text: $text)
                    }
                } header: {
                    Text("Existing tags")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        save()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .task {
            AppLog.log("Opened tag prompt: \(title)")
            await knownTags.loadIfNeeded()
            await tagColors.loadIfNeeded()
            try? await Task.sleep(nanoseconds: 350_000_000)
            isEditing = true
        }
    }

    private func save() {
        let labels = CrawlSettings.terms(from: text)
        AppLog.log("Saving tags: \(labels.joined(separator: ", "))")
        onSave()
        knownTags.remember(labels)
        dismiss()
    }
}
