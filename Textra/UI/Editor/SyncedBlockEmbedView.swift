//
//  SyncedBlockEmbedView.swift
//  Textra
//
//  Renders bidirectional ![[Note#^block]] embeds with live two-way synchronization,
//  inline editing, interactive table/task/progress controls, and cycle protection.
//

import SwiftUI

/// Interactive synced block transclusion frame used by ReadingView and Simplified Mode.
struct SyncedBlockEmbedView: View {
    let reference: WikilinkReference
    let blockID: String
    let currentNoteRelativePath: String?
    let syntax: SyntaxExtensionSettings
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    let allVaultFilePaths: [String]
    let resolveWikilink: (String) -> String?
    let pluginContext: ReadingPluginContext
    let styleOptions: ReadingStyleOptions
    let onOpenWikilink: (WikilinkReference) -> Void

    @State private var isEditingInline = false
    @State private var draftMarkdown = ""
    @State private var editingTable: EditableMarkdownTable?

    var body: some View {
        let _ = pluginContext.blockSyncRevision
        let resolvedPath: String = {
            if reference.target.isEmpty {
                return currentNoteRelativePath ?? ""
            }
            return resolveWikilink(reference.target) ?? reference.target
        }()
        let displayTitle: String = {
            if !reference.target.isEmpty {
                return reference.target
            }
            let name = (resolvedPath as NSString).lastPathComponent
            return name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name
        }()
        let embedKey = "\(resolvedPath)#^\(blockID)"
        let isCyclicOrTooDeep = resolvedPath.isEmpty
            ? false
            : (pluginContext.visitedBlockEmbedKeys.contains(embedKey) || pluginContext.visitedBlockEmbedKeys.count >= 3)

        VStack(alignment: .leading, spacing: 8) {
            if isCyclicOrTooDeep {
                cyclicWarningBanner(displayTitle: displayTitle)
            } else if let sourceText = pluginContext.readLiveNoteText(resolvedPath),
                      let slice = BlockEmbedResolver.extractBlock(blockID: blockID, from: sourceText, syntax: syntax) {
                headerBar(
                    displayTitle: displayTitle,
                    resolvedPath: resolvedPath,
                    slice: slice
                )

                Divider()

                if isEditingInline {
                    inlineEditor(resolvedPath: resolvedPath, slice: slice)
                } else {
                    liveSyncedContent(
                        resolvedPath: resolvedPath,
                        embedKey: embedKey,
                        slice: slice
                    )
                }
            } else {
                missingBlockBanner(displayTitle: displayTitle, resolvedPath: resolvedPath)
            }
        }
        .padding(10)
        .background(palette.cardBackground.opacity(0.85), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(palette.accent)
                    .frame(width: 3)
                    .padding(.vertical, 6)
                    .padding(.leading, 3)
                Spacer()
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.accent.opacity(0.32), lineWidth: 1)
        )
        .sheet(item: $editingTable) { initialTable in
            AdvancedTableEditorView(
                initialTable: initialTable,
                palette: palette,
                onApply: { edited in
                    let serialized = AdvancedTablesEngine.serialize(edited)
                    pluginContext.onUpdateEmbeddedBlock(resolvedPath, blockID, serialized)
                }
            )
        }
    }

    // MARK: - Header & Banners

    private func headerBar(
        displayTitle: String,
        resolvedPath: String,
        slice: ResolvedBlockSlice
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.accent)

            Text(displayTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)

            Text(verbatim: "^\(blockID)")
                .font(.caption2.monospaced().weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(palette.accent.opacity(0.14), in: Capsule())
                .foregroundStyle(palette.accent)

            Text("embed.liveSync")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.green)

            Spacer()

            if case .table = slice.parsedBlock,
               let parsedTable = AdvancedTablesEngine.extractFirstTable(from: slice.cleanBlockMarkdown) {
                Button {
                    editingTable = parsedTable
                } label: {
                    Label("wysiwyg.editTable", systemImage: "tablecells.badge.ellipsis")
                        .font(.caption2)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            Button(isEditingInline ? L10n.tr("common.cancel") : L10n.tr("embed.edit")) {
                if isEditingInline {
                    isEditingInline = false
                } else {
                    draftMarkdown = slice.cleanBlockMarkdown
                    isEditingInline = true
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                let targetRef = WikilinkReference(
                    raw: reference.raw,
                    target: resolvedPath,
                    blockID: blockID,
                    isEmbed: false,
                    lineNumber: slice.contentLineRange.lowerBound + 1
                )
                onOpenWikilink(targetRef)
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.secondaryText)
            .help(L10n.fmt("embed.openSourceBlockAt", "\(slice.contentLineRange.lowerBound + 1)"))
        }
        .padding(.leading, 6)
    }

    private func cyclicWarningBanner(displayTitle: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.orange)
            Text(L10n.fmt("embed.stoppedNestedCircularBlock", "\(displayTitle)", "\(blockID)"))
                .font(.caption)
                .foregroundStyle(palette.secondaryText)
            Spacer()
        }
        .padding(.leading, 6)
    }

    private func missingBlockBanner(displayTitle: String, resolvedPath: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.text.magnifyingglass")
                .foregroundStyle(palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.fmt("embed.syncedBlockNotFound", "\(blockID)", "\(displayTitle)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Text(L10n.fmt("embed.makeSureTheSource", "\(blockID)"))
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
            }
            Spacer()
            if !resolvedPath.isEmpty {
                Button("canvas.openNote") {
                    onOpenWikilink(WikilinkReference(
                        raw: reference.raw,
                        target: resolvedPath,
                        isEmbed: false,
                        lineNumber: reference.lineNumber
                    ))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.leading, 6)
    }

    // MARK: - Live Interactive Body & Inline Editor

    @ViewBuilder
    private func liveSyncedContent(
        resolvedPath: String,
        embedKey: String,
        slice: ResolvedBlockSlice
    ) -> some View {
        let nextContext = pluginContext.advancingRecursion(forEmbedKey: embedKey)
        if let block = slice.parsedBlock {
            switch block {
            case .progressBar(_, let label, let percentage, _):
                VStack(alignment: .leading, spacing: 6) {
                    MarkdownBlockView(
                        block: block,
                        palette: palette,
                        fontSize: fontSize,
                        vaultRootURL: vaultRootURL,
                        currentNoteRelativePath: resolvedPath,
                        allVaultFilePaths: allVaultFilePaths,
                        resolveWikilink: resolveWikilink,
                        syntax: syntax,
                        pluginContext: nextContext,
                        styleOptions: styleOptions,
                        onOpenWikilink: onOpenWikilink,
                        onToggleTaskLine: { _ in }
                    )

                    HStack(spacing: 8) {
                        Text("embed.adjust")
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryText)
                        Slider(
                            value: Binding(
                                get: { percentage },
                                set: { newVal in
                                    let clamped = min(max(newVal, 0), 100)
                                    let pctInt = Int(clamped.rounded())
                                    let updatedLine = label.flatMap { $0.isEmpty ? nil : $0 }
                                        .map { "[progress: \($0) | \(pctInt)%]" }
                                        ?? "[progress: \(pctInt)%]"
                                    pluginContext.onUpdateEmbeddedBlock(resolvedPath, blockID, updatedLine)
                                }
                            ),
                            in: 0...100,
                            step: 5
                        )
                        .frame(maxWidth: 220)
                    }
                }
                .padding(.leading, 6)

            default:
                MarkdownBlockView(
                    block: block,
                    palette: palette,
                    fontSize: fontSize,
                    vaultRootURL: vaultRootURL,
                    currentNoteRelativePath: resolvedPath,
                    allVaultFilePaths: allVaultFilePaths,
                    resolveWikilink: resolveWikilink,
                    syntax: syntax,
                    pluginContext: nextContext,
                    styleOptions: styleOptions,
                    onOpenWikilink: onOpenWikilink,
                    onToggleTaskLine: { localLine in
                        let updatedSlice = MarkdownSerializer.togglingTask(
                            atLine: localLine,
                            in: slice.cleanBlockMarkdown
                        )
                        if updatedSlice != slice.cleanBlockMarkdown {
                            pluginContext.onUpdateEmbeddedBlock(resolvedPath, blockID, updatedSlice)
                        }
                    }
                )
                .padding(.leading, 6)
            }
        } else {
            Text(slice.cleanBlockMarkdown)
                .font(.system(size: fontSize))
                .foregroundStyle(palette.primaryText)
                .padding(.leading, 6)
        }
    }

    private func inlineEditor(resolvedPath: String, slice: ResolvedBlockSlice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $draftMarkdown)
                .font(.system(size: max(12, fontSize - 1), design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 74, maxHeight: 220)
                .background(palette.editorBackground, in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(palette.accent.opacity(0.45), lineWidth: 1)
                )

            HStack {
                Text(L10n.fmt("embed.editsSyncLiveBack", "\(resolvedPath)", "\(blockID)"))
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Button("embed.applyChanges") {
                    pluginContext.onUpdateEmbeddedBlock(resolvedPath, blockID, draftMarkdown)
                    isEditingInline = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.leading, 6)
        .onAppear {
            draftMarkdown = slice.cleanBlockMarkdown
        }
    }
}
