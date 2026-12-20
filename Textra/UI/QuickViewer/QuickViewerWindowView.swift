//
//  QuickViewerWindowView.swift
//  Textra
//
//  Standalone Quick Viewer & quick-edit UI for external .md, .markdown, .canvas,
//  and .textrasketch files opened via Finder ("Open With Textra"), Dock, or ⇧⌘O.
//

#if os(macOS)
import SwiftUI
import AppKit

/// Root SwiftUI view hosted inside each standalone Quick Viewer NSWindow.
public struct QuickViewerWindowView: View {
    @Bindable public var docState: QuickViewerDocumentState
    @Environment(\.colorScheme) private var colorScheme

    public init(docState: QuickViewerDocumentState) {
        self.docState = docState
    }

    private var palette: TextraThemePalette {
        TextraThemePalette.palette(
            for: docState.settings.themePreset,
            accentPreference: docState.settings.accentColorPreference,
            colorScheme: colorScheme
        )
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if let conflict = docState.externalConflict {
                externalConflictBanner(conflict: conflict)
                Divider()
            }

            if let err = docState.lastErrorMessage {
                errorBanner(message: err)
                Divider()
            }

            HStack(spacing: 0) {
                editorSurface
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if docState.isRightInspectorVisible
                    && docState.fileKind == .markdown
                    && !docState.isLocked {
                    Divider()
                    inspectorSidebar
                        .frame(width: 260)
                        .background(palette.sidebarBackground)
                }
            }
        }
        .background(palette.editorBackground)
        .preferredColorScheme(docState.settings.themePreset.preferredColorScheme)
        .environment(\.openURL, OpenURLAction { url in
            docState.handleExternalOpenURL(url)
        })
        .alert(
            L10n.tr("quickViewer.openLinkedFileTitle"),
            isPresented: Binding(
                get: { docState.pendingLinkNavigation != nil },
                set: { if !$0 { docState.pendingLinkNavigation = nil } }
            )
        ) {
            Button("quickViewer.openInNewWindow") {
                docState.confirmOpenPendingLink(inNewWindow: true)
            }
            Button("quickViewer.replaceCurrentWindow") {
                docState.confirmOpenPendingLink(inNewWindow: false)
            }
            Button("common.cancel", role: .cancel) {
                docState.pendingLinkNavigation = nil
            }
        } message: {
            if let pending = docState.pendingLinkNavigation {
                Text(verbatim: L10n.fmt("quickViewer.openLinkedFileMessage", pending.displayName))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let status = docState.statusBannerMessage {
                Text(verbatim: status)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.cardBackground.opacity(0.96), in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(palette.border, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    .padding(14)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .sheet(isPresented: $docState.isExportSheetPresented) {
            ExportPrintSheetView(
                docTitle: docState.title,
                options: $docState.exportOptions,
                palette: palette,
                preferredHostWindow: docState.hostWindow,
                renderHTML: { options in
                    docState.renderedExportHTML(palette: palette, options: options)
                },
                onStatusBanner: { msg in
                    docState.showStatusBanner(msg)
                },
                onError: { err in
                    docState.lastErrorMessage = err
                }
            )
        }
        .sheet(isPresented: $docState.isVoiceRecorderPresented) {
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
        .sheet(isPresented: $docState.isTableEditorPresented) {
            AdvancedTableEditorView(
                initialTable: docState.currentEditableTable(),
                palette: palette,
                onApply: { edited in
                    docState.applyEditedTable(edited)
                }
            )
        }
        .sheet(isPresented: $docState.isFirstTimeEncryptionNoticePresented) {
            FirstTimeEncryptionNoticeSheetView(
                noteTitle: docState.title,
                palette: palette,
                onOK: {
                    docState.confirmFirstTimeEncryptionNotice(dontShowAgain: false)
                },
                onOKDontShowAgain: {
                    docState.confirmFirstTimeEncryptionNotice(dontShowAgain: true)
                },
                onCancel: {
                    docState.isFirstTimeEncryptionNoticePresented = false
                }
            )
        }
        .sheet(isPresented: $docState.isEncryptSheetPresented) {
            EncryptNoteSheetView(
                relativePath: docState.fileURL.lastPathComponent,
                palette: palette,
                onEncrypt: { password, hint, _ in
                    try docState.encryptNote(password: password, hint: hint)
                    docState.isEncryptSheetPresented = false
                },
                onCancel: {
                    docState.isEncryptSheetPresented = false
                }
            )
        }
        .sheet(isPresented: $docState.isChangePasswordSheetPresented) {
            ChangeNotePasswordSheetView(
                relativePath: docState.fileURL.lastPathComponent,
                existingHint: nil,
                palette: palette,
                onChangePassword: { currentPW, newPW, newHint in
                    try docState.changeNotePassword(
                        currentPassword: currentPW,
                        newPassword: newPW,
                        newHint: newHint
                    )
                    docState.isChangePasswordSheetPresented = false
                },
                onCancel: {
                    docState.isChangePasswordSheetPresented = false
                }
            )
        }
        .sheet(isPresented: $docState.isDecryptSheetPresented) {
            DecryptNoteSheetView(
                relativePath: docState.fileURL.lastPathComponent,
                palette: palette,
                onDecrypt: { password in
                    try docState.decryptNotePermanently(password: password)
                    docState.isDecryptSheetPresented = false
                },
                onCancel: {
                    docState.isDecryptSheetPresented = false
                }
            )
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                if docState.isEncrypted && !docState.isLocked {
                    Button {
                        docState.lockNote()
                    } label: {
                        Image(systemName: "lock.open.fill")
                            .foregroundStyle(Color.green)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("editor.lockEncryptedNote")
                } else {
                    Image(systemName: docState.isEncrypted ? "lock.fill" : iconForFileKind(docState.fileKind))
                        .foregroundStyle(docState.isEncrypted ? Color.orange : palette.secondaryText)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(verbatim: docState.fileURL.lastPathComponent)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if docState.isDirty && !docState.isLocked {
                            Circle()
                                .fill(palette.accent)
                                .frame(width: 6, height: 6)
                        }
                    }

                    Text(verbatim: docState.fileURL.deletingLastPathComponent().lastPathComponent)
                        .font(.system(size: 10))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(minWidth: 0, alignment: .leading)
            .layoutPriority(-1)

            Spacer(minLength: 6)

            if docState.fileKind == .markdown {
                if docState.isLocked {
                    Label("editor.encryptedLocked", systemImage: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.orange)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                } else {
                    markdownToolsBar
                        .frame(minWidth: 0)
                }
            } else {
                Text(badgeLabel(for: docState.fileKind))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .textraCapsuleSurface(
                        settings: docState.settings,
                        tint: palette.accent.opacity(0.22),
                        interactive: false
                    )
            }

            vaultActionButton
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.7))
    }

    private var markdownToolsBar: some View {
        let showingKanban = docState.isShowingKanbanBoard
        let showingOutliner = docState.isOutlinerActive

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                if docState.isEncrypted {
                    Menu {
                        Button("editor.lockNow") {
                            docState.lockNote()
                        }
                        Button("editor.changePassword") {
                            docState.isChangePasswordSheetPresented = true
                        }
                        Button("editor.removeEncryption", role: .destructive) {
                            docState.isDecryptSheetPresented = true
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
                        docState.beginEncryptNote()
                    } label: {
                        Label("editor.lockNoteWithPassword", systemImage: "lock")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)
                    .help("editor.lockNoteWithPassword2")
                }

                if docState.isKanbanDocument {
                    Button {
                        docState.toggleKanbanSource()
                    } label: {
                        Label(
                            showingKanban ? L10n.tr("editor.markdown") : L10n.tr("editor.board"),
                            systemImage: showingKanban ? "doc.plaintext" : "rectangle.split.3x1"
                        )
                        .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .tint(showingKanban ? palette.accent : nil)
                    .help("editor.toggleKanbanBoardMarkdown")
                }

                if docState.settings.isPluginEnabled(.outlinerTablesQuickAdd) && !showingKanban {
                    Button {
                        docState.toggleOutliner()
                    } label: {
                        Label("plugins.outliner.title", systemImage: "list.bullet.indent")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)
                    .tint(showingOutliner ? palette.accent : nil)
                    .help("editor.toggleOutlinerView")

                    Button {
                        docState.openTableEditor()
                    } label: {
                        Label("plugins.tables.title", systemImage: "tablecells.badge.ellipsis")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)
                    .tint(docState.isTableEditorPresented ? palette.accent : nil)
                    .help("editor.openAdvancedTableEditor")
                }

                if docState.settings.isPluginEnabled(.linter) && !showingKanban {
                    Button {
                        docState.lintDocument()
                    } label: {
                        Label("editor.formatLintNote", systemImage: "wand.and.stars")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)
                    .help("editor.formatLintNoteF")
                }

                if !showingKanban && !showingOutliner {
                    TextraSegmentedControl(
                        selection: Binding(
                            get: { docState.editorMode },
                            set: { docState.setEditorMode($0) }
                        ),
                        segments: [
                            .init(.standard) { Text("editor.mode.standard") },
                            .init(.simplified) { Text("editor.mode.simplified") }
                        ],
                        palette: palette,
                        settings: docState.settings,
                        animated: false
                    )

                    if docState.editorMode == .standard {
                        TextraSegmentedControl(
                            selection: Binding(
                                get: { docState.standardSubMode },
                                set: { docState.setStandardSubMode($0) }
                            ),
                            segments: [
                                .init(.livePreview) { Text("editor.submode.livePreview") },
                                .init(.rawSource) { Text("editor.submode.rawSource") },
                                .init(.reading) { Text("editor.submode.reading") }
                            ],
                            palette: palette,
                            settings: docState.settings,
                            animated: false
                        )
                    }
                }

                Button {
                    docState.toggleSplitPreview()
                } label: {
                    Label(
                        "editor.preview.split",
                        systemImage: docState.isSplitPreviewEnabled ? "rectangle.split.2x1.fill" : "rectangle.split.2x1"
                    )
                    .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .tint(docState.isSplitPreviewEnabled ? palette.accent : nil)
                .disabled(!docState.canShowSplitPreview)
                .help("editor.preview.split")

                if docState.settings.isPluginEnabled(.voiceNotes) {
                    Button {
                        docState.openVoiceRecorder()
                    } label: {
                        Label("editor.voiceNoteDictate", systemImage: "mic")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)
                    .help("editor.recordVoiceNoteOr")
                }

                Button {
                    docState.openExportSheet()
                } label: {
                    Label("editor.exportPrint", systemImage: "square.and.arrow.up")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .help("editor.exportNoteAsPDF")

                Button {
                    docState.isRightInspectorVisible.toggle()
                } label: {
                    Label("quickViewer.toggleInspector", systemImage: "sidebar.right")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .tint(docState.isRightInspectorVisible ? palette.accent : nil)
                .help("quickViewer.toggleInspector")
            }
            .padding(.horizontal, 12)
        }
        .textraHorizontalEdgeFade(fadeWidth: 12)
    }

    @ViewBuilder
    private var vaultActionButton: some View {
        switch docState.vaultMembership {
        case .outsideVault:
            Button {
                docState.isAddToVaultPopoverPresented = true
            } label: {
                Label("quickViewer.addToVault", systemImage: "tray.and.arrow.down")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .popover(isPresented: $docState.isAddToVaultPopoverPresented, arrowEdge: .bottom) {
                AddToVaultPopoverView(docState: docState, palette: palette)
            }

        case .insideActiveVault, .insideOtherSavedVault:
            Button {
                docState.openInVault()
            } label: {
                Label("quickViewer.openInVault", systemImage: "arrow.up.forward.app")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
        }
    }

    // MARK: - Banners

    @ViewBuilder
    private func externalConflictBanner(conflict: ExternalFileConflict) -> some View {
        HStack(spacing: 10) {
            Image(systemName: conflict.isDiskDeleted ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath.circle.fill")
                .foregroundStyle(Color.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(conflict.isDiskDeleted ? "watcher.conflict.deleted" : "watcher.conflict.modified")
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
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
            Text(verbatim: message)
                .font(.caption)
                .foregroundStyle(palette.primaryText)
                .lineLimit(2)
            Spacer()
            Button("common.dismiss") {
                docState.lastErrorMessage = nil
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.red.opacity(0.10))
    }

    // MARK: - Editor Surface

    @ViewBuilder
    private var editorSurface: some View {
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
                    lineRange: $docState.outlinerLineRange,
                    palette: palette,
                    settings: docState.settings
                )
            } else if docState.isSplitPreviewEnabled && docState.canShowSplitPreview {
                HSplitView {
                    markdownMainEditor(textBinding: textBinding)
                        .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                    readingPreviewView
                        .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                markdownMainEditor(textBinding: textBinding)
            }
        }
    }

    @ViewBuilder
    private func markdownMainEditor(textBinding: Binding<String>) -> some View {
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
                readingPreviewView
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
                pluginContext: makeStandalonePluginContext(),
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

    private var readingPreviewView: some View {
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
            pluginContext: makeStandalonePluginContext(),
            styleOptions: ReadingStyleOptions(settings: docState.settings),
            onOpenWikilink: { docState.openWikilink($0) },
            onToggleTaskLine: { docState.toggleTaskCheckbox(atLine: $0) }
        )
    }

    private func makeStandalonePluginContext() -> ReadingPluginContext {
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

    // MARK: - Right Inspector (Outline + YAML Properties + Stats)

    private var inspectorSidebar: some View {
        let parsed = MarkdownParser.parseCached(docState.rawText, syntax: docState.settings.syntaxExtensions)
        let wordCount = docState.rawText.split { $0.isWhitespace || $0.isNewline }.count
        let charCount = docState.rawText.count
        let readingMinutes = max(1, Int(ceil(Double(wordCount) / 200.0)))
        let formattedSize = ByteCountFormatter.string(fromByteCount: docState.diskFileSizeBytes, countStyle: .file)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("quickViewer.documentInfo")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)

                    HStack {
                        Text("quickViewer.words")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                        Spacer()
                        Text(verbatim: "\(wordCount)")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(palette.primaryText)
                    }
                    HStack {
                        Text("quickViewer.characters")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                        Spacer()
                        Text(verbatim: "\(charCount)")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(palette.primaryText)
                    }
                    HStack {
                        Text("quickViewer.readingTime")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                        Spacer()
                        Text(verbatim: "\(readingMinutes) min")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(palette.primaryText)
                    }
                    HStack {
                        Text("quickViewer.fileSize")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                        Spacer()
                        Text(verbatim: formattedSize)
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(palette.primaryText)
                    }
                }
                .padding(10)
                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("sidebar.outline")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)

                    if parsed.headings.isEmpty {
                        Text("quickViewer.noHeadings")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    } else {
                        ForEach(parsed.headings) { heading in
                            Button {
                                docState.jumpToLine(heading.lineNumber)
                            } label: {
                                HStack(spacing: 6) {
                                    Text(verbatim: heading.title)
                                        .font(.caption)
                                        .foregroundStyle(palette.primaryText)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.leading, CGFloat(max(0, heading.level - 1)) * 10)
                                .padding(.vertical, 3)
                                .padding(.horizontal, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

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
            .padding(12)
        }
    }

    // MARK: - Helpers

    private func badgeLabel(for kind: VaultFileKind) -> String {
        switch kind {
        case .canvas: return "JSON Canvas 1.0"
        case .sketch: return String(localized: "sketch.title")
        default: return String(localized: "quickViewer.badge")
        }
    }

    private func iconForFileKind(_ kind: VaultFileKind) -> String {
        switch kind {
        case .canvas: return "square.on.square.dashed"
        case .sketch: return "pencil.and.outline"
        default: return "doc.text"
        }
    }
}

/// Compact popover allowing the user to copy or move an external file into any subfolder of the active Vault.
private struct AddToVaultPopoverView: View {
    @Bindable var docState: QuickViewerDocumentState
    let palette: TextraThemePalette
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSubfolder: String = ""
    @State private var transferMode: QuickViewerVaultTransferMode = .copy
    @State private var filename: String = ""
    @State private var openInVaultAfterAdding: Bool = true

    var body: some View {
        let vaultManager = docState.workspace.vaultManager

        VStack(alignment: .leading, spacing: 12) {
            Text("quickViewer.addToVaultTitle")
                .font(.headline)

            if let activeVault = vaultManager.activeVault {
                let subfolders = QuickViewerVaultImporter.collectSubfolders(from: vaultManager.rootNodes)

                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(palette.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("quickViewer.activeVault")
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryText)
                        Text(verbatim: activeVault.name)
                            .font(.caption.weight(.semibold))
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 4) {
                    Text("quickViewer.destinationFolder")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)

                    Picker("quickViewer.destinationFolder", selection: $selectedSubfolder) {
                        ForEach(subfolders, id: \.self) { folder in
                            if folder.isEmpty {
                                Text("quickViewer.vaultRoot").tag("")
                            } else {
                                Text(verbatim: folder).tag(folder)
                            }
                        }
                    }
                    .labelsHidden()
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("quickViewer.transferAction")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)

                    Picker("quickViewer.transferAction", selection: $transferMode) {
                        Text("quickViewer.copyToVault").tag(QuickViewerVaultTransferMode.copy)
                        Text("quickViewer.moveToVault").tag(QuickViewerVaultTransferMode.move)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("quickViewer.fileName")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)

                    TextField("quickViewer.fileName", text: $filename)
                        .textFieldStyle(.roundedBorder)
                }

                Toggle("quickViewer.openInVaultAfterAdding", isOn: $openInVaultAfterAdding)
                    .toggleStyle(.checkbox)
                    .font(.caption)

                HStack {
                    Button("common.cancel", role: .cancel) {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)

                    Spacer()

                    Button("quickViewer.addToVault") {
                        docState.addToActiveVault(
                            subfolder: selectedSubfolder,
                            mode: transferMode,
                            filename: filename,
                            openInVaultAfterAdding: openInVaultAfterAdding
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(filename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            } else {
                Text("quickViewer.noActiveVault")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button("common.cancel", role: .cancel) {
                        dismiss()
                    }
                    Spacer()
                    Button("menu.openWorkspace") {
                        dismiss()
                        docState.onRequestOpenMainWorkspace?()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(16)
        .frame(width: 330)
        .onAppear {
            if filename.isEmpty {
                filename = docState.fileURL.lastPathComponent
            }
        }
    }
}
#endif