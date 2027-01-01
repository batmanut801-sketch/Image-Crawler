//
//  AutoTagRulesView.swift
//  Image Crawler
//
//  Lists the rules that tag images automatically, lets new ones be added and
//  says how many images the switched-on rules would tag.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct AutoTagRulesView: View {
    private enum RuleStateFilter: String, CaseIterable, Identifiable {
        case all = "All rules"
        case on = "Switched on"
        case off = "Switched off"

        var id: String { rawValue }
    }

    private enum RuleSort: String, CaseIterable, Identifiable {
        case customOrder = "Custom order"
        case enabledFirst = "Switched on first"
        case condition = "Condition A–Z"

        var id: String { rawValue }
    }

    @Environment(\.appAccentColor) private var accent
    @ObservedObject private var store = AutoTagRuleStore.shared
    @ObservedObject private var tagColors = TagColorStore.shared

    @State private var showingEditor = false
    @State private var ruleToEdit: AutoTagRule?
    @State private var ruleToDelete: AutoTagRule?
    @State private var toast: String?
    @State private var previewCount: Int?
    @State private var ruleCounts: [UUID: Int] = [:]
    @State private var isChecking = false
    @State private var sharePayload: SharePayload?
    @State private var stateFilter: RuleStateFilter = .all
    @State private var sort: RuleSort = .customOrder
    @State private var searchText = ""
    @State private var confirmingRemoveOff = false
    @State private var showingImporter = false
    @State private var importMessage: String?
    @State private var previewRule: AutoTagRule?

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredRules: [AutoTagRule] {
        let base: [AutoTagRule]
        switch stateFilter {
        case .all: base = store.rules
        case .on: base = store.rules.filter { $0.isEnabled }
        case .off: base = store.rules.filter { !$0.isEnabled }
        }
        let matched: [AutoTagRule]
        if query.isEmpty {
            matched = base
        } else {
            matched = base.filter { rule in
                if AutoTagMatcher.summary(for: rule).lowercased().contains(query) { return true }
                if rule.value.lowercased().contains(query) { return true }
                return rule.tags.contains { $0.lowercased().contains(query) }
            }
        }
        switch sort {
        case .customOrder:
            return matched
        case .enabledFirst:
            return matched.filter { $0.isEnabled } + matched.filter { !$0.isEnabled }
        case .condition:
            return matched.sorted { lhs, rhs in
                AutoTagMatcher.summary(for: lhs).localizedCaseInsensitiveCompare(AutoTagMatcher.summary(for: rhs)) == .orderedAscending
            }
        }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 0) {
                if !store.rules.isEmpty {
                    searchField
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                List {
                if !store.rules.isEmpty && stateFilter != .all {
                    Section {
                        stateFilterChip
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                Section {
                    if store.rules.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "wand.and.stars")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("No rules yet")
                                .font(.headline)
                            Text("Add a rule and matching images get its labels automatically, on new crawls and on a session's images.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } else if filteredRules.isEmpty {
                        VStack(spacing: 10) {
                            Text(emptyResultText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            if !query.isEmpty {
                                if stateFilter == .all {
                                    Button("Clear search") {
                                        searchText = ""
                                    }
                                    .buttonStyle(.borderedProminent)
                                } else {
                                    Button("Clear search") {
                                        searchText = ""
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            if stateFilter != .all {
                                Button("Show all rules") {
                                    stateFilter = .all
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(filteredRules) { rule in
                            ruleCard(rule)
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        ruleToDelete = rule
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                                .contextMenu {
                                    Button {
                                        ruleToEdit = rule
                                    } label: {
                                        Label("Edit", systemImage: "pencil")
                                    }
                                    Button {
                                        previewRule = rule
                                    } label: {
                                        Label("Preview", systemImage: "magnifyingglass")
                                    }
                                    Button {
                                        copyLabels(of: rule)
                                    } label: {
                                        Label("Copy labels", systemImage: "doc.on.doc")
                                    }
                                    Button {
                                        store.setEnabled(!rule.isEnabled, for: rule)
                                    } label: {
                                        Label(rule.isEnabled ? "Turn off" : "Turn on", systemImage: rule.isEnabled ? "pause.circle" : "play.circle")
                                    }
                                    Button {
                                        duplicateRule(rule)
                                    } label: {
                                        Label("Duplicate", systemImage: "plus.square.on.square")
                                    }
                                    Button(role: .destructive) {
                                        ruleToDelete = rule
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                    }
                } header: {
                    Text("Rules")
                } footer: {
                    Text(footerText)
                }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .navigationTitle("Tag rules")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.rules.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Filter", selection: $stateFilter) {
                            ForEach(RuleStateFilter.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filter rules")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(RuleSort.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort rules")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copySummary()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy summary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportCSV()
                    } label: {
                        Image(systemName: "tablecells")
                    }
                    .accessibilityLabel("Export CSV")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        shareRules()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share rules")
                }
                if switchedOffRules.count > 0 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            confirmingRemoveOff = true
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("Remove switched-off rules")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            switchAllRules(on: true)
                        } label: {
                            Label("Switch all on", systemImage: "checkmark.circle")
                        }
                        .disabled(!store.rules.contains { !$0.isEnabled })
                        Button {
                            switchAllRules(on: false)
                        } label: {
                            Label("Switch all off", systemImage: "pause.circle")
                        }
                        .disabled(!store.rules.contains { $0.isEnabled })
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Rule actions")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingImporter = true
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .accessibilityLabel("Import rules")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add rule") {
                    showingEditor = true
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.plainText],
            allowsMultipleSelection: false
        ) { outcome in
            switch outcome {
            case .success(let urls):
                if let url = urls.first {
                    importRules(from: url)
                }
            case .failure:
                importMessage = "The file could not be opened from Files."
            }
        }
        .alert("Import rules", isPresented: Binding(
            get: { importMessage != nil },
            set: { isOn in
                if !isOn { importMessage = nil }
            }
        )) {
            Button("OK", role: .cancel) {
                importMessage = nil
            }
        } message: {
            Text(importMessage ?? "")
        }
        .sheet(item: $sharePayload) { payload in
            ActivityView(items: payload.urls)
        }
        .navigationDestination(item: $previewRule) { rule in
            AutoTagRulePreviewView(rule: rule)
        }
        .sheet(isPresented: $showingEditor) {
            AutoTagRuleEditorSheet { rule in
                store.add(rule)
                showToast("Rule added")
            }
        }
        .sheet(item: $ruleToEdit) { rule in
            AutoTagRuleEditorSheet(existing: rule) { updated in
                store.update(updated)
                showToast("Rule updated")
            }
        }
        .confirmationDialog(
            "Delete rule?",
            isPresented: deleteBinding,
            titleVisibility: .visible,
            presenting: ruleToDelete
        ) { rule in
            Button("Delete", role: .destructive) {
                deleteRule(rule)
            }
            Button("Cancel", role: .cancel) {
                ruleToDelete = nil
            }
        } message: { rule in
            Text("“\(AutoTagMatcher.summary(for: rule))” is removed. Labels it already added stay on images.")
        }
        .confirmationDialog(
            "Remove switched-off rules?",
            isPresented: $confirmingRemoveOff,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                removeSwitchedOffRules()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let count = switchedOffRules.count
            Text(count == 1
                 ? "This removes 1 switched-off rule. Labels it already added stay on images."
                 : "This removes \(count) switched-off rules. Labels they already added stay on images.")
        }
        .task {
            await tagColors.loadIfNeeded()
        }
        .task(id: store.rules) {
            await computePreview()
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Search rules", text: $searchText)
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

    private var emptyResultText: String {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch stateFilter {
        case .on:
            return trimmed.isEmpty
                ? "No rules are switched on."
                : "No switched-on rule matches “\(trimmed)”."
        case .off:
            return trimmed.isEmpty
                ? "No rules are switched off."
                : "No switched-off rule matches “\(trimmed)”."
        case .all:
            return "No rule matches “\(trimmed)”."
        }
    }

    private var stateFilterChip: some View {
        HStack {
            Button {
                stateFilter = .all
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .font(.caption2)
                    Text(stateFilter == .on ? "Switched on" : "Switched off")
                        .font(.footnote.weight(.medium))
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(accent.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(stateFilter == .on ? "Switched on" : "Switched off") filter")
            Spacer(minLength: 0)
        }
    }

    private func ruleCard(_ rule: AutoTagRule) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(AutoTagMatcher.summary(for: rule))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(rule.tags, id: \.self) { tag in
                            let color = tagColors.color(for: tag)?.color ?? accent
                            Text(tag)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(color)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(color.opacity(0.14), in: Capsule())
                        }
                    }
                }
                Text(ruleCountText(for: rule))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { store.setEnabled($0, for: rule) }
            ))
            .labelsHidden()
            .accessibilityLabel(rule.isEnabled ? "Turn off rule" : "Turn on rule")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .opacity(rule.isEnabled ? 1 : 0.65)
    }

    private func ruleCountText(for rule: AutoTagRule) -> String {
        if isChecking {
            return "Checking matched images…"
        }
        let count = ruleCounts[rule.id] ?? 0
        let label = count == 1 ? "1 image" : "\(count) images"
        if count == 0 {
            return "No images to label"
        }
        if rule.isEnabled {
            return "Would label \(label)"
        }
        return "Would label \(label) when switched on"
    }

    private var footerText: String {
        if store.rules.isEmpty {
            return "Rules tag matching images as they are crawled, and can be applied to a session from its more menu."
        }
        if store.enabledRules.isEmpty {
            return "Every rule is switched off, so nothing will be tagged."
        }
        if isChecking || previewCount == nil {
            return "Checking which images the rules would tag…"
        }
        let count = previewCount ?? 0
        if count == 0 {
            return "Every image matching the enabled rules already carries their labels."
        }
        return "The enabled rules would tag \(count) \(count == 1 ? "image" : "images") that \(count == 1 ? "doesn't" : "don't") carry the labels yet."
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { ruleToDelete != nil }, set: { if !$0 { ruleToDelete = nil } })
    }

    private func exportCSV() {
        let listed = store.rules
        guard !listed.isEmpty else { return }
        var rows: [[String]] = [["Condition", "Value", "Labels", "Enabled"]]
        for rule in listed {
            rows.append([
                rule.condition.title,
                rule.value,
                rule.tags.joined(separator: ";"),
                rule.isEnabled ? "Yes" : "No"
            ])
        }
        let csv = rows.map { row in row.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("tag-rules.csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            showToast("Could not write the file.")
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func shareRules() {
        let listed = store.rules
        guard !listed.isEmpty else { return }
        let blocks = listed.map { rule -> String in
            var lines: [String] = [AutoTagMatcher.summary(for: rule)]
            lines.append(rule.isEnabled ? "On" : "Off")
            lines.append("Labels: " + rule.tags.joined(separator: ", "))
            return lines.joined(separator: "\n")
        }
        let text = blocks.joined(separator: "\n\n") + "\n"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("tag-rules.txt")
        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            sharePayload = SharePayload(urls: [fileURL])
        } catch {
            showToast("Could not write the file.")
        }
    }

    private func copySummary() {
        let listed = store.rules
        guard !listed.isEmpty else { return }
        let blocks = listed.map { rule -> String in
            var lines: [String] = [AutoTagMatcher.summary(for: rule)]
            lines.append(rule.isEnabled ? "On" : "Off")
            lines.append("Labels: " + rule.tags.joined(separator: ", "))
            return lines.joined(separator: "\n")
        }
        UIPasteboard.general.string = blocks.joined(separator: "\n\n")
        showToast(listed.count == 1 ? "Copied 1 rule" : "Copied \(listed.count) rules")
    }

    private func copyLabels(of rule: AutoTagRule) {
        guard !rule.tags.isEmpty else {
            showToast("This rule carries no labels")
            return
        }
        UIPasteboard.general.string = rule.tags.joined(separator: "\n")
        showToast(rule.tags.count == 1 ? "Copied 1 label" : "Copied \(rule.tags.count) labels")
    }

    private func duplicateRule(_ rule: AutoTagRule) {
        let copy = AutoTagRule(
            isEnabled: rule.isEnabled,
            condition: rule.condition,
            value: rule.value,
            tags: rule.tags
        )
        store.add(copy)
        showToast("Duplicated “\(AutoTagMatcher.summary(for: copy))”")
    }

    private func deleteRule(_ rule: AutoTagRule) {
        ruleToDelete = nil
        store.delete(rule)
        showToast("Rule deleted")
    }

    private var switchedOffRules: [AutoTagRule] {
        store.rules.filter { !$0.isEnabled }
    }

    private func switchAllRules(on enabled: Bool) {
        let changed = store.setAllEnabled(enabled)
        guard changed > 0 else { return }
        if enabled {
            showToast(changed == 1 ? "Switched on 1 rule" : "Switched on \(changed) rules")
        } else {
            showToast(changed == 1 ? "Switched off 1 rule" : "Switched off \(changed) rules")
        }
    }

    private func removeSwitchedOffRules() {
        let off = switchedOffRules
        guard !off.isEmpty else { return }
        store.delete(off)
        showToast(off.count == 1 ? "Removed 1 rule" : "Removed \(off.count) rules")
    }

    private func importRules(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url) else {
            importMessage = "The file could not be read."
            return
        }
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        var blocks: [[String]] = []
        var current: [String] = []
        func flushCurrent() {
            if !current.isEmpty {
                blocks.append(current)
                current = []
            }
        }
        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                flushCurrent()
            } else {
                current.append(trimmed)
            }
        }
        flushCurrent()
        var added = 0
        for block in blocks {
            guard let first = block.first,
                  let match = AutoTagMatcher.condition(fromSummary: first) else { continue }
            var isEnabled = true
            var labels: [String] = []
            for line in block.dropFirst() {
                if line.caseInsensitiveCompare("Off") == .orderedSame {
                    isEnabled = false
                } else if line.caseInsensitiveCompare("On") == .orderedSame {
                    isEnabled = true
                } else if line.lowercased().hasPrefix("labels:") {
                    let raw = String(line.dropFirst("labels:".count))
                    labels = raw.split(separator: ",").map {
                        $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    }.filter { !$0.isEmpty }
                }
            }
            guard !labels.isEmpty else { continue }
            store.add(AutoTagRule(isEnabled: isEnabled, condition: match.condition, value: match.value, tags: labels))
            added += 1
        }
        guard added > 0 else {
            importMessage = "No usable rules were found in “\(url.lastPathComponent)”."
            return
        }
        importMessage = added == 1 ? "Added 1 rule from the file." : "Added \(added) rules from the file."
    }

    private func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if toast == message {
                toast = nil
            }
        }
    }

    @MainActor
    private func computePreview() async {
        let allRules = store.rules
        guard !allRules.isEmpty else {
            previewCount = 0
            ruleCounts = [:]
            isChecking = false
            return
        }
        let enabled = store.enabledRules
        isChecking = true
        let fileManager = FileManager.default
        let entries = (try? fileManager.contentsOfDirectory(
            at: SessionStore.rootDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        var count = 0
        var counts: [UUID: Int] = [:]
        for entry in entries {
            let databaseURL = entry.appendingPathComponent(SessionStore.databaseFileName)
            guard fileManager.fileExists(atPath: databaseURL.path),
                  let database = try? SessionDatabase(fileURL: databaseURL) else { continue }
            let records = await database.records()
            let formats = await database.imageFormats()
            let tags = await database.allImageTags()
            await database.close()
            for record in records {
                let existing = tags[record.id] ?? []
                let formatLabel = formats[record.id]
                let ruleTags = AutoTagMatcher.tags(for: record, formatLabel: formatLabel, rules: enabled)
                if !ruleTags.isEmpty, ruleTags.contains(where: { !existing.contains($0) }) {
                    count += 1
                }
                for rule in allRules {
                    guard AutoTagMatcher.matches(rule, url: record.url, width: record.width, formatLabel: formatLabel) else { continue }
                    if rule.tags.contains(where: { !existing.contains($0) }) {
                        counts[rule.id, default: 0] += 1
                    }
                }
            }
        }
        guard !Task.isCancelled else { return }
        previewCount = count
        ruleCounts = counts
        isChecking = false
    }
}

struct AutoTagRuleEditorSheet: View {
    let existing: AutoTagRule?
    let onSave: (AutoTagRule) -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var knownTags = KnownTagsStore.shared

    @State private var condition: AutoTagConditionType
    @State private var hostText: String
    @State private var format: GalleryImageFormat
    @State private var minWidth: Int
    @State private var tagsText: String
    @FocusState private var hostFocused: Bool

    init(existing: AutoTagRule? = nil, onSave: @escaping (AutoTagRule) -> Void) {
        self.existing = existing
        self.onSave = onSave
        _condition = State(initialValue: existing?.condition ?? .host)
        _hostText = State(initialValue: existing?.condition == .host ? existing?.value ?? "" : "")
        let storedFormat = existing?.condition == .format ? existing?.value ?? "" : ""
        _format = State(initialValue: GalleryImageFormat(rawValue: storedFormat) ?? .jpeg)
        let storedWidth = Int(existing?.condition == .minWidth ? existing?.value ?? "" : "") ?? 1000
        _minWidth = State(initialValue: min(8000, max(100, storedWidth)))
        _tagsText = State(initialValue: existing?.tags.joined(separator: ", ") ?? "")
    }

    private var value: String {
        switch condition {
        case .host: return hostText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        case .format: return format.rawValue
        case .minWidth: return "\(minWidth)"
        }
    }

    private var labels: [String] {
        CrawlSettings.terms(from: tagsText)
    }

    private var canSave: Bool {
        !labels.isEmpty && AutoTagMatcher.validValue(for: condition, value: value)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Condition", selection: $condition) {
                        ForEach(AutoTagConditionType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch condition {
                    case .host:
                        TextField("Image host, e.g. example.com", text: $hostText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($hostFocused)
                    case .format:
                        Picker("Format", selection: $format) {
                            ForEach(GalleryImageFormat.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                    case .minWidth:
                        Stepper(value: $minWidth, in: 100...8000, step: 100) {
                            HStack {
                                Text("Min width")
                                Spacer(minLength: 8)
                                Text("\(minWidth) px")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                } header: {
                    Text("Condition")
                } footer: {
                    Text(conditionFooter)
                }

                Section {
                    TextField("Comma separated labels", text: $tagsText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if TagSuggestion.suggestions(from: knownTags.tags, for: tagsText).isEmpty {
                        Text(knownTags.tags.isEmpty
                             ? "Tags you add show up here for next time."
                             : "No other tags match what you are typing.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        TagSuggestionChips(text: $tagsText)
                    }
                } header: {
                    Text("Labels")
                } footer: {
                    Text("Every image matching the condition gets these labels. A rule needs at least one label.")
                }
            }
            .navigationTitle(existing == nil ? "Add tag rule" : "Edit tag rule")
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
                    .disabled(!canSave)
                }
            }
        }
        .task {
            await knownTags.loadIfNeeded()
            guard existing == nil else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            if condition == .host {
                hostFocused = true
            }
        }
    }

    private var conditionFooter: String {
        switch condition {
        case .host:
            return "Tags every image that comes from this host or its subdomains."
        case .format:
            return "Tags every image of this format."
        case .minWidth:
            return "Tags every image at least this many pixels wide."
        }
    }

    private func save() {
        let rule = AutoTagRule(
            id: existing?.id ?? UUID(),
            isEnabled: existing?.isEnabled ?? true,
            condition: condition,
            value: value,
            tags: labels
        )
        onSave(rule)
        dismiss()
    }
}
