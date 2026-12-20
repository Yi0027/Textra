//
//  IOSQuickViewerSheetView.swift
//  Textra
//
//  iOS & iPadOS Quick Viewer & quick-edit modal for external .md, .markdown, .canvas,
//  and .textrasketch files opened from Files, with Reading-first default, full single-file
//  tools, encryption, export/AirPrint/share, dictation, and Add-to-Vault / Open-in-Vault.
//

#if os(iOS)
import SwiftUI

public struct IOSQuickViewerSheetView: View {
    public let fileURL: URL
    public let initialHeadingAnchor: String?
    @Bindable public var workspace: WorkspaceState
    public let onOpenInVaultAndDismiss: () -> Void
    public let onOpenSiblingURL: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var docState: QuickViewerDocumentState?
    @State private var isInspectorPresented = false
    @State private var isAddToVaultSheetPresented = false
    @State private var nestedQuickViewerTarget: QuickViewerNestedFileTarget?

    public init(
        fileURL: URL,
        initialHeadingAnchor: String? = nil,
        workspace: WorkspaceState,
        onOpenInVaultAndDismiss: @escaping () -> Void,
        onOpenSiblingURL: @escaping (URL) -> Void
    ) {
        self.fileURL = fileURL
        self.initialHeadingAnchor = initialHeadingAnchor
        self.workspace = workspace
        self.onOpenInVaultAndDismiss = onOpenInVaultAndDismiss
        self.onOpenSiblingURL = onOpenSiblingURL
    }

    private var palette: TextraThemePalette {
        TextraThemePalette.palette(
            for: workspace.settings.themePreset,
            accentPreference: workspace.settings.accentColorPreference,
            colorScheme: colorScheme
        )
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let docState {
                    quickViewerContent(docState: docState)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(palette.editorBackground)
            .navigationTitle(docState?.title ?? fileURL.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") {
                        docState?.saveImmediately()
                        docState?.cleanup()
                        dismiss()
                    }
                }

                if let docState {
                    ToolbarItemGroup(placement: .primaryAction) {
                        vaultActionToolbarButton(docState: docState)
                        if docState.fileKind == .markdown && !docState.isLocked {
                            toolsMenu(docState: docState)
                        }
                    }
                }
            }
        }
        .preferredColorScheme(workspace.settings.themePreset.preferredColorScheme)
        .tint(palette.accent)
        .environment(\.openURL, OpenURLAction { url in
            if let docState {
                return docState.handleExternalOpenURL(url)
            }
            return .systemAction
        })
        .alert(
            L10n.tr("quickViewer.openLinkedFileTitle"),
            isPresented: Binding(
                get: { docState?.pendingLinkNavigation != nil },
                set: { if !$0 { docState?.pendingLinkNavigation = nil } }
            )
        ) {
            Button("quickViewer.openInNewWindow") {
                docState?.confirmOpenPendingLink(inNewWindow: true)
            }
            Button("quickViewer.replaceCurrentWindow") {
                docState?.confirmOpenPendingLink(inNewWindow: false)
            }
            Button("common.cancel", role: .cancel) {
                docState?.pendingLinkNavigation = nil
            }
        } message: {
            if let pending = docState?.pendingLinkNavigation {
                Text(verbatim: L10n.fmt("quickViewer.openLinkedFileMessage", pending.displayName))
            }
        }
        .sheet(item: $nestedQuickViewerTarget) { target in
            IOSQuickViewerSheetView(
                fileURL: target.url,
                initialHeadingAnchor: target.headingAnchor,
                workspace: workspace,
                onOpenInVaultAndDismiss: {
                    nestedQuickViewerTarget = nil
                    onOpenInVaultAndDismiss()
                },
                onOpenSiblingURL: { siblingURL in
                    nestedQuickViewerTarget = QuickViewerNestedFileTarget(url: siblingURL, headingAnchor: nil)
                }
            )
        }
        .onAppear {
            setupDocStateIfNeeded()
        }
        .onDisappear {
            docState?.saveImmediately()
            docState?.cleanup()
        }
        .onChange(of: fileURL) { _, _ in
            docState?.saveImmediately()
            docState?.cleanup()
            docState = nil
            setupDocStateIfNeeded()
        }
    }

    private func setupDocStateIfNeeded() {
        guard docState == nil else { return }
        let state = QuickViewerDocumentState(fileURL: fileURL, workspace: workspace)
        state.onRequestOpenMainWorkspace = {
            onOpenInVaultAndDismiss()
        }
        state.onRequestCloseWindow = {
            dismiss()
        }
        state.onRequestOpenSiblingFile = { siblingURL, headingAnchor in
            nestedQuickViewerTarget = QuickViewerNestedFileTarget(url: siblingURL, headingAnchor: headingAnchor)
        }
        state.onRequestReplaceCurrentFile = { siblingURL, _ in
            onOpenSiblingURL(siblingURL)
        }
        if let anchor = initialHeadingAnchor, !anchor.isEmpty {
            state.jumpToHeadingAnchor(anchor)
        }
        docState = state
    }

    @ViewBuilder
    private func quickViewerContent(docState: QuickViewerDocumentState) -> some View {
        @Bindable var bindableDoc = docState

        VStack(spacing: 0) {
            if docState.fileKind == .markdown && !docState.isLocked {
                modePickerBar(docState: docState)
                Divider()
            }

            if let conflict = docState.externalConflict {
                conflictBanner(conflict: conflict, docState: docState)
                Divider()
            }

            if let err = docState.lastErrorMessage {
                HStack {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                    Text(verbatim: err)
                        .font(.caption)
                        .lineLimit(2)
                    Spacer()
                    Button("common.dismiss") { docState.lastErrorMessage = nil }
                        .font(.caption)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.red.opacity(0.10))
                Divider()
            }

            editorSurface(docState: docState)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .bottom) {
            if let status = docState.statusBannerMessage {
                Text(verbatim: status)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .textraCapsuleSurface(settings: workspace.settings, tint: palette.accent.opacity(0.16), interactive: false)
                    .shadow(radius: 8)
                    .padding(.bottom, 16)
            }
        }
        .sheet(isPresented: $isInspectorPresented) {
            QuickViewerInspectorSheetView(docState: docState, palette: palette)
        }
        .sheet(isPresented: $isAddToVaultSheetPresented) {
            IOSAddToVaultSheetView(docState: docState, palette: palette)
        }
        .sheet(isPresented: $bindableDoc.isExportSheetPresented) {
            ExportPrintSheetView(
                docTitle: docState.title,
                options: $bindableDoc.exportOptions,
                palette: palette,
                renderHTML: { opts in docState.renderedExportHTML(palette: palette, options: opts) },
                onStatusBanner: { docState.showStatusBanner($0) },
                onError: { docState.lastErrorMessage = $0 }
            )
        }
        .sheet(isPresented: $bindableDoc.isVoiceRecorderPresented) {
            VoiceRecorderSheetView(
                settings: docState.settings,
                palette: palette,
                isEncryptedTarget: docState.isEncrypted,
                allowAudioFileAttachment: false,
                onInsertResult: { _, _, transcript in
                    docState.insertDictatedTranscript(transcript)
                }
            )
        }
        .sheet(isPresented: $bindableDoc.isTableEditorPresented) {
            AdvancedTableEditorView(
                initialTable: docState.activeTableEditContext?.table ?? docState.currentEditableTable(),
                palette: palette,
                onApply: { edited in
                    docState.applyEditedTable(edited)
                }
            )
        }
        .alert(
            L10n.fmt("encryption.encrypt", docState.title),
            isPresented: $bindableDoc.isFirstTimeEncryptionNoticePresented
        ) {
            Button("encryption.ok") {
                docState.confirmFirstTimeEncryptionNotice(dontShowAgain: false)
            }
            Button("encryption.okDonTShow") {
                docState.confirmFirstTimeEncryptionNotice(dontShowAgain: true)
            }
            Button("common.cancel", role: .cancel) {
                docState.isFirstTimeEncryptionNoticePresented = false
            }
        } message: {
            Text("encryption.ios.firstTimeMessage")
        }
        .sheet(isPresented: $bindableDoc.isEncryptSheetPresented) {
            EncryptNoteSheetView(
                relativePath: docState.fileURL.lastPathComponent,
                palette: palette,
                onEncrypt: { pw, hint, _ in
                    try docState.encryptNote(password: pw, hint: hint)
                    docState.isEncryptSheetPresented = false
                },
                onCancel: { docState.isEncryptSheetPresented = false }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $bindableDoc.isChangePasswordSheetPresented) {
            ChangeNotePasswordSheetView(
                relativePath: docState.fileURL.lastPathComponent,
                existingHint: NoteEncryptionEngine.extractHint(from: docState.rawText),
                palette: palette,
                onChangePassword: { currentPW, newPW, newHint in
                    try docState.changeNotePassword(currentPassword: currentPW, newPassword: newPW, newHint: newHint)
                    docState.isChangePasswordSheetPresented = false
                },
                onCancel: { docState.isChangePasswordSheetPresented = false }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $bindableDoc.isDecryptSheetPresented) {
            DecryptNoteSheetView(
                relativePath: docState.fileURL.lastPathComponent,
                palette: palette,
                onDecrypt: { pw in
                    try docState.decryptNotePermanently(password: pw)
                    docState.isDecryptSheetPresented = false
                },
                onCancel: { docState.isDecryptSheetPresented = false }
            )
            .presentationDetents([.medium])
        }
    }

    @ViewBuilder
    private func modePickerBar(docState: QuickViewerDocumentState) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if !docState.isShowingKanbanBoard && !docState.isOutlinerActive {
                    let modeTitleKey: LocalizedStringKey = {
                        if docState.editorMode == .simplified { return "editor.mode.simplified" }
                        switch docState.standardSubMode {
                        case .reading: return "editor.submode.reading"
                        case .livePreview: return "editor.submode.livePreview"
                        case .rawSource: return "editor.submode.rawSource"
                        }
                    }()
                    let modeIcon: String = {
                        if docState.editorMode == .simplified { return "rectangle.3.group" }
                        switch docState.standardSubMode {
                        case .reading: return "book"
                        case .livePreview: return "text.alignleft"
                        case .rawSource: return "chevron.left.forwardslash.chevron.right"
                        }
                    }()

                    Menu {
                        Button {
                            docState.setEditorMode(.standard)
                            docState.setStandardSubMode(.reading)
                        } label: {
                            Label("editor.submode.reading", systemImage: docState.editorMode == .standard && docState.standardSubMode == .reading ? "checkmark" : "book")
                        }
                        Button {
                            docState.setEditorMode(.standard)
                            docState.setStandardSubMode(.livePreview)
                        } label: {
                            Label("editor.submode.livePreview", systemImage: docState.editorMode == .standard && docState.standardSubMode == .livePreview ? "checkmark" : "text.alignleft")
                        }
                        Button {
                            docState.setEditorMode(.standard)
                            docState.setStandardSubMode(.rawSource)
                        } label: {
                            Label("editor.submode.rawSource", systemImage: docState.editorMode == .standard && docState.standardSubMode == .rawSource ? "checkmark" : "chevron.left.forwardslash.chevron.right")
                        }
                        Divider()
                        Button {
                            docState.setEditorMode(.simplified)
                        } label: {
                            Label("editor.mode.simplified", systemImage: docState.editorMode == .simplified ? "checkmark" : "rectangle.3.group")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: modeIcon)
                                .font(.system(size: 12, weight: .semibold))
                            Text(modeTitleKey)
                                .font(.caption.weight(.medium))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.border, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }

                if docState.isKanbanDocument {
                    Button {
                        docState.toggleKanbanSource()
                    } label: {
                        Label(
                            docState.isShowingKanbanBoard ? L10n.tr("editor.markdown") : L10n.tr("editor.board"),
                            systemImage: docState.isShowingKanbanBoard ? "doc.plaintext" : "rectangle.split.3x1"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.border, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }

                if docState.isDirty {
                    Text(verbatim: "• Edited")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .textraHorizontalEdgeFade()
        .background(palette.sidebarBackground.opacity(0.65))
    }

    @ViewBuilder
    private func vaultActionToolbarButton(docState: QuickViewerDocumentState) -> some View {
        switch docState.vaultMembership {
        case .outsideVault:
            Button {
                isAddToVaultSheetPresented = true
            } label: {
                Label("quickViewer.addToVault", systemImage: "tray.and.arrow.down")
            }

        case .insideActiveVault, .insideOtherSavedVault:
            Button {
                docState.openInVault()
            } label: {
                Label("quickViewer.openInVault", systemImage: "arrow.up.forward.app")
            }
        }
    }

    @ViewBuilder
    private func toolsMenu(docState: QuickViewerDocumentState) -> some View {
        Menu {
            Button {
                isInspectorPresented = true
            } label: {
                Label("ios.editor.inspector", systemImage: "info.circle")
            }

            Button {
                docState.openExportSheet()
            } label: {
                Label("editor.exportPrint", systemImage: "square.and.arrow.up")
            }

            if docState.settings.isPluginEnabled(.voiceNotes) {
                Button {
                    docState.openVoiceRecorder()
                } label: {
                    Label("editor.voiceNoteDictate", systemImage: "mic")
                }
            }

            if docState.settings.isPluginEnabled(.outlinerTablesQuickAdd) && !docState.isShowingKanbanBoard {
                Button {
                    docState.toggleOutliner()
                } label: {
                    Label("plugins.outliner.title", systemImage: "list.bullet.indent")
                }

                Button {
                    docState.openTableEditor()
                } label: {
                    Label("plugins.tables.title", systemImage: "tablecells.badge.ellipsis")
                }
            }

            if docState.settings.isPluginEnabled(.linter) && !docState.isShowingKanbanBoard {
                Button {
                    docState.lintDocument()
                } label: {
                    Label("editor.formatLintNote", systemImage: "wand.and.stars")
                }
            }

            Divider()

            if docState.isEncrypted {
                Button {
                    docState.lockNote()
                } label: {
                    Label("editor.lockNow", systemImage: "lock")
                }
                Button {
                    docState.isChangePasswordSheetPresented = true
                } label: {
                    Label("editor.changePassword", systemImage: "key")
                }
                Button(role: .destructive) {
                    docState.isDecryptSheetPresented = true
                } label: {
                    Label("editor.removeEncryption", systemImage: "lock.open")
                }
            } else {
                Button {
                    docState.beginEncryptNote()
                } label: {
                    Label("editor.lockNoteWithPassword", systemImage: "lock")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    @ViewBuilder
    private func conflictBanner(conflict: ExternalFileConflict, docState: QuickViewerDocumentState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(conflict.isDiskDeleted ? "watcher.conflict.deleted" : "watcher.conflict.modified")
                .font(.caption.weight(.semibold))
            HStack(spacing: 8) {
                Button(conflict.isDiskDeleted ? L10n.tr("common.close") : L10n.tr("editor.reloadFromDisk")) {
                    docState.resolveConflictReloadFromDisk()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("editor.keepMine") {
                    docState.resolveConflictKeepLocal()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("editor.saveConflictCopy") {
                    docState.resolveConflictSaveCopy()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    @ViewBuilder
    private func editorSurface(docState: QuickViewerDocumentState) -> some View {
        @Bindable var bindableDoc = docState
        let textBinding = Binding<String>(
            get: { docState.rawText },
            set: { docState.updateText($0) }
        )

        switch docState.fileKind {
        case .canvas:
            CanvasEditorView(
                rawJSON: textBinding,
                settings: docState.settings,
                palette: palette,
                availableNotes: [],
                readNoteExcerpt: { _ in "" },
                onOpenNote: { _ in }
            )

        case .sketch:
            FreehandSketchView(
                rawJSON: textBinding,
                fileTitle: docState.title,
                settings: docState.settings,
                palette: palette,
                vaultRootURL: docState.fileURL.deletingLastPathComponent(),
                allVaultImagePaths: [],
                initialTool: nil,
                onOpenFlashcards: nil
            )

        default:
            if docState.isLocked {
                LockedNoteView(
                    relativePath: docState.fileURL.lastPathComponent,
                    title: docState.title,
                    hint: NoteEncryptionEngine.extractHint(from: docState.rawText),
                    palette: palette,
                    settings: docState.settings,
                    onUnlock: { pw in
                        try docState.unlockNote(password: pw)
                    }
                )
            } else if docState.isShowingKanbanBoard {
                KanbanBoardView(
                    content: textBinding,
                    palette: palette,
                    settings: docState.settings,
                    onOpenWikilink: { target in
                        docState.openWikilink(WikilinkReference(raw: "[[\(target)]]", target: target))
                    }
                )
            } else if docState.isOutlinerActive {
                OutlinerView(
                    content: textBinding,
                    lineRange: $bindableDoc.outlinerLineRange,
                    palette: palette,
                    settings: docState.settings
                )
            } else {
                switch docState.editorMode {
                case .standard:
                    switch docState.standardSubMode {
                    case .livePreview, .rawSource:
                        StandardMarkdownTextView(
                            text: textBinding,
                            subMode: docState.standardSubMode,
                            syntax: docState.settings.syntaxExtensions,
                            palette: palette,
                            fontSize: docState.settings.editorFontSize,
                            lineSpacing: docState.settings.editorLineSpacing,
                            showLineNumbersInRawMode: docState.settings.showLineNumbersInRawMode,
                            scrollToLine: docState.scrollTargetLine,
                            navigationHighlightLine: docState.navigationHighlightLine,
                            navigationHighlightToken: docState.navigationHighlightToken,
                            noteTitlesForAutocomplete: [],
                            onOpenWikilink: { docState.openWikilink($0) },
                            onCursorLineChange: { docState.cursorLine = $0 },
                            onCreateFlashcardFromSelection: nil
                        )
                    case .reading:
                        ReadingView(
                            rawMarkdown: docState.rawText,
                            syntax: docState.settings.syntaxExtensions,
                            palette: palette,
                            fontSize: docState.settings.editorFontSize,
                            vaultRootURL: docState.fileURL.deletingLastPathComponent(),
                            currentNoteRelativePath: docState.fileURL.lastPathComponent,
                            allVaultFilePaths: [],
                            resolveWikilink: { _ in nil },
                            scrollToLine: docState.scrollTargetLine,
                            navigationHighlightLine: docState.navigationHighlightLine,
                            navigationHighlightToken: docState.navigationHighlightToken,
                            pluginContext: makeStandalonePluginContext(docState: docState),
                            styleOptions: ReadingStyleOptions(settings: docState.settings),
                            onOpenWikilink: { docState.openWikilink($0) },
                            onToggleTaskLine: { docState.toggleTaskCheckbox(atLine: $0) }
                        )
                    }
                case .simplified:
                    SimplifiedWYSIWYGEditorView(
                        rawMarkdown: textBinding,
                        settings: docState.settings,
                        palette: palette,
                        availableNoteTitles: [],
                        vaultRootURL: docState.fileURL.deletingLastPathComponent(),
                        availableFilePaths: [],
                        currentNoteRelativePath: docState.fileURL.lastPathComponent,
                        scrollToLine: docState.scrollTargetLine,
                        navigationHighlightLine: docState.navigationHighlightLine,
                        navigationHighlightToken: docState.navigationHighlightToken,
                        pluginContext: makeStandalonePluginContext(docState: docState),
                        onSelectLine: { docState.cursorLine = $0 },
                        onOpenWikilink: { docState.openWikilink($0) },
                        onOpenTableEditor: { docState.openTableEditor() },
                        onOpenOutliner: { docState.toggleOutliner() },
                        onCreateFlashcardFromSelection: nil,
                        onCopySyncedBlockEmbed: nil,
                        readNoteExcerpt: nil
                    )
                }
            }
        }
    }

    private func makeStandalonePluginContext(docState: QuickViewerDocumentState) -> ReadingPluginContext {
        ReadingPluginContext(
            vaultEntries: [],
            enabledPlugins: docState.settings.enabledPlugins,
            blockSyncRevision: 0,
            visitedBlockEmbedKeys: [],
            onOpenNoteAtLine: { _, _ in },
            onToggleVaultTask: { _ in },
            readLiveNoteText: { _ in nil },
            resolveWikilinkPath: { _ in nil },
            onUpdateEmbeddedBlock: { _, _, _ in }
        )
    }
}

private struct QuickViewerInspectorSheetView: View {
    @Bindable var docState: QuickViewerDocumentState
    let palette: TextraThemePalette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let parsed = MarkdownParser.parseCached(docState.rawText, syntax: docState.settings.syntaxExtensions)
        let wordCount = docState.rawText.split { $0.isWhitespace || $0.isNewline }.count
        let charCount = docState.rawText.count
        let readingMinutes = max(1, Int(ceil(Double(wordCount) / 200.0)))
        let formattedSize = ByteCountFormatter.string(fromByteCount: docState.diskFileSizeBytes, countStyle: .file)

        NavigationStack {
            List {
                Section("quickViewer.documentInfo") {
                    LabeledContent(L10n.tr("quickViewer.words"), value: "\(wordCount)")
                    LabeledContent(L10n.tr("quickViewer.characters"), value: "\(charCount)")
                    LabeledContent(L10n.tr("quickViewer.readingTime"), value: "\(readingMinutes) min")
                    LabeledContent(L10n.tr("quickViewer.fileSize"), value: formattedSize)
                }

                Section("sidebar.outline") {
                    if parsed.headings.isEmpty {
                        Text("quickViewer.noHeadings")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(parsed.headings) { heading in
                            Button {
                                docState.jumpToLine(heading.lineNumber)
                                dismiss()
                            } label: {
                                Text(verbatim: heading.title)
                                    .padding(.leading, CGFloat(max(0, heading.level - 1)) * 12)
                            }
                        }
                    }
                }

                Section("inspector.tab.properties") {
                    PropertiesEditorView(
                        properties: parsed.frontmatter,
                        palette: palette,
                        onSaveProperty: { key, value, kind in
                            docState.saveYAMLProperty(key: key, value: value, kind: kind)
                        },
                        onDeleteProperty: { key in
                            docState.deleteYAMLProperty(key: key)
                        }
                    )
                }
            }
            .navigationTitle(L10n.tr("ios.editor.inspector"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.done") { dismiss() }
                }
            }
        }
    }
}

private struct IOSAddToVaultSheetView: View {
    @Bindable var docState: QuickViewerDocumentState
    let palette: TextraThemePalette
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSubfolder: String = ""
    @State private var transferMode: QuickViewerVaultTransferMode = .copy
    @State private var filename: String = ""
    @State private var openInVaultAfterAdding: Bool = true

    var body: some View {
        let vaultManager = docState.workspace.vaultManager

        NavigationStack {
            Form {
                if let activeVault = vaultManager.activeVault {
                    let subfolders = QuickViewerVaultImporter.collectSubfolders(from: vaultManager.rootNodes)

                    Section("quickViewer.activeVault") {
                        Label(activeVault.name, systemImage: "folder.fill")
                    }

                    Section("quickViewer.destinationFolder") {
                        Picker("quickViewer.destinationFolder", selection: $selectedSubfolder) {
                            ForEach(subfolders, id: \.self) { folder in
                                if folder.isEmpty {
                                    Text("quickViewer.vaultRoot").tag("")
                                } else {
                                    Text(verbatim: folder).tag(folder)
                                }
                            }
                        }

                        Picker("quickViewer.transferAction", selection: $transferMode) {
                            Text("quickViewer.copyToVault").tag(QuickViewerVaultTransferMode.copy)
                            Text("quickViewer.moveToVault").tag(QuickViewerVaultTransferMode.move)
                        }
                        .pickerStyle(.segmented)
                    }

                    Section("quickViewer.fileName") {
                        TextField("quickViewer.fileName", text: $filename)
                        Toggle("quickViewer.openInVaultAfterAdding", isOn: $openInVaultAfterAdding)
                    }
                } else {
                    Section {
                        Text("quickViewer.noActiveVault")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(L10n.tr("quickViewer.addToVaultTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                if vaultManager.activeVault != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("quickViewer.addToVault") {
                            docState.addToActiveVault(
                                subfolder: selectedSubfolder,
                                mode: transferMode,
                                filename: filename,
                                openInVaultAfterAdding: openInVaultAfterAdding
                            )
                            dismiss()
                        }
                        .disabled(filename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .onAppear {
            if filename.isEmpty {
                filename = docState.fileURL.lastPathComponent
            }
        }
    }
}

private struct QuickViewerNestedFileTarget: Identifiable {
    let url: URL
    let headingAnchor: String?
    var id: String { QuickViewerSupportedFile.canonicalURL(for: url).path }
}
#endif
