//
//  HTMLConverterModalView.swift
//  Textra
//
//  Cross-platform modal sheet for bidirectional HTML ↔ Markdown conversion
//  across Selection, Current Note, Folder, or Entire Vault with File Recovery backup.
//

import SwiftUI

private enum HTMLConverterScope: String, CaseIterable, Identifiable {
    case selection
    case currentNote
    case folder
    case entireVault

    var id: String { rawValue }
}

private struct BatchPreviewItem: Identifiable {
    let relativePath: String
    let replacements: Int
    let skippedAttrs: Int
    var id: String { relativePath }
}

/// Interactive bidirectional HTML ↔ Markdown converter sheet (macOS + iOS).
struct HTMLConverterModalView: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var workspace: WorkspaceState
    let palette: TextraThemePalette

    @State private var direction: HTMLConversionDirection
    @State private var scope: HTMLConverterScope
    @State private var selectedFolder: String
    @State private var converterSettings: HTMLConverterSettings
    @State private var isRulesExpanded: Bool = false
    @State private var batchPreviewItems: [BatchPreviewItem] = []

    init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
        _direction = State(initialValue: workspace.htmlConverterInitialDirection)
        _scope = State(initialValue: workspace.htmlConverterSelectionText != nil ? .selection : .currentNote)
        let currentRelFolder: String = {
            guard let path = workspace.activeDocument?.relativePath else { return "" }
            let dir = (path as NSString).deletingLastPathComponent
            return dir == "." ? "" : dir
        }()
        _selectedFolder = State(initialValue: currentRelFolder)
        _converterSettings = State(initialValue: workspace.settings.htmlConverterSettings)
    }

    private var availableFolders: [String] {
        var folders = Set<String>()
        for path in workspace.vaultManager.allRelativeFilePaths() where path.lowercased().hasSuffix(".md") {
            var dir = (path as NSString).deletingLastPathComponent
            while !dir.isEmpty && dir != "." && dir != "/" {
                folders.insert(dir)
                dir = (dir as NSString).deletingLastPathComponent
            }
        }
        return folders.sorted()
    }

    private var availableScopes: [HTMLConverterScope] {
        var list: [HTMLConverterScope] = []
        if workspace.htmlConverterSelectionText != nil {
            list.append(.selection)
        }
        list.append(contentsOf: [.currentNote, .folder, .entireVault])
        return list
    }

    private var activeSourceText: String {
        switch scope {
        case .selection:
            return workspace.htmlConverterSelectionText ?? ""
        case .currentNote:
            return workspace.activeDocument?.rawText ?? ""
        case .folder, .entireVault:
            return ""
        }
    }

    private var singleConversionPreview: HTMLConversionResult {
        guard scope == .selection || scope == .currentNote else {
            return HTMLConversionResult(convertedText: "", didChange: false, replacementCount: 0, categoryCounts: [:], skippedDueToAttributesCount: 0)
        }
        return HTMLMarkdownConverterEngine.convert(activeSourceText, direction: direction, settings: converterSettings)
    }

    private var canApply: Bool {
        switch scope {
        case .selection, .currentNote:
            return singleConversionPreview.didChange
        case .folder, .entireVault:
            return !batchPreviewItems.isEmpty
        }
    }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            controlsSection
            statsBar
            previewBody
            footerBar
        }
        .padding(18)
        .frame(width: 780, height: 640)
        .background(palette.windowBackground)
        .onAppear { recomputeBatchPreviewIfNeeded() }
        .onChange(of: direction) { _, _ in recomputeBatchPreviewIfNeeded() }
        .onChange(of: scope) { _, _ in recomputeBatchPreviewIfNeeded() }
        .onChange(of: selectedFolder) { _, _ in recomputeBatchPreviewIfNeeded() }
        .onChange(of: converterSettings) { _, newValue in
            workspace.settings.htmlConverterSettings = newValue
            recomputeBatchPreviewIfNeeded()
        }
        #else
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    controlsSection
                    statsBar
                    previewBody
                }
                .padding(16)
            }
            .background(palette.windowBackground.ignoresSafeArea())
            .navigationTitle(L10n.tr("converter.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") {
                        workspace.htmlConverterSelectionText = nil
                        workspace.htmlConverterSelectionRange = nil
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("converter.apply") { applyConversion() }
                        .disabled(!canApply)
                }
            }
        }
        .onAppear { recomputeBatchPreviewIfNeeded() }
        .onChange(of: direction) { _, _ in recomputeBatchPreviewIfNeeded() }
        .onChange(of: scope) { _, _ in recomputeBatchPreviewIfNeeded() }
        .onChange(of: selectedFolder) { _, _ in recomputeBatchPreviewIfNeeded() }
        .onChange(of: converterSettings) { _, newValue in
            workspace.settings.htmlConverterSettings = newValue
            recomputeBatchPreviewIfNeeded()
        }
        #endif
    }

    #if os(macOS)
    private var headerBar: some View {
        HStack(spacing: 10) {
            Label("converter.title", systemImage: "arrow.left.arrow.right.square")
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.primaryText)
            Spacer()
            Button {
                workspace.htmlConverterSelectionText = nil
                workspace.htmlConverterSelectionRange = nil
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(palette.secondaryText)
            }
            .buttonStyle(.plain)
        }
    }

    private var footerBar: some View {
        HStack {
            if scope == .folder || scope == .entireVault {
                Label("converter.recoveryBackupNotice", systemImage: "clock.arrow.circlepath")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
            Spacer()
            Button("common.cancel") {
                workspace.htmlConverterSelectionText = nil
                workspace.htmlConverterSelectionRange = nil
                dismiss()
            }
            Button("converter.apply") {
                applyConversion()
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .disabled(!canApply)
        }
    }
    #endif

    private var controlsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("converter.direction", selection: $direction) {
                ForEach(HTMLConversionDirection.allCases) { dir in
                    Text(verbatim: dir.displayTitle).tag(dir)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                Text("converter.scope")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Picker("converter.scope", selection: $scope) {
                    ForEach(availableScopes) { sc in
                        Text(scopeTitle(sc)).tag(sc)
                    }
                }
                .labelsHidden()
                #if os(macOS)
                .pickerStyle(.segmented)
                #else
                .pickerStyle(.menu)
                #endif

                if scope == .folder {
                    Picker("converter.folder", selection: $selectedFolder) {
                        Text("converter.rootFolder").tag("")
                        ForEach(availableFolders, id: \.self) { folder in
                            Text(verbatim: folder).tag(folder)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
            }

            Toggle("converter.safeMode", isOn: $converterSettings.preserveNonEquivalents)
                .font(.caption)

            DisclosureGroup("converter.rules", isExpanded: $isRulesExpanded) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 6)], alignment: .leading, spacing: 6) {
                    Toggle("converter.rule.headings", isOn: $converterSettings.convertHeadings)
                    Toggle("converter.rule.emphasis", isOn: $converterSettings.convertEmphasis)
                    Toggle("converter.rule.linksImages", isOn: $converterSettings.convertLinksAndImages)
                    Toggle("converter.rule.lists", isOn: $converterSettings.convertLists)
                    Toggle("converter.rule.quotesHR", isOn: $converterSettings.convertBlockquotesAndHR)
                    Toggle("converter.rule.code", isOn: $converterSettings.convertCodeBlocks)
                    Toggle("converter.rule.tables", isOn: $converterSettings.convertTables)
                    Toggle("converter.rule.lineBreaks", isOn: $converterSettings.convertLineBreaks)
                    Toggle("converter.rule.textra", isOn: $converterSettings.convertTextraExtensions)
                }
                .font(.caption)
                .padding(.top, 6)
            }
            .font(.caption.weight(.semibold))
        }
        .padding(12)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
    }

    private var statsBar: some View {
        HStack(spacing: 12) {
            if scope == .selection || scope == .currentNote {
                let res = singleConversionPreview
                Label(L10n.fmt("converter.replacementsCount", res.replacementCount), systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(res.didChange ? palette.accent : palette.secondaryText)
                if res.skippedDueToAttributesCount > 0 {
                    Label(L10n.fmt("converter.skippedAttrsCount", res.skippedDueToAttributesCount), systemImage: "checkmark.shield")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
            } else {
                let totalReplacements = batchPreviewItems.reduce(0) { $0 + $1.replacements }
                let totalSkipped = batchPreviewItems.reduce(0) { $0 + $1.skippedAttrs }
                Label(L10n.fmt("converter.filesAffectedCount", batchPreviewItems.count, totalReplacements), systemImage: "doc.on.doc")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(!batchPreviewItems.isEmpty ? palette.accent : palette.secondaryText)
                if totalSkipped > 0 {
                    Label(L10n.fmt("converter.skippedAttrsCount", totalSkipped), systemImage: "checkmark.shield")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var previewBody: some View {
        if scope == .selection || scope == .currentNote {
            let preview = singleConversionPreview
            if activeSourceText.isEmpty {
                ContentUnavailableView(
                    L10n.tr("converter.noActiveNote"),
                    systemImage: "doc.text",
                    description: Text("converter.openMarkdownFirst")
                )
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                #if os(macOS)
                HStack(spacing: 12) {
                    previewColumn(titleKey: "converter.before", content: activeSourceText)
                    previewColumn(titleKey: "converter.after", content: preview.convertedText)
                }
                .frame(maxHeight: .infinity)
                #else
                VStack(spacing: 12) {
                    previewColumn(titleKey: "converter.after", content: preview.convertedText)
                    previewColumn(titleKey: "converter.before", content: activeSourceText)
                }
                #endif
            }
        } else {
            if batchPreviewItems.isEmpty {
                ContentUnavailableView(
                    L10n.tr("converter.nothingToConvert"),
                    systemImage: "checkmark.circle",
                    description: Text("converter.noMatchingTagsInScope")
                )
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(batchPreviewItems) { item in
                            HStack {
                                Image(systemName: "doc.text")
                                    .foregroundStyle(palette.accent)
                                Text(verbatim: item.relativePath)
                                    .font(.caption)
                                    .foregroundStyle(palette.primaryText)
                                    .lineLimit(1)
                                Spacer()
                                Text(verbatim: "\(item.replacements)")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(palette.accent.opacity(0.14), in: Capsule())
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(minHeight: 200, maxHeight: .infinity)
            }
        }
    }

    private func previewColumn(titleKey: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedStringKey(titleKey))
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.secondaryText)
            ScrollView {
                Text(verbatim: content)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(10)
            }
            #if os(iOS)
            .frame(minHeight: 160, maxHeight: 220)
            #else
            .frame(maxHeight: .infinity)
            #endif
            .background(palette.editorBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
        }
    }

    private func scopeTitle(_ sc: HTMLConverterScope) -> String {
        switch sc {
        case .selection: return L10n.tr("converter.scope.selection")
        case .currentNote: return L10n.tr("converter.scope.currentNote")
        case .folder: return L10n.tr("converter.scope.folder")
        case .entireVault: return L10n.tr("converter.scope.entireVault")
        }
    }

    private func recomputeBatchPreviewIfNeeded() {
        guard scope == .folder || scope == .entireVault else {
            batchPreviewItems = []
            return
        }
        let targetFolder: String? = scope == .folder ? selectedFolder : nil
        let rawItems = workspace.previewBatchHTMLConversion(
            direction: direction,
            folderRelativePath: targetFolder,
            settings: converterSettings
        )
        batchPreviewItems = rawItems.map {
            BatchPreviewItem(relativePath: $0.relativePath, replacements: $0.replacements, skippedAttrs: $0.skippedAttrs)
        }
    }

    private func applyConversion() {
        switch scope {
        case .selection:
            if let range = workspace.htmlConverterSelectionRange,
               let text = workspace.htmlConverterSelectionText {
                workspace.convertSelectionInActiveNote(direction: direction, selectedText: text, range: range, overrideSettings: converterSettings)
            }
        case .currentNote:
            workspace.quickConvertActiveNote(direction: direction, overrideSettings: converterSettings)
        case .folder:
            let outcome = workspace.applyBatchHTMLConversion(
                direction: direction,
                folderRelativePath: selectedFolder,
                settings: converterSettings
            )
            workspace.showStatusBanner(
                L10n.fmt("converter.batchAppliedBanner", outcome.updatedCount, outcome.totalReplacements)
            )
        case .entireVault:
            let outcome = workspace.applyBatchHTMLConversion(
                direction: direction,
                folderRelativePath: nil,
                settings: converterSettings
            )
            workspace.showStatusBanner(
                L10n.fmt("converter.batchAppliedBanner", outcome.updatedCount, outcome.totalReplacements)
            )
        }
        workspace.htmlConverterSelectionText = nil
        workspace.htmlConverterSelectionRange = nil
        dismiss()
    }
}
