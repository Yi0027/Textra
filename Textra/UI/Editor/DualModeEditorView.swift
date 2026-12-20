//
//  DualModeEditorView.swift
//  Textra
//
//  Unified editor container providing Standard Mode (Live Preview / Raw Source / Reading)
//  and Simplified Mode (WYSIWYG), plus Split Preview and Detached Preview Window controls.
//

import SwiftUI

/// Hosts the active note's mode switcher and renders either Standard or Simplified editing.
public struct DualModeEditorView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var isWholeNoteFlashing = false
    @State private var lastFlashedToken: UUID?
    #if os(iOS)
    @State private var isIOSPreviewSheetPresented = false
    @State private var currentScrollAnchorLine: Int = 1
    #endif

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
    }

    public var body: some View {
        if let tab = workspace.activeTab {
            VStack(spacing: 0) {
                #if os(iOS)
                if tab.document.fileKind != .canvas && tab.document.fileKind != .sketch {
                    editorHeader(tab: tab)
                    Divider()
                }
                #else
                editorHeader(tab: tab)
                Divider()
                #endif
                if let conflict = workspace.externalConflicts[tab.document.relativePath] {
                    externalConflictBanner(conflict: conflict)
                    Divider()
                }
                editorContent(tab: tab)
                    .overlay {
                        Rectangle()
                            .fill(palette.accent.opacity(isWholeNoteFlashing ? 0.14 : 0.0))
                            .allowsHitTesting(false)
                            .animation(.easeInOut(duration: 0.25), value: isWholeNoteFlashing)
                    }
                    .onAppear {
                        triggerWholeNoteFlashIfNeeded(tab: tab)
                    }
                    .onChange(of: tab.navigationHighlightToken) { _, _ in
                        triggerWholeNoteFlashIfNeeded(tab: tab)
                    }
            }
            #if os(iOS)
            .background {
                palette.editorBackground.ignoresSafeArea()
            }
            #endif
            #if os(iOS)
            .sheet(isPresented: $isIOSPreviewSheetPresented) {
                NavigationStack {
                    ReadingView(
                        rawMarkdown: tab.document.rawText,
                        syntax: workspace.settings.syntaxExtensions,
                        palette: palette,
                        fontSize: workspace.settings.editorFontSize,
                        vaultRootURL: workspace.vaultManager.activeVaultURL,
                        currentNoteRelativePath: tab.document.relativePath,
                        allVaultFilePaths: workspace.vaultManager.allRelativeFilePaths(),
                        resolveWikilink: { workspace.vaultManager.linkIndex.resolveWikilink($0) },
                        scrollToLine: currentScrollAnchorLine,
                        pluginContext: workspace.makeReadingPluginContext(),
                        styleOptions: ReadingStyleOptions(settings: workspace.settings),
                        onOpenWikilink: { ref in
                            isIOSPreviewSheetPresented = false
                            workspace.openWikilink(ref)
                        },
                        onToggleTaskLine: { line in
                            workspace.toggleTaskCheckbox(atLine: line)
                        }
                    )
                    .navigationTitle(tab.document.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("common.done") {
                                isIOSPreviewSheetPresented = false
                            }
                        }
                    }
                }
                .preferredColorScheme(workspace.settings.themePreset.preferredColorScheme)
                .tint(palette.accent)
            }
            #endif
        } else {
            emptyState
        }
    }

    private func triggerWholeNoteFlashIfNeeded(tab: EditorTab) {
        guard let token = tab.navigationHighlightToken,
              token != lastFlashedToken
        else { return }
        lastFlashedToken = token
        guard tab.navigationHighlightLine == nil else {
            isWholeNoteFlashing = false
            return
        }
        isWholeNoteFlashing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            if lastFlashedToken == token {
                isWholeNoteFlashing = false
            }
        }
    }

    private func editorHeader(tab: EditorTab) -> some View {
        HStack(spacing: 8) {
            let isLocked = workspace.isNoteLocked(document: tab.document)
            #if os(iOS)
            let showBreadcrumb = horizontalSizeClass == .regular
            #else
            let showBreadcrumb = true
            #endif

            if showBreadcrumb {
                HStack(spacing: 6) {
                    if tab.document.isEncrypted && !isLocked {
                        Button {
                            workspace.lockNote(relativePath: tab.document.relativePath)
                        } label: {
                            Image(systemName: "lock.open.fill")
                                .foregroundStyle(Color.green)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("editor.lockEncryptedNote")
                    } else {
                        Image(systemName: tab.document.isEncrypted ? "lock.fill" : iconForFileKind(tab.document.fileKind))
                            .foregroundStyle(tab.document.isEncrypted ? Color.orange : palette.secondaryText)
                    }
                    #if os(macOS)
                    let showPathText = true
                    #else
                    let showPathText = horizontalSizeClass == .regular
                    #endif
                    if showPathText {
                        Text(tab.document.relativePath)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if tab.document.isDirty && !isLocked {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(minWidth: 0, alignment: .leading)
                .layoutPriority(-1)

                #if os(macOS)
                Spacer(minLength: 8)
                #endif
            }

            if tab.document.fileKind == .markdown {
                if isLocked {
                    HStack {
                        Spacer(minLength: 0)
                        Label("editor.encryptedLocked", systemImage: "lock.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                        #if os(iOS)
                        Spacer(minLength: 0)
                        #endif
                    }
                } else {
                let isKanban = workspace.settings.isPluginEnabled(.kanban) && KanbanEngine.isKanbanDocument(tab.document.rawText)
                let showingKanban = workspace.isShowingKanbanBoard(for: tab)
                let showingOutliner = workspace.isOutlinerActive(for: tab.id)

                #if os(iOS)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if tab.document.isEncrypted {
                            Button {
                                workspace.lockNote(relativePath: tab.document.relativePath)
                            } label: {
                                TextraToolbarIconLabel(
                                    systemName: "lock.open.fill",
                                    semanticTint: .green,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)

                            Menu {
                                Button("editor.lockNow") {
                                    workspace.lockNote(relativePath: tab.document.relativePath)
                                }
                                Button("editor.changePassword") {
                                    workspace.changePasswordTargetPath = tab.document.relativePath
                                }
                                Button("editor.removeEncryption", role: .destructive) {
                                    workspace.decryptPermanentlyTargetPath = tab.document.relativePath
                                }
                            } label: {
                                TextraToolbarIconLabel(
                                    systemName: "key.horizontal",
                                    semanticTint: .orange,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                workspace.beginEncryptNote(relativePath: tab.document.relativePath)
                            } label: {
                                TextraToolbarIconLabel(
                                    systemName: "lock",
                                    isActive: false,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        if !showingKanban && !showingOutliner {
                            iosModeDropdownMenu
                        }

                        if isKanban {
                            Button {
                                workspace.toggleKanbanSource(for: tab.id)
                            } label: {
                                TextraToolbarIconLabel(
                                    systemName: showingKanban ? "doc.plaintext" : "rectangle.split.3x1",
                                    isActive: showingKanban,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        if workspace.settings.isPluginEnabled(.outlinerTablesQuickAdd) && !showingKanban {
                            Button {
                                workspace.toggleOutliner(for: tab.id)
                            } label: {
                                TextraToolbarIconLabel(
                                    systemName: "list.bullet.indent",
                                    isActive: showingOutliner,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)

                            Button {
                                workspace.openTableEditorForActiveCursor()
                            } label: {
                                TextraToolbarIconLabel(
                                    systemName: "tablecells.badge.ellipsis",
                                    isActive: workspace.isTableEditorPresented,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        if workspace.settings.isPluginEnabled(.linter) && !showingKanban {
                            Button {
                                workspace.lintActiveDocument()
                            } label: {
                                TextraToolbarIconLabel(
                                    systemName: "wand.and.stars",
                                    isActive: false,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            isIOSPreviewSheetPresented = true
                        } label: {
                            TextraToolbarIconLabel(
                                systemName: "eye",
                                isActive: isIOSPreviewSheetPresented,
                                palette: palette
                            )
                        }
                        .buttonStyle(.plain)

                        if workspace.settings.isPluginEnabled(.voiceNotes) {
                            Button {
                                workspace.openVoiceRecorder()
                            } label: {
                                TextraToolbarIconLabel(
                                    systemName: "mic",
                                    isActive: false,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            workspace.openExportSheet()
                        } label: {
                            TextraToolbarIconLabel(
                                systemName: "square.and.arrow.up",
                                isActive: false,
                                palette: palette
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                }
                .textraHorizontalEdgeFade()
                .frame(minWidth: 0)
                #else
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if tab.document.isEncrypted {
                            Menu {
                                Button("editor.lockNow") {
                                    workspace.lockNote(relativePath: tab.document.relativePath)
                                }
                                Button("editor.changePassword") {
                                    workspace.changePasswordTargetPath = tab.document.relativePath
                                }
                                Button("editor.removeEncryption", role: .destructive) {
                                    workspace.decryptPermanentlyTargetPath = tab.document.relativePath
                                }
                            } label: {
                                Label("editor.noteEncryptionOptions", systemImage: "key.horizontal")
                                    .labelStyle(.iconOnly)
                            }
                            .menuIndicator(.hidden)
                            .buttonStyle(.bordered)
                            .help("editor.noteEncryptionOptions")
                        } else {
                            Button {
                                workspace.beginEncryptNote(relativePath: tab.document.relativePath)
                            } label: {
                                Label("editor.lockNoteWithPassword", systemImage: "lock")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.bordered)
                            .help("editor.lockNoteWithPassword2")
                        }
                        if isKanban {
                            Button {
                                workspace.toggleKanbanSource(for: tab.id)
                            } label: {
                                Label(showingKanban ? L10n.tr("editor.markdown") : L10n.tr("editor.board"), systemImage: showingKanban ? "doc.plaintext" : "rectangle.split.3x1")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .tint(showingKanban ? palette.accent : nil)
                            .help("editor.toggleKanbanBoardMarkdown")
                        }

                        if workspace.settings.isPluginEnabled(.outlinerTablesQuickAdd) && !showingKanban {
                            Button {
                                workspace.toggleOutliner(for: tab.id)
                            } label: {
                                Label("plugins.outliner.title", systemImage: "list.bullet.indent")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.bordered)
                            .tint(showingOutliner ? palette.accent : nil)
                            .help("editor.toggleOutlinerView")

                            Button {
                                workspace.openTableEditorForActiveCursor()
                            } label: {
                                Label("plugins.tables.title", systemImage: "tablecells.badge.ellipsis")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.bordered)
                            .tint(workspace.isTableEditorPresented ? palette.accent : nil)
                            .help("editor.openAdvancedTableEditor")
                        }

                        if workspace.settings.isPluginEnabled(.linter) && !showingKanban {
                            Button {
                                workspace.lintActiveDocument()
                            } label: {
                                Label("editor.formatLintNote", systemImage: "wand.and.stars")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.bordered)
                            .help("editor.formatLintNoteF")
                        }

                        if !showingKanban && !showingOutliner {
                            // Global Mode Switch: Standard vs Simplified WYSIWYG
                            TextraSegmentedControl(
                                selection: Binding(
                                    get: { workspace.globalEditorMode },
                                    set: { workspace.setActiveEditorMode($0) }
                                ),
                                segments: [
                                    .init(.standard) { Text("editor.mode.standard") },
                                    .init(.simplified) { Text("editor.mode.simplified") }
                                ],
                                palette: palette,
                                settings: workspace.settings,
                                animated: false
                            )

                            // Global Standard Sub-mode Switch: Live Preview / Raw Source / Reading
                            if workspace.globalEditorMode == .standard {
                                TextraSegmentedControl(
                                    selection: Binding(
                                        get: { workspace.globalStandardSubMode },
                                        set: { workspace.setActiveStandardSubMode($0) }
                                    ),
                                    segments: [
                                        .init(.livePreview) { Text("editor.submode.livePreview") },
                                        .init(.rawSource) { Text("editor.submode.rawSource") },
                                        .init(.reading) { Text("editor.submode.reading") }
                                    ],
                                    palette: palette,
                                    settings: workspace.settings,
                                    animated: false
                                )
                            }
                        }

                        // Linked Split Preview toggle
                        let splitDisabled = workspace.splitMode != .linkedPreview
                            && (!workspace.canFitSplitPreview || !workspace.canUseSplitPreviewForActiveDocument)
                        let splitHelp: String = {
                            if workspace.splitMode != .linkedPreview && !workspace.canUseSplitPreviewForActiveDocument {
                                return "Live Reading Preview is only available for Markdown notes"
                            }
                            if workspace.splitMode != .linkedPreview && !workspace.canFitSplitPreview {
                                return "Increase window size to open Live Reading Preview"
                            }
                            return "Toggle Live Reading Split Preview (⌘\\)"
                        }()
                        Group {
                            Button {
                                workspace.toggleSplitPreview()
                            } label: {
                                Label("editor.preview.split", systemImage: workspace.splitMode == .linkedPreview ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.bordered)
                            .tint(workspace.splitMode == .linkedPreview ? palette.accent : nil)
                            .disabled(splitDisabled)
                        }
                        .help(splitHelp)

                        // Detached Preview Window
                        Button {
                            TextraAppCoordinator.shared.openDetachedPreviewWindow()
                        } label: {
                            Label("editor.preview.window", systemImage: "macwindow.on.rectangle")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.bordered)
                        .tint(workspace.isDetachedPreviewWindowOpen ? palette.accent : nil)
                        .help("editor.openLivePreviewIn")

                        // Voice Note & Local Dictation (visible when Voice Notes plugin is enabled)
                        if workspace.settings.isPluginEnabled(.voiceNotes) {
                            Button {
                                workspace.openVoiceRecorder()
                            } label: {
                                Label("editor.voiceNoteDictate", systemImage: "mic")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.bordered)
                            .help("editor.recordVoiceNoteOr")
                        }

                        // Export PDF / HTML & Print
                        Button {
                            workspace.openExportSheet()
                        } label: {
                            Label("editor.exportPrint", systemImage: "square.and.arrow.up")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.bordered)
                        .help("editor.exportNoteAsPDF")
                    }
                    .padding(.horizontal, 12)
                }
                .textraHorizontalEdgeFade(fadeWidth: 12)
                .frame(minWidth: 0)
                #endif
                }
            } else {
                Text(badgeLabel(for: tab.document.fileKind))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .textraCapsuleSurface(
                        settings: workspace.settings,
                        tint: palette.accent.opacity(0.22),
                        interactive: false
                    )

                #if os(macOS)
                Button {
                    TextraAppCoordinator.shared.openDetachedPreviewWindow()
                } label: {
                    Label("editor.preview.window", systemImage: "macwindow.on.rectangle")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .tint(workspace.isDetachedPreviewWindowOpen ? palette.accent : nil)
                .help("editor.openInSeparateWindow")
                #endif
            }
        }
        #if os(iOS)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(palette.sidebarBackground.opacity(0.85))
        #else
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.65))
        #endif
    }

    #if os(iOS)
    private var iosModeDropdownMenu: some View {
        let modeIcon: String = {
            if workspace.globalEditorMode == .simplified { return "rectangle.3.group" }
            switch workspace.globalStandardSubMode {
            case .livePreview: return "text.alignleft"
            case .rawSource: return "chevron.left.forwardslash.chevron.right"
            case .reading: return "book"
            }
        }()
        let modeTitleKey: LocalizedStringKey = {
            if workspace.globalEditorMode == .simplified { return "editor.mode.simplified" }
            switch workspace.globalStandardSubMode {
            case .livePreview: return "editor.submode.livePreview"
            case .rawSource: return "editor.submode.rawSource"
            case .reading: return "editor.submode.reading"
            }
        }()

        return Menu {
            Button {
                workspace.setActiveEditorMode(.standard)
                workspace.setActiveStandardSubMode(.livePreview)
            } label: {
                Label("editor.submode.livePreview", systemImage: workspace.globalEditorMode == .standard && workspace.globalStandardSubMode == .livePreview ? "checkmark" : "text.alignleft")
            }
            Button {
                workspace.setActiveEditorMode(.standard)
                workspace.setActiveStandardSubMode(.rawSource)
            } label: {
                Label("editor.submode.rawSource", systemImage: workspace.globalEditorMode == .standard && workspace.globalStandardSubMode == .rawSource ? "checkmark" : "chevron.left.forwardslash.chevron.right")
            }
            Button {
                workspace.setActiveEditorMode(.standard)
                workspace.setActiveStandardSubMode(.reading)
            } label: {
                Label("editor.submode.reading", systemImage: workspace.globalEditorMode == .standard && workspace.globalStandardSubMode == .reading ? "checkmark" : "book")
            }
            Divider()
            Button {
                workspace.setActiveEditorMode(.simplified)
            } label: {
                Label("editor.mode.simplified", systemImage: workspace.globalEditorMode == .simplified ? "checkmark" : "rectangle.3.group")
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
    #endif

    private func badgeLabel(for kind: VaultFileKind) -> String {
        switch kind {
        case .canvas: return "JSON Canvas 1.0"
        case .sketch: return String(localized: "sketch.title")
        case .image: return "Image"
        case .pdf: return "PDF"
        case .audio: return "Audio"
        default: return "Document"
        }
    }

    private func iconForFileKind(_ kind: VaultFileKind) -> String {
        switch kind {
        case .canvas: return "square.on.square.dashed"
        case .sketch: return "pencil.and.outline"
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        case .audio: return "waveform"
        default: return "doc.text"
        }
    }

    private func collectAllFilePaths(from nodes: [VaultNode]) -> [String] {
        var result: [String] = []
        for node in nodes {
            if node.kind == .folder, let children = node.children {
                result.append(contentsOf: collectAllFilePaths(from: children))
            } else {
                result.append(node.relativePath)
            }
        }
        return result.sorted()
    }

    @ViewBuilder
    private func editorContent(tab: EditorTab) -> some View {
        let textBinding = Binding<String>(
            get: { workspace.activeDocument?.rawText ?? "" },
            set: { workspace.updateActiveText($0) }
        )
        let titles = workspace.vaultManager.linkIndex.entriesByPath.values.map(\.title).sorted()
        let notePaths = workspace.vaultManager.linkIndex.entriesByPath.keys.sorted()

        switch tab.document.fileKind {
        case .canvas:
            CanvasEditorView(
                rawJSON: textBinding,
                settings: workspace.settings,
                palette: palette,
                availableNotes: notePaths,
                readNoteExcerpt: { relPath in
                    let raw = workspace.vaultManager.linkIndex.rawText(for: relPath) ?? ""
                    return String(raw.prefix(400))
                },
                onOpenNote: { relPath in
                    workspace.openNote(relativePath: relPath)
                }
            )

        case .sketch:
            let imgPaths = collectAllFilePaths(from: workspace.vaultManager.rootNodes).filter {
                VaultAssetResolver.isImagePath($0)
            }
            FreehandSketchView(
                rawJSON: textBinding,
                fileTitle: tab.document.title,
                settings: workspace.settings,
                palette: palette,
                vaultRootURL: workspace.vaultManager.activeVaultURL,
                allVaultImagePaths: imgPaths,
                initialTool: workspace.preferredSketchToolByPath[tab.document.relativePath],
                onOpenFlashcards: {
                    workspace.centerMode = .flashcards
                }
            )

        case .image, .pdf, .audio:
            VaultMediaAssetTabView(
                document: tab.document,
                palette: palette,
                initialPageNumber: tab.scrollTargetLine,
                navigationHighlightToken: tab.navigationHighlightToken,
                onCreateImageOcclusion: tab.document.fileKind == .image ? { imagePath in
                    workspace.createOrOpenImageOcclusionSketch(forImageRelativePath: imagePath)
                } : nil
            )

        default:
            if workspace.isNoteLocked(document: tab.document) {
                LockedNoteView(
                    relativePath: tab.document.relativePath,
                    title: tab.document.title,
                    hint: NoteEncryptionEngine.extractHint(from: tab.document.rawText),
                    palette: palette,
                    settings: workspace.settings,
                    onUnlock: { pw in
                        try workspace.unlockNote(relativePath: tab.document.relativePath, password: pw)
                    }
                )
            } else if workspace.isShowingKanbanBoard(for: tab) {
                KanbanBoardView(
                    content: textBinding,
                    palette: palette,
                    settings: workspace.settings,
                    onOpenWikilink: { workspace.openWikilink(WikilinkReference(raw: "[[\($0)]]", target: $0)) }
                )
            } else if workspace.isOutlinerActive(for: tab.id) {
                OutlinerView(
                    content: textBinding,
                    lineRange: Binding(
                        get: { workspace.activeOutlinerRangeByTabID[tab.id] ?? 0...0 },
                        set: { workspace.activeOutlinerRangeByTabID[tab.id] = $0 }
                    ),
                    palette: palette,
                    settings: workspace.settings
                )
            } else {
                switch workspace.globalEditorMode {
                case .standard:
                    switch workspace.globalStandardSubMode {
                    case .livePreview, .rawSource:
                        StandardMarkdownTextView(
                            text: textBinding,
                            subMode: workspace.globalStandardSubMode,
                            syntax: workspace.settings.syntaxExtensions,
                            palette: palette,
                            fontSize: workspace.settings.editorFontSize,
                            lineSpacing: workspace.settings.editorLineSpacing,
                            showLineNumbersInRawMode: workspace.settings.showLineNumbersInRawMode,
                            scrollToLine: tab.scrollTargetLine,
                            navigationHighlightLine: tab.navigationHighlightLine,
                            navigationHighlightToken: tab.navigationHighlightToken,
                            noteTitlesForAutocomplete: titles,
                            onOpenWikilink: { workspace.openWikilink($0) },
                            onCursorLineChange: { line in
                                if workspace.activeCursorLineByTabID[tab.id] != line {
                                    workspace.activeCursorLineByTabID[tab.id] = line
                                }
                                #if os(iOS)
                                currentScrollAnchorLine = max(1, line + 1)
                                #endif
                            },
                            onVisibleLineChange: { line in
                                #if os(iOS)
                                currentScrollAnchorLine = max(1, line)
                                #endif
                            },
                            onCreateFlashcardFromSelection: { selectedText in
                                workspace.openCreateFlashcard(seedText: selectedText)
                            },
                            isHTMLConverterEnabled: workspace.settings.isPluginEnabled(.htmlMarkdownConverter),
                            onConvertSelection: { direction, selectedText, range in
                                workspace.convertSelectionInActiveNote(
                                    direction: direction,
                                    selectedText: selectedText,
                                    range: range
                                )
                            }
                        )
                        .id(tab.id)

                    case .reading:
                        ReadingView(
                            rawMarkdown: tab.document.rawText,
                            syntax: workspace.settings.syntaxExtensions,
                            palette: palette,
                            fontSize: workspace.settings.editorFontSize,
                            vaultRootURL: workspace.vaultManager.activeVaultURL,
                            currentNoteRelativePath: tab.document.relativePath,
                            allVaultFilePaths: workspace.vaultManager.allRelativeFilePaths(),
                            resolveWikilink: { workspace.vaultManager.linkIndex.resolveWikilink($0) },
                            scrollToLine: tab.scrollTargetLine,
                            navigationHighlightLine: tab.navigationHighlightLine,
                            navigationHighlightToken: tab.navigationHighlightToken,
                            pluginContext: workspace.makeReadingPluginContext(),
                            styleOptions: ReadingStyleOptions(settings: workspace.settings),
                            onOpenWikilink: { workspace.openWikilink($0) },
                            onToggleTaskLine: { workspace.toggleTaskCheckbox(atLine: $0) }
                        )
                        .id(tab.id)
                    }

                case .simplified:
                    SimplifiedWYSIWYGEditorView(
                        rawMarkdown: textBinding,
                        settings: workspace.settings,
                        palette: palette,
                        availableNoteTitles: titles,
                        vaultRootURL: workspace.vaultManager.activeVaultURL,
                        availableFilePaths: collectAllFilePaths(from: workspace.vaultManager.rootNodes),
                        currentNoteRelativePath: tab.document.relativePath,
                        scrollToLine: tab.scrollTargetLine,
                        navigationHighlightLine: tab.navigationHighlightLine,
                        navigationHighlightToken: tab.navigationHighlightToken,
                        pluginContext: workspace.makeReadingPluginContext(),
                        onSelectLine: { line in
                            if workspace.activeCursorLineByTabID[tab.id] != line {
                                workspace.activeCursorLineByTabID[tab.id] = line
                            }
                            #if os(iOS)
                            currentScrollAnchorLine = max(1, line)
                            #endif
                        },
                        onOpenWikilink: { workspace.openWikilink($0) },
                        onOpenTableEditor: {
                            workspace.openTableEditorForActiveCursor()
                        },
                        onOpenOutliner: {
                            workspace.toggleOutliner(for: tab.id)
                        },
                        onCreateFlashcardFromSelection: { selectedText in
                            workspace.openCreateFlashcard(seedText: selectedText)
                        },
                        onCopySyncedBlockEmbed: { line in
                            workspace.copySyncedBlockEmbed(forBlockAtLine: line)
                        },
                        readNoteExcerpt: { relPath in
                            let resolved = workspace.vaultManager.linkIndex.resolveWikilink(relPath) ?? relPath
                            return workspace.vaultManager.linkIndex.rawText(for: resolved)
                        }
                    )
                    .id(tab.id)
                }
            }
        }
    }

    @ViewBuilder
    private func externalConflictBanner(conflict: ExternalFileConflict) -> some View {
        HStack(spacing: 10) {
            Image(systemName: conflict.isDiskDeleted ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath.circle.fill")
                .foregroundStyle(Color.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(conflict.isDiskDeleted
                    ? L10n.tr("watcher.conflict.deleted")
                    : L10n.tr("watcher.conflict.modified"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryText)

                if conflict.isDiskEncrypted {
                    Text("editor.theVersionOnDisk")
                        .font(.caption2)
                        .foregroundStyle(Color.orange)
                } else if let modDate = conflict.diskModifiedAt {
                    Text(L10n.fmt("editor.diskModified", "\(modDate.formatted(date: .abbreviated, time: .shortened))"))
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryText)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button(conflict.isDiskDeleted ? L10n.tr("editor.closeTab") : L10n.tr("editor.reloadFromDisk")) {
                    workspace.resolveConflictReloadFromDisk(relativePath: conflict.relativePath)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("editor.keepMine") {
                    workspace.resolveConflictKeepLocal(relativePath: conflict.relativePath)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("editor.saveConflictCopy") {
                    workspace.resolveConflictSaveCopy(relativePath: conflict.relativePath)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.richtext")
                .font(.system(size: 42))
                .foregroundStyle(palette.accent)
            Text("empty.noNoteSelected.title")
                .font(.title2.weight(.semibold))
            #if os(iOS)
            Text("ios.empty.noNoteSelected.subtitle")
                .font(.subheadline)
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            #else
            Text("empty.noNoteSelected.subtitle")
                .font(.subheadline)
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            #endif

            HStack(spacing: 12) {
                Button {
                    workspace.createAndOpenNote()
                } label: {
                    Label("vault.newNote", systemImage: "square.and.pencil")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    workspace.isQuickSwitcherPresented = true
                } label: {
                    Label("nav.quickSwitcher", systemImage: "magnifyingglass")
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            palette.editorBackground.ignoresSafeArea()
        }
    }
}
