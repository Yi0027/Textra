//
//  SimplifiedWYSIWYGEditorView.swift
//  Textra
//
//  True syntax-free WYSIWYG block & inline editor for Simplified Mode.
//  Supports document-level Undo/Redo (Cmd+Z / Cmd+Shift+Z), nested lists with Tab/Shift+Tab,
//  inline & block LaTeX, Mermaid/Dataview/Tasks live previews, GFM tables with alignment
//  & formulas, full nested container blocks, Cmd+Click links, token re-editing, and note typography.
//

import SwiftUI

/// Pure syntax-free WYSIWYG editor backed directly by MarkdownAST + MarkdownSerializer.
public struct SimplifiedWYSIWYGEditorView: View {
    @Binding public var rawMarkdown: String
    public let settings: AppSettings
    public let palette: TextraThemePalette
    public let availableNoteTitles: [String]
    public let vaultRootURL: URL?
    public let availableFilePaths: [String]
    public let currentNoteRelativePath: String?
    public let scrollToLine: Int?
    public let navigationHighlightLine: Int?
    public let navigationHighlightToken: UUID?
    public let pluginContext: ReadingPluginContext?
    public let onSelectLine: ((Int) -> Void)?
    public let onOpenWikilink: ((WikilinkReference) -> Void)?
    public let onOpenTableEditor: (() -> Void)?
    public let onOpenOutliner: (() -> Void)?
    public let onCreateFlashcardFromSelection: ((String) -> Void)?
    public let onCopySyncedBlockEmbed: ((Int) -> Void)?
    public let readNoteExcerpt: ((String) -> String?)?

    @State private var document: MarkdownDocument = MarkdownDocument()
    @State private var editorController = RichInlineEditorController()
    @State private var lastSerializedMarkdown: String = ""

    @State private var undoStack: [MarkdownDocument] = []
    @State private var redoStack: [MarkdownDocument] = []
    @State private var undoMonitor: Any?

    @State private var selectedBlockID: UUID?
    @State private var slashMenuBlockID: UUID?
    @State private var isBottomSlashMenuPresented = false
    @State private var nestedSlashHandler: ((MarkdownBlock) -> Void)?
    @State private var slashSearch = ""

    @State private var editingTokenTarget: EditableInlineToken?
    @State private var isWikilinkPickerPresented = false
    @State private var isExternalLinkPopoverPresented = false
    @State private var extLinkLabel = ""
    @State private var extLinkURL = "https://"

    @State private var isBadgePopoverPresented = false
    @State private var badgeColor = "green"
    @State private var badgeLabel = "Ready"

    @State private var isMathPopoverPresented = false
    @State private var inlineMathInput = ""

    @State private var isTagPopoverPresented = false
    @State private var tagInput = ""

    @State private var footnoteFieldIDs: [String: UUID] = [:]
    @State private var highlightedBlockID: UUID?
    @State private var lastHandledNavToken: UUID?
    @State private var lastScrolledLine: Int?
    @State private var pendingJumpFootnoteID: String?

    public init(
        rawMarkdown: Binding<String>,
        settings: AppSettings,
        palette: TextraThemePalette,
        availableNoteTitles: [String],
        vaultRootURL: URL? = nil,
        availableFilePaths: [String] = [],
        currentNoteRelativePath: String? = nil,
        scrollToLine: Int? = nil,
        navigationHighlightLine: Int? = nil,
        navigationHighlightToken: UUID? = nil,
        pluginContext: ReadingPluginContext? = nil,
        onSelectLine: ((Int) -> Void)? = nil,
        onOpenWikilink: ((WikilinkReference) -> Void)? = nil,
        onOpenTableEditor: (() -> Void)? = nil,
        onOpenOutliner: (() -> Void)? = nil,
        onCreateFlashcardFromSelection: ((String) -> Void)? = nil,
        onCopySyncedBlockEmbed: ((Int) -> Void)? = nil,
        readNoteExcerpt: ((String) -> String?)? = nil
    ) {
        self._rawMarkdown = rawMarkdown
        self.settings = settings
        self.palette = palette
        self.availableNoteTitles = availableNoteTitles
        self.vaultRootURL = vaultRootURL
        self.availableFilePaths = availableFilePaths
        self.currentNoteRelativePath = currentNoteRelativePath
        self.scrollToLine = scrollToLine
        self.navigationHighlightLine = navigationHighlightLine
        self.navigationHighlightToken = navigationHighlightToken
        self.pluginContext = pluginContext
        self.onSelectLine = onSelectLine
        self.onOpenWikilink = onOpenWikilink
        self.onOpenTableEditor = onOpenTableEditor
        self.onOpenOutliner = onOpenOutliner
        self.onCreateFlashcardFromSelection = onCreateFlashcardFromSelection
        self.onCopySyncedBlockEmbed = onCopySyncedBlockEmbed
        self.readNoteExcerpt = readNoteExcerpt
    }

    public var body: some View {
        VStack(spacing: 0) {
            formattingToolbar
                #if os(iOS)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                #else
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                #endif

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if document.blocks.isEmpty {
                            emptyCanvasPlaceholder
                        } else {
                            ForEach(Array(document.blocks.enumerated()), id: \.element.id) { index, block in
                                wysiwygBlockRow(block: block, index: index)
                                    .id(block.id)
                            }
                        }

                        if !document.footnotes.isEmpty {
                            footnotesEditorSection
                        }

                        HStack(spacing: 10) {
                            Button {
                                recordUndoSnapshot()
                                let newPara = MarkdownBlock.paragraph(inlines: [.text("")], lineNumber: document.blocks.count + 1)
                                appendBlock(newPara)
                                editorController.focus(blockID: newPara.id, atEnd: false)
                            } label: {
                                Label("wysiwyg.addParagraph", systemImage: "plus.circle")
                                    .font(.subheadline)
                                    .foregroundStyle(palette.primaryText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(palette.border, lineWidth: 0.75)
                                    )
                            }
                            .buttonStyle(.plain)

                            Button {
                                slashMenuBlockID = nil
                                nestedSlashHandler = nil
                                isBottomSlashMenuPresented.toggle()
                            } label: {
                                #if os(iOS)
                                Label("wysiwyg.insertBlock", systemImage: "plus.square.on.square")
                                    .font(.subheadline)
                                    .foregroundStyle(palette.primaryText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(palette.border, lineWidth: 0.75)
                                    )
                                #else
                                Label("wysiwyg.insertBlock", systemImage: "command")
                                    .font(.subheadline)
                                #endif
                            }
                            #if os(iOS)
                            .buttonStyle(.plain)
                            #else
                            .buttonStyle(.bordered)
                            #endif
                            .popover(isPresented: $isBottomSlashMenuPresented, arrowEdge: .bottom) {
                                slashMenuPopover
                            }
                        }
                        .padding(.top, 8)
                    }
                    #if os(iOS)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 104)
                    #else
                    .padding(.horizontal, 28)
                    .padding(.vertical, 22)
                    #endif
                    .frame(maxWidth: settings.editorMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .background(palette.editorBackground)
                .onAppear {
                    triggerNavigationHighlightIfNeeded(proxy: proxy)
                    scrollToTargetLineIfNeeded(proxy: proxy)
                }
                .onChange(of: navigationHighlightToken) { _, _ in
                    triggerNavigationHighlightIfNeeded(proxy: proxy)
                }
                .onChange(of: scrollToLine) { _, _ in
                    scrollToTargetLineIfNeeded(proxy: proxy)
                }
                .onChange(of: pendingJumpFootnoteID) { _, fnID in
                    guard let fnID else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo("footnote-\(fnID)", anchor: .center)
                    }
                    pendingJumpFootnoteID = nil
                }
            }
        }
        .onAppear {
            editorController.onCreateFlashcardFromSelection = onCreateFlashcardFromSelection
            editorController.allowsUnderlineTags = settings.syntaxExtensions.allowsUnderlineTags
            reloadFromRaw()
            installUndoMonitor()
        }
        .onChange(of: settings.syntaxExtensions.allowsUnderlineTags) { _, allowed in
            editorController.allowsUnderlineTags = allowed
        }
        .onDisappear {
            removeUndoMonitor()
        }
        .onChange(of: rawMarkdown) { _, newValue in
            if newValue != lastSerializedMarkdown {
                document = MarkdownParser.parse(newValue, syntax: settings.syntaxExtensions)
                lastSerializedMarkdown = newValue
                undoStack.removeAll()
                redoStack.removeAll()
            }
        }
        .popover(isPresented: $isWikilinkPickerPresented) {
            wikilinkPickerPopover
        }
    }

    // MARK: - Formatting Toolbar

    private var formattingToolbar: some View {
        let fmt = editorController.currentFormat

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Menu {
                    Button("wysiwyg.paragraph") { convertSelectedBlockTo(.paragraph) }
                    Divider()
                    ForEach(1...6, id: \.self) { level in
                        Button("Heading \(level)") { convertSelectedBlockTo(.heading(level)) }
                    }
                    Divider()
                    Button("wysiwyg.quote") { convertSelectedBlockTo(.blockquote) }
                    Button("wysiwyg.bulletList") { convertSelectedBlockTo(.bulletList) }
                    Button("wysiwyg.numberedList") { convertSelectedBlockTo(.orderedList) }
                    Button("wysiwyg.checklist") { convertSelectedBlockTo(.taskList) }
                } label: {
                    Label("wysiwyg.blockStyle", systemImage: "textformat.size")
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
                .textraBorderlessMenuStyle()
                .buttonStyle(.plain)

                #if os(macOS)
                Divider().frame(height: 18)

                // Idempotent toggle formatting controls (never stack markers twice).
                toggleToolbarButton(icon: "bold", isActive: fmt.isBold, help: "Bold (Cmd+B)") {
                    editorController.toggleBold()
                }
                toggleToolbarButton(icon: "italic", isActive: fmt.isItalic, help: "Italic (Cmd+I)") {
                    editorController.toggleItalic()
                }
                if settings.syntaxExtensions.allowsUnderlineTags {
                    toggleToolbarButton(icon: "underline", isActive: fmt.isUnderline, help: "Underline (Cmd+U)") {
                        editorController.toggleUnderline()
                    }
                }
                toggleToolbarButton(icon: "strikethrough", isActive: fmt.isStrikethrough, help: "Strikethrough (Cmd+Shift+X)") {
                    editorController.toggleStrikethrough()
                }
                toggleToolbarButton(icon: "chevron.left.forwardslash.chevron.right", isActive: fmt.isInlineCode, help: "Inline Code (Cmd+E)") {
                    editorController.toggleInlineCode()
                }

                if settings.syntaxExtensions.allowsColoredHighlights {
                    Menu {
                        if fmt.highlightColor != nil {
                            Button("wysiwyg.removeHighlight") {
                                editorController.setHighlight(color: nil)
                            }
                            Divider()
                        }
                        ForEach(["yellow", "green", "blue", "pink", "orange", "purple", "red", "teal"], id: \.self) { color in
                            Button {
                                editorController.setHighlight(color: color)
                            } label: {
                                HStack {
                                    Text(color.capitalized)
                                    if fmt.highlightColor == color {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        TextraToolbarIconLabel(
                            systemName: "highlighter",
                            isActive: fmt.highlightColor != nil,
                            palette: palette
                        )
                    }
                    .textraBorderlessMenuStyle()
                    .buttonStyle(.plain)
                    .help("wysiwyg.highlightText")
                }
                #endif

                if settings.syntaxExtensions.allowsSuperSubScript {
                    toggleToolbarButton(icon: "textformat.superscript", isActive: fmt.isSuperscript, help: "Superscript") {
                        editorController.toggleSuperscript()
                    }
                    toggleToolbarButton(icon: "textformat.subscript", isActive: fmt.isSubscript, help: "Subscript") {
                        editorController.toggleSubscript()
                    }
                }

                if settings.syntaxExtensions.allowsKeyboardTags {
                    toggleToolbarButton(icon: "keyboard", isActive: fmt.isKeyboard, help: "Keyboard Keycap") {
                        editorController.toggleKeyboard()
                    }
                }

                #if os(macOS) || os(iOS)
                Divider().frame(height: 18)
                #endif

                toolbarButton(icon: "link", help: "Insert Note Link") {
                    editingTokenTarget = nil
                    isWikilinkPickerPresented = true
                }

                toolbarButton(icon: "globe", help: "Insert Web Link") {
                    editingTokenTarget = nil
                    extLinkLabel = ""
                    extLinkURL = "https://"
                    isExternalLinkPopoverPresented = true
                }
                .popover(isPresented: $isExternalLinkPopoverPresented) {
                    externalLinkPopover
                }

                if settings.syntaxExtensions.allowsInteractiveWidgets {
                    toolbarButton(icon: "tag.square", help: "Insert Status Badge") {
                        editingTokenTarget = nil
                        badgeColor = "green"
                        badgeLabel = "Ready"
                        isBadgePopoverPresented = true
                    }
                    .popover(isPresented: $isBadgePopoverPresented) {
                        badgePopover
                    }
                }

                toolbarButton(icon: "x.squareroot", help: "Insert Inline Math Formula") {
                    editingTokenTarget = nil
                    inlineMathInput = "x^2 + y^2 = r^2"
                    isMathPopoverPresented = true
                }
                .popover(isPresented: $isMathPopoverPresented) {
                    inlineMathPopover
                }

                toolbarButton(icon: "number", help: "Insert #Tag") {
                    editingTokenTarget = nil
                    tagInput = ""
                    isTagPopoverPresented = true
                }
                .popover(isPresented: $isTagPopoverPresented) {
                    tagPopover
                }

                toolbarButton(icon: "text.append", help: "Insert Footnote Citation") {
                    insertNewFootnote()
                }

                Divider().frame(height: 18)

                Menu {
                    insertBlockMenuItems(fromSlashMenu: false)
                } label: {
                    Label("wysiwyg.insertBlock2", systemImage: "plus.square.on.square")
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
                .textraBorderlessMenuStyle()
                .buttonStyle(.plain)

                #if os(macOS)
                Divider().frame(height: 18)

                Button {
                    performDocumentUndo()
                } label: {
                    TextraToolbarIconLabel(
                        systemName: "arrow.uturn.backward",
                        isActive: false,
                        palette: palette
                    )
                    .opacity(undoStack.isEmpty ? 0.45 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(undoStack.isEmpty)
                .help("wysiwyg.undoBlockChangeCmd")

                Button {
                    performDocumentRedo()
                } label: {
                    TextraToolbarIconLabel(
                        systemName: "arrow.uturn.forward",
                        isActive: false,
                        palette: palette
                    )
                    .opacity(redoStack.isEmpty ? 0.45 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(redoStack.isEmpty)
                .help("wysiwyg.redoBlockChangeCmd")
                #endif
            }
            .padding(.horizontal, 12)
        }
        .textraHorizontalEdgeFade()
    }

    private func toggleToolbarButton(icon: String, isActive: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TextraToolbarIconLabel(
                systemName: icon,
                isActive: isActive,
                palette: palette
            )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func toolbarButton(icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TextraToolbarIconLabel(
                systemName: icon,
                isActive: false,
                palette: palette
            )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Block Row Wrapper

    @ViewBuilder
    private func wysiwygBlockRow(block: MarkdownBlock, index: Int) -> some View {
        let isSelected = selectedBlockID == block.id
        let isNavHighlighted = highlightedBlockID == block.id

        HStack(alignment: .top, spacing: 8) {
            Menu {
                if index > 0 {
                    Button("wysiwyg.moveUp") {
                        recordUndoSnapshot()
                        moveBlock(at: index, offset: -1)
                    }
                }
                if index < document.blocks.count - 1 {
                    Button("wysiwyg.moveDown") {
                        recordUndoSnapshot()
                        moveBlock(at: index, offset: 1)
                    }
                }
                Button("wysiwyg.insertParagraphBelow") {
                    recordUndoSnapshot()
                    let next = MarkdownBlock.paragraph(inlines: [.text("")], lineNumber: block.lineNumber + 1)
                    insertBlock(next, after: index)
                    editorController.focus(blockID: next.id, atEnd: false)
                }
                if let onCopySyncedBlockEmbed {
                    Button {
                        onCopySyncedBlockEmbed(resolvedLineNumber(for: index))
                    } label: {
                        Label("menu.copySyncedBlockEmbed", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                Divider()
                Button("wysiwyg.deleteBlock", role: .destructive) {
                    recordUndoSnapshot()
                    removeBlock(at: index)
                }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.caption)
                    .foregroundStyle(isSelected ? palette.accent : palette.secondaryText.opacity(0.5))
                    .frame(width: 18, height: 24)
            }
            .textraBorderlessMenuStyle()

            blockEditorContent(
                block: block,
                binding: Binding(
                    get: {
                        document.blocks.indices.contains(index) ? document.blocks[index] : block
                    },
                    set: { newBlock in
                        guard document.blocks.indices.contains(index) else { return }
                        document.blocks[index] = newBlock
                        syncToMarkdown()
                    }
                ),
                topLevelIndex: index
            )
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isNavHighlighted
                    ? palette.accent.opacity(0.20)
                    : (isSelected ? palette.accent.opacity(0.06) : Color.clear),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        isNavHighlighted
                            ? palette.accent.opacity(0.45)
                            : (isSelected ? palette.accent.opacity(0.35) : Color.clear),
                        lineWidth: 1
                    )
            )
            .animation(.easeInOut(duration: 0.25), value: isNavHighlighted)
            .contentShape(Rectangle())
            .simultaneousGesture(
                TapGesture().onEnded {
                    selectedBlockID = block.id
                    onSelectLine?(resolvedLineNumber(for: index))
                }
            )
        }
        .popover(
            isPresented: Binding(
                get: { slashMenuBlockID == block.id },
                set: {
                    if !$0 {
                        slashMenuBlockID = nil
                        nestedSlashHandler = nil
                    }
                }
            ),
            arrowEdge: .bottom
        ) {
            slashMenuPopover
        }
    }

    // MARK: - Complete Visual Block Editors

    @ViewBuilder
    private func blockEditorContent(
        block: MarkdownBlock,
        binding: Binding<MarkdownBlock>,
        topLevelIndex: Int?,
        onNestedSlashInsert: ((MarkdownBlock) -> Void)? = nil
    ) -> some View {
        switch block {
        case .heading(let id, let level, let inlines, let line):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Menu("H\(level)") {
                    ForEach(1...6, id: \.self) { lvl in
                        Button("Heading \(lvl)") {
                            recordUndoSnapshot()
                            binding.wrappedValue = .heading(id: id, level: lvl, inlines: inlines, lineNumber: line)
                        }
                    }
                    Divider()
                    Button("wysiwyg.convertToParagraph") {
                        recordUndoSnapshot()
                        binding.wrappedValue = .paragraph(id: id, inlines: inlines, lineNumber: line)
                        editorController.focus(blockID: id, atEnd: true)
                    }
                }
                .textraBorderlessMenuStyle()
                .font(.caption2.monospacedDigit().weight(.bold))
                .foregroundStyle(palette.accent)
                .fixedSize()

                RichInlineTextEditor(
                    blockID: id,
                    inlines: Binding(
                        get: {
                            if case .heading(_, _, let cur, _) = binding.wrappedValue { return cur }
                            return inlines
                        },
                        set: { newInlines in
                            binding.wrappedValue = .heading(id: id, level: level, inlines: newInlines, lineNumber: line)
                        }
                    ),
                    placeholder: "Heading \(level)",
                    baseNSFont: headingNSFont(level: level),
                    palette: palette,
                    controller: editorController,
                    lineSpacing: CGFloat(settings.editorLineSpacing),
                    allowNewlines: false,
                    onSubmitLine: {
                        if let idx = topLevelIndex {
                            recordUndoSnapshot()
                            let next = MarkdownBlock.paragraph(inlines: [.text("")], lineNumber: line + 1)
                            insertBlock(next, after: idx)
                            editorController.focus(blockID: next.id, atEnd: false)
                        }
                    },
                    onDeleteAtStart: {
                        recordUndoSnapshot()
                        let currentText = MarkdownInline.plainText(from: inlines).trimmingCharacters(in: .whitespacesAndNewlines)
                        if currentText.isEmpty, let idx = topLevelIndex, idx > 0 {
                            let prevID = lastEditableFieldID(beforeTopIndex: idx)
                            removeBlock(at: idx)
                            if let prevID { editorController.focus(blockID: prevID, atEnd: true) }
                        } else {
                            binding.wrappedValue = .paragraph(id: id, inlines: inlines, lineNumber: line)
                            editorController.focus(blockID: id, atEnd: false)
                        }
                    },
                    onMoveUpOut: { moveFocusAdjacent(from: id, delta: -1) },
                    onMoveDownOut: { moveFocusAdjacent(from: id, delta: 1) },
                    onFocus: {
                        selectedBlockID = id
                        if let idx = topLevelIndex { onSelectLine?(resolvedLineNumber(for: idx)) }
                    },
                    onSlashTrigger: {
                        if let onNestedSlashInsert {
                            nestedSlashHandler = onNestedSlashInsert
                            slashMenuBlockID = id
                        } else if topLevelIndex != nil {
                            nestedSlashHandler = nil
                            selectedBlockID = id
                            isBottomSlashMenuPresented = false
                            slashMenuBlockID = id
                        }
                    },
                    onOpenWikilink: onOpenWikilink,
                    onJumpToFootnote: { fnID in pendingJumpFootnoteID = fnID },
                    onEditInlineToken: { token in presentPopover(for: token) }
                )
            }

        case .paragraph(let id, let inlines, let line):
            RichInlineTextEditor(
                blockID: id,
                inlines: Binding(
                    get: {
                        if case .paragraph(_, let cur, _) = binding.wrappedValue { return cur }
                        return inlines
                    },
                    set: { newInlines in
                        binding.wrappedValue = .paragraph(id: id, inlines: newInlines, lineNumber: line)
                    }
                ),
                placeholder: "Type text, Shift+Enter for new line, or / for blocks...",
                baseNSFont: bodyNSFont(),
                palette: palette,
                controller: editorController,
                lineSpacing: CGFloat(settings.editorLineSpacing),
                allowNewlines: true,
                onSplitBlock: topLevelIndex != nil ? { before, after in
                    guard let idx = topLevelIndex, document.blocks.indices.contains(idx) else { return }
                    recordUndoSnapshot()
                    document.blocks[idx] = .paragraph(id: id, inlines: before, lineNumber: line)
                    let nextBlock = MarkdownBlock.paragraph(inlines: after, lineNumber: line + 1)
                    document.blocks.insert(nextBlock, at: min(document.blocks.count, idx + 1))
                    selectedBlockID = nextBlock.id
                    syncToMarkdown()
                    editorController.focus(blockID: nextBlock.id, atEnd: false)
                } : nil,
                onDeleteAtStart: topLevelIndex != nil ? {
                    guard let idx = topLevelIndex else { return }
                    handleBackspaceAtStartOfParagraph(at: idx, inlines: inlines)
                } : nil,
                onMoveUpOut: { moveFocusAdjacent(from: id, delta: -1) },
                onMoveDownOut: { moveFocusAdjacent(from: id, delta: 1) },
                onFocus: {
                    selectedBlockID = id
                    if let idx = topLevelIndex { onSelectLine?(resolvedLineNumber(for: idx)) }
                },
                onSlashTrigger: {
                    if let onNestedSlashInsert {
                        nestedSlashHandler = onNestedSlashInsert
                        slashMenuBlockID = id
                    } else if topLevelIndex != nil {
                        nestedSlashHandler = nil
                        selectedBlockID = id
                        isBottomSlashMenuPresented = false
                        slashMenuBlockID = id
                    }
                },
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: { fnID in pendingJumpFootnoteID = fnID },
                onEditInlineToken: { token in presentPopover(for: token) }
            )

        case .taskList(let id, let items, let showProgress, let line):
            VStack(alignment: .leading, spacing: 6) {
                if showProgress && !items.isEmpty {
                    let doneCount = items.filter(\.isChecked).count
                    HStack(spacing: 8) {
                        ProgressView(value: Double(doneCount), total: Double(items.count))
                            .tint(palette.accent)
                        Text(verbatim: "\(doneCount)/\(items.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.secondaryText)
                    }
                    .padding(.bottom, 2)
                }

                ForEach(Array(items.enumerated()), id: \.element.id) { itemIdx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Button {
                            recordUndoSnapshot()
                            var updated = items
                            updated[itemIdx].isChecked.toggle()
                            binding.wrappedValue = .taskList(id: id, items: updated, showProgress: showProgress, lineNumber: line)
                        } label: {
                            Image(systemName: item.isChecked ? "checkmark.square.fill" : "square")
                                .foregroundStyle(item.isChecked ? palette.accent : palette.secondaryText)
                        }
                        .buttonStyle(.plain)

                        RichInlineTextEditor(
                            blockID: item.id,
                            inlines: Binding(
                                get: {
                                    if case .taskList(_, let curItems, _, _) = binding.wrappedValue,
                                       curItems.indices.contains(itemIdx) {
                                        return curItems[itemIdx].inlines
                                    }
                                    return item.inlines
                                },
                                set: { newInlines in
                                    var updated = items
                                    guard updated.indices.contains(itemIdx) else { return }
                                    updated[itemIdx].inlines = newInlines
                                    binding.wrappedValue = .taskList(id: id, items: updated, showProgress: showProgress, lineNumber: line)
                                }
                            ),
                            placeholder: "Task item",
                            baseNSFont: bodyNSFont(),
                            palette: palette,
                            controller: editorController,
                            lineSpacing: CGFloat(settings.editorLineSpacing),
                            allowNewlines: false,
                            onSubmitLine: {
                                recordUndoSnapshot()
                                var updated = items
                                let newItem = MarkdownTaskItem(isChecked: false, inlines: [.text("")], lineNumber: line + itemIdx + 1)
                                updated.insert(newItem, at: min(updated.count, itemIdx + 1))
                                binding.wrappedValue = .taskList(id: id, items: updated, showProgress: showProgress, lineNumber: line)
                                editorController.focus(blockID: newItem.id, atEnd: false)
                            },
                            onDeleteAtStart: {
                                guard MarkdownInline.plainText(from: item.inlines).isEmpty else { return }
                                recordUndoSnapshot()
                                if items.count > 1 {
                                    let focusTarget = itemIdx > 0 ? items[itemIdx - 1].id : items[1].id
                                    var updated = items
                                    updated.remove(at: itemIdx)
                                    binding.wrappedValue = .taskList(id: id, items: updated, showProgress: showProgress, lineNumber: line)
                                    editorController.focus(blockID: focusTarget, atEnd: itemIdx > 0)
                                } else {
                                    binding.wrappedValue = .paragraph(id: id, inlines: [.text("")], lineNumber: line)
                                    editorController.focus(blockID: id, atEnd: false)
                                }
                            },
                            onMoveUpOut: { moveFocusAdjacent(from: item.id, delta: -1) },
                            onMoveDownOut: { moveFocusAdjacent(from: item.id, delta: 1) },
                            onFocus: {
                                selectedBlockID = id
                                if let idx = topLevelIndex { onSelectLine?(resolvedLineNumber(for: idx)) }
                            },
                            onOpenWikilink: onOpenWikilink,
                            onJumpToFootnote: { fnID in pendingJumpFootnoteID = fnID },
                            onEditInlineToken: { token in presentPopover(for: token) }
                        )
                        .opacity(item.isChecked ? 0.65 : 1.0)

                        if items.count > 1 {
                            Button {
                                recordUndoSnapshot()
                                var updated = items
                                updated.remove(at: itemIdx)
                                binding.wrappedValue = .taskList(id: id, items: updated, showProgress: showProgress, lineNumber: line)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("wysiwyg.removeTask")
                        }
                    }
                }
                listFooterButtons(
                    addLabel: "Add Task",
                    onAdd: {
                        recordUndoSnapshot()
                        var updated = items
                        let newItem = MarkdownTaskItem(isChecked: false, inlines: [.text("")], lineNumber: line + items.count)
                        updated.append(newItem)
                        binding.wrappedValue = .taskList(id: id, items: updated, showProgress: showProgress, lineNumber: line)
                        editorController.focus(blockID: newItem.id, atEnd: false)
                    },
                    topLevelID: id,
                    topLevelIndex: topLevelIndex
                )
            }

        case .bulletList(let id, let items, let line):
            SimplifiedListBlockView(
                blockID: id,
                isOrdered: false,
                startNumber: 1,
                items: items,
                palette: palette,
                bodyFont: bodyNSFont(),
                lineSpacing: CGFloat(settings.editorLineSpacing),
                controller: editorController,
                onRecordUndo: { recordUndoSnapshot() },
                onChangeItems: { newItems in
                    binding.wrappedValue = .bulletList(id: id, items: newItems, lineNumber: line)
                },
                onConvertToParagraph: {
                    recordUndoSnapshot()
                    binding.wrappedValue = .paragraph(id: id, inlines: [.text("")], lineNumber: line)
                    editorController.focus(blockID: id, atEnd: false)
                },
                onMoveFocusAdjacent: { fieldID, delta in moveFocusAdjacent(from: fieldID, delta: delta) },
                onFocusRow: {
                    selectedBlockID = id
                    if let idx = topLevelIndex { onSelectLine?(resolvedLineNumber(for: idx)) }
                },
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: { fnID in pendingJumpFootnoteID = fnID },
                onEditInlineToken: { token in presentPopover(for: token) },
                onOpenOutliner: topLevelIndex != nil ? onOpenOutliner : nil,
                onSelectForOutliner: {
                    selectedBlockID = id
                    if let idx = topLevelIndex { onSelectLine?(resolvedLineNumber(for: idx)) }
                },
                renderNestedChild: { childBinding in
                    AnyView(
                        blockEditorContent(
                            block: childBinding.wrappedValue,
                            binding: childBinding,
                            topLevelIndex: nil
                        )
                    )
                }
            )

        case .orderedList(let id, let start, let items, let line):
            SimplifiedListBlockView(
                blockID: id,
                isOrdered: true,
                startNumber: start,
                items: items,
                palette: palette,
                bodyFont: bodyNSFont(),
                lineSpacing: CGFloat(settings.editorLineSpacing),
                controller: editorController,
                onRecordUndo: { recordUndoSnapshot() },
                onChangeItems: { newItems in
                    binding.wrappedValue = .orderedList(id: id, start: start, items: newItems, lineNumber: line)
                },
                onConvertToParagraph: {
                    recordUndoSnapshot()
                    binding.wrappedValue = .paragraph(id: id, inlines: [.text("")], lineNumber: line)
                    editorController.focus(blockID: id, atEnd: false)
                },
                onMoveFocusAdjacent: { fieldID, delta in moveFocusAdjacent(from: fieldID, delta: delta) },
                onFocusRow: {
                    selectedBlockID = id
                    if let idx = topLevelIndex { onSelectLine?(resolvedLineNumber(for: idx)) }
                },
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: { fnID in pendingJumpFootnoteID = fnID },
                onEditInlineToken: { token in presentPopover(for: token) },
                onOpenOutliner: topLevelIndex != nil ? onOpenOutliner : nil,
                onSelectForOutliner: {
                    selectedBlockID = id
                    if let idx = topLevelIndex { onSelectLine?(resolvedLineNumber(for: idx)) }
                },
                renderNestedChild: { childBinding in
                    AnyView(
                        blockEditorContent(
                            block: childBinding.wrappedValue,
                            binding: childBinding,
                            topLevelIndex: nil
                        )
                    )
                }
            )

        case .blockquote(let id, let innerBlocks, let line):
            HStack(alignment: .top, spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(palette.accent.opacity(0.65))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 8) {
                    nestedBlocksEditor(
                        blocks: Binding(
                            get: {
                                if case .blockquote(_, let cur, _) = binding.wrappedValue { return cur }
                                return innerBlocks
                            },
                            set: { updated in
                                binding.wrappedValue = .blockquote(id: id, blocks: updated, lineNumber: line)
                            }
                        )
                    )
                }
                .padding(.leading, 12)
            }
            .padding(.vertical, 2)

        case .callout(let id, let type, let title, let foldable, let defaultCollapsed, let innerBlocks, let line):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Picker("wysiwyg.type", selection: Binding(
                        get: { type },
                        set: { newType in
                            recordUndoSnapshot()
                            binding.wrappedValue = .callout(id: id, type: newType, title: title, foldable: foldable, defaultCollapsed: defaultCollapsed, blocks: innerBlocks, lineNumber: line)
                        }
                    )) {
                        ForEach(["note", "tip", "warning", "danger", "info", "success", "example", "quote"], id: \.self) { t in
                            Text(t.capitalized).tag(t)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 105)

                    TextField("wysiwyg.calloutTitle", text: Binding(
                        get: { title },
                        set: { newTitle in
                            binding.wrappedValue = .callout(id: id, type: type, title: newTitle, foldable: foldable, defaultCollapsed: defaultCollapsed, blocks: innerBlocks, lineNumber: line)
                        }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: settings.editorFontSize, weight: .semibold))

                    Picker("wysiwyg.fold", selection: Binding<Int>(
                        get: { !foldable ? 0 : (defaultCollapsed ? 2 : 1) },
                        set: { mode in
                            recordUndoSnapshot()
                            let newFoldable = mode != 0
                            let newCollapsed = mode == 2
                            binding.wrappedValue = .callout(id: id, type: type, title: title, foldable: newFoldable, defaultCollapsed: newCollapsed, blocks: innerBlocks, lineNumber: line)
                        }
                    )) {
                        Text("wysiwyg.static").tag(0)
                        Text("common.open").tag(1)
                        Text("wysiwyg.closed").tag(2)
                    }
                    .labelsHidden()
                    .frame(width: 95)
                }

                Divider()

                nestedBlocksEditor(
                    blocks: Binding(
                        get: {
                            if case .callout(_, _, _, _, _, let cur, _) = binding.wrappedValue { return cur }
                            return innerBlocks
                        },
                        set: { updated in
                            binding.wrappedValue = .callout(id: id, type: type, title: title, foldable: foldable, defaultCollapsed: defaultCollapsed, blocks: updated, lineNumber: line)
                        }
                    )
                )
            }
            .padding(10)
            .background(palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.accent.opacity(0.25), lineWidth: 1))

        case .details(let id, let summary, let isOpen, let innerBlocks, let line):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.down.square").foregroundStyle(palette.accent)
                    TextField("wysiwyg.summaryTitle", text: Binding(
                        get: { summary },
                        set: { newSummary in
                            binding.wrappedValue = .details(id: id, summary: newSummary, isOpen: isOpen, blocks: innerBlocks, lineNumber: line)
                        }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: settings.editorFontSize, weight: .semibold))

                    Toggle("wysiwyg.openByDefault", isOn: Binding(
                        get: { isOpen },
                        set: { newOpen in
                            recordUndoSnapshot()
                            binding.wrappedValue = .details(id: id, summary: summary, isOpen: newOpen, blocks: innerBlocks, lineNumber: line)
                        }
                    ))
                    .textraCheckboxToggleStyle()
                    .font(.caption)
                }

                Divider()

                nestedBlocksEditor(
                    blocks: Binding(
                        get: {
                            if case .details(_, _, _, let cur, _) = binding.wrappedValue { return cur }
                            return innerBlocks
                        },
                        set: { updated in
                            binding.wrappedValue = .details(id: id, summary: summary, isOpen: isOpen, blocks: updated, lineNumber: line)
                        }
                    )
                )
            }
            .padding(10)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))

        case .htmlBlock(let id, let rawHTML, let line):
            HTMLBlockWYSIWYGCard(
                rawHTML: Binding(
                    get: { rawHTML },
                    set: { newHTML in
                        binding.wrappedValue = .htmlBlock(id: id, rawHTML: newHTML, lineNumber: line)
                    }
                ),
                palette: palette,
                fontSize: settings.editorFontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: availableFilePaths,
                syntax: settings.syntaxExtensions,
                onOpenWikilink: { ref in onOpenWikilink?(ref) },
                onRecordUndo: { recordUndoSnapshot() }
            )

        case .columns(let id, let columns, let line):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Columns Layout (\(columns.count))", systemImage: "rectangle.split.2x1")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                    Button {
                        recordUndoSnapshot()
                        var updated = columns
                        updated.append([.paragraph(inlines: [.text("")], lineNumber: 1)])
                        binding.wrappedValue = .columns(id: id, columns: updated, lineNumber: line)
                    } label: {
                        Text(verbatim: "+ Column")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(columns.indices), id: \.self) { colIdx in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(L10n.fmt("wysiwyg.column", "\(colIdx + 1)"))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(palette.accent)
                                Spacer()
                                if columns.count > 1 {
                                    Button {
                                        recordUndoSnapshot()
                                        var updated = columns
                                        updated.remove(at: colIdx)
                                        binding.wrappedValue = .columns(id: id, columns: updated, lineNumber: line)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.caption2)
                                            .foregroundStyle(palette.secondaryText)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            Divider()
                            nestedBlocksEditor(
                                blocks: Binding(
                                    get: {
                                        if case .columns(_, let curCols, _) = binding.wrappedValue,
                                           curCols.indices.contains(colIdx) {
                                            return curCols[colIdx]
                                        }
                                        return columns[colIdx]
                                    },
                                    set: { newColBlocks in
                                        var updated = columns
                                        guard updated.indices.contains(colIdx) else { return }
                                        updated[colIdx] = newColBlocks
                                        binding.wrappedValue = .columns(id: id, columns: updated, lineNumber: line)
                                    }
                                )
                            )
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.editorBackground.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
                    }
                }
            }
            .padding(10)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))

        case .tabs(let id, let sections, let line):
            SimplifiedTabsBlockEditor(
                sections: sections,
                palette: palette,
                onRecordUndo: { recordUndoSnapshot() },
                onUpdateSections: { updatedSections in
                    binding.wrappedValue = .tabs(id: id, sections: updatedSections, lineNumber: line)
                },
                renderNestedBlocks: { nestedBinding in
                    nestedBlocksEditor(blocks: nestedBinding)
                }
            )

        case .mathBlock(let id, let latex, let line):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("wysiwyg.mathFormulaBlock", systemImage: "x.squareroot")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                    ForEach([
                        ("Fraction", "\\frac{a}{b}"),
                        ("Sqrt", "\\sqrt{x}"),
                        ("Sum", "\\sum_{i=1}^{n}"),
                        ("Integral", "\\int_{a}^{b}"),
                        ("Alpha", "\\alpha")
                    ], id: \.0) { label, snippet in
                        Button(label) {
                            recordUndoSnapshot()
                            let sep = latex.isEmpty ? "" : " "
                            binding.wrappedValue = .mathBlock(id: id, latex: latex + sep + snippet, lineNumber: line)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                LaTeXMathView(latex: latex.isEmpty ? "x" : latex, isDisplay: true, palette: palette, fontSize: settings.editorFontSize)

                TextField("wysiwyg.latexExpression", text: Binding(
                    get: { latex },
                    set: { newLatex in
                        binding.wrappedValue = .mathBlock(id: id, latex: newLatex, lineNumber: line)
                    }
                ), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: max(12, settings.editorFontSize - 1), design: .monospaced))
            }
            .padding(10)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))

        case .codeBlock(let id, let language, let code, let line):
            SimplifiedCodeBlockEditor(
                language: language,
                code: code,
                palette: palette,
                fontSize: settings.editorFontSize,
                pluginContext: pluginContext,
                onChangeLanguage: { newLang in
                    recordUndoSnapshot()
                    binding.wrappedValue = .codeBlock(id: id, language: newLang, code: code, lineNumber: line)
                },
                onChangeCode: { newCode in
                    binding.wrappedValue = .codeBlock(id: id, language: language, code: newCode, lineNumber: line)
                }
            )

        case .progressBar(let id, let label, let percentage, let line):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("wysiwyg.progressLabel", text: Binding(
                        get: { label ?? "" },
                        set: { newLabel in
                            binding.wrappedValue = .progressBar(id: id, label: newLabel.isEmpty ? nil : newLabel, percentage: percentage, lineNumber: line)
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    Slider(value: Binding(
                        get: { percentage },
                        set: { newPct in
                            binding.wrappedValue = .progressBar(id: id, label: label, percentage: newPct, lineNumber: line)
                        }
                    ), in: 0...100, step: 5)
                    Text(verbatim: "\(Int(percentage))%")
                        .monospacedDigit()
                        .frame(width: 44)
                }
                ProgressView(value: percentage, total: 100)
                    .tint(palette.accent)
            }
            .padding(10)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))

        case .horizontalRule:
            Divider().padding(.vertical, 6)

        case .table(let id, let headers, let alignments, let rows, let line):
            SimplifiedTableBlockView(
                tableID: id,
                headers: headers,
                alignments: alignments,
                rows: rows,
                lineNumber: line,
                syntax: settings.syntaxExtensions,
                evaluateFormulas: settings.enabledPlugins.contains(.outlinerTablesQuickAdd),
                palette: palette,
                fontSize: settings.editorFontSize,
                onUpdateTable: { newHeaders, newAlignments, newRows in
                    recordUndoSnapshot()
                    binding.wrappedValue = .table(
                        id: id,
                        headers: newHeaders,
                        alignments: newAlignments,
                        rows: newRows,
                        lineNumber: line
                    )
                },
                onOpenTableEditor: onOpenTableEditor.map { open in
                    {
                        selectedBlockID = id
                        if let idx = topLevelIndex { onSelectLine?(resolvedLineNumber(for: idx)) }
                        open()
                    }
                }
            )

        case .embed(let id, let reference, let line):
            SimplifiedEmbedBlockEditor(
                reference: reference,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                availableFilePaths: availableFilePaths,
                availableNoteTitles: availableNoteTitles,
                syntax: settings.syntaxExtensions,
                fontSize: settings.editorFontSize,
                pluginContext: pluginContext ?? ReadingPluginContext(),
                palette: palette,
                readNoteExcerpt: readNoteExcerpt,
                onOpenNote: onOpenWikilink,
                onUpdateRawTarget: { newRawInner in
                    recordUndoSnapshot()
                    let raw = "![[\(newRawInner)]]"
                    let parsedRef = MarkdownParser.parseWikilinkInner(newRawInner, raw: raw, isEmbed: true, lineNumber: line)
                    binding.wrappedValue = .embed(id: id, reference: parsedRef, lineNumber: line)
                }
            )
        }
    }

    @ViewBuilder
    private func listFooterButtons(
        addLabel: String,
        onAdd: @escaping () -> Void,
        topLevelID: UUID,
        topLevelIndex: Int?
    ) -> some View {
        HStack(spacing: 12) {
            Button(addLabel, action: onAdd)
                .font(.caption)
                .buttonStyle(.borderless)

            if let onOpenOutliner, topLevelIndex != nil {
                Button {
                    selectedBlockID = topLevelID
                    if let idx = topLevelIndex { onSelectLine?(resolvedLineNumber(for: idx)) }
                    onOpenOutliner()
                } label: {
                    Label("wysiwyg.openInOutliner", systemImage: "list.bullet.indent")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func nestedBlocksEditor(blocks: Binding<[MarkdownBlock]>) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(blocks.wrappedValue.enumerated()), id: \.element.id) { innerIdx, innerBlock in
                    HStack(alignment: .top, spacing: 6) {
                        blockEditorContent(
                            block: innerBlock,
                            binding: Binding(
                                get: {
                                    blocks.wrappedValue.indices.contains(innerIdx) ? blocks.wrappedValue[innerIdx] : innerBlock
                                },
                                set: { updated in
                                    guard blocks.wrappedValue.indices.contains(innerIdx) else { return }
                                    var arr = blocks.wrappedValue
                                    arr[innerIdx] = updated
                                    blocks.wrappedValue = arr
                                }
                            ),
                            topLevelIndex: nil,
                            onNestedSlashInsert: { newBlock in
                                recordUndoSnapshot()
                                var arr = blocks.wrappedValue
                                if arr.indices.contains(innerIdx) {
                                    if case .paragraph(_, let inlines, _) = arr[innerIdx],
                                       MarkdownInline.plainText(from: inlines).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        arr[innerIdx] = newBlock
                                    } else {
                                        arr.insert(newBlock, at: innerIdx + 1)
                                    }
                                } else {
                                    arr.append(newBlock)
                                }
                                blocks.wrappedValue = arr
                                slashMenuBlockID = nil
                                nestedSlashHandler = nil
                            }
                        )
                        if blocks.wrappedValue.count > 1 {
                            Button {
                                recordUndoSnapshot()
                                var arr = blocks.wrappedValue
                                arr.remove(at: innerIdx)
                                blocks.wrappedValue = arr
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                        }
                    }
                    .popover(
                        isPresented: Binding(
                            get: { slashMenuBlockID == innerBlock.id },
                            set: {
                                if !$0 {
                                    slashMenuBlockID = nil
                                    nestedSlashHandler = nil
                                }
                            }
                        ),
                        arrowEdge: .bottom
                    ) {
                        slashMenuPopover
                    }
                }

                Menu {
                    nestedBlockInsertButton("Paragraph", icon: "text.alignleft", blocks: blocks) {
                        .paragraph(inlines: [.text("")], lineNumber: 1)
                    }
                    nestedBlockInsertButton("Heading 2", icon: "textformat.size", blocks: blocks) {
                        .heading(level: 2, inlines: [.text("")], lineNumber: 1)
                    }
                    nestedBlockInsertButton("Heading 3", icon: "textformat.size.smaller", blocks: blocks) {
                        .heading(level: 3, inlines: [.text("")], lineNumber: 1)
                    }
                    Divider()
                    nestedBlockInsertButton("Bullet List", icon: "list.bullet", blocks: blocks) {
                        .bulletList(items: [MarkdownListItem(inlines: [.text("")])], lineNumber: 1)
                    }
                    nestedBlockInsertButton("Numbered List", icon: "list.number", blocks: blocks) {
                        .orderedList(start: 1, items: [MarkdownListItem(inlines: [.text("")])], lineNumber: 1)
                    }
                    nestedBlockInsertButton("Checklist", icon: "checklist", blocks: blocks) {
                        .taskList(items: [MarkdownTaskItem(isChecked: false, inlines: [.text("")], lineNumber: 1)], showProgress: false, lineNumber: 1)
                    }
                    nestedBlockInsertButton("Quote", icon: "quote.opening", blocks: blocks) {
                        .blockquote(blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)], lineNumber: 1)
                    }
                    Divider()
                    nestedBlockInsertButton("Code Block", icon: "curlybraces", blocks: blocks) {
                        .codeBlock(language: "swift", code: "", lineNumber: 1)
                    }
                    nestedBlockInsertButton("Mermaid Diagram", icon: "point.3.connected.trianglepath.dotted", blocks: blocks) {
                        .codeBlock(language: "mermaid", code: "flowchart LR\n    A --> B", lineNumber: 1)
                    }
                    nestedBlockInsertButton("Math Formula", icon: "x.squareroot", blocks: blocks) {
                        .mathBlock(latex: "a^2 + b^2 = c^2", lineNumber: 1)
                    }
                    nestedBlockInsertButton("Table (2×2)", icon: "tablecells", blocks: blocks) {
                        .table(headers: [[.text("Column A")], [.text("Column B")]], alignments: [.left, .left], rows: [[[.text("Value 1")], [.text("Value 2")]]], lineNumber: 1)
                    }
                    nestedBlockInsertButton("Divider", icon: "minus", blocks: blocks) {
                        .horizontalRule(lineNumber: 1)
                    }
                } label: {
                    Label("wysiwyg.addBlock", systemImage: "plus.circle")
                        .font(.caption)
                        .foregroundStyle(palette.accent)
                }
                .textraBorderlessMenuStyle()
            }
        )
    }

    private func nestedBlockInsertButton(
        _ title: String,
        icon: String,
        blocks: Binding<[MarkdownBlock]>,
        makeBlock: @escaping () -> MarkdownBlock
    ) -> some View {
        Button {
            recordUndoSnapshot()
            var arr = blocks.wrappedValue
            let created = makeBlock()
            arr.append(created)
            blocks.wrappedValue = arr
            if let focusID = firstEditableFieldID(in: created) {
                editorController.focus(blockID: focusID, atEnd: false)
            }
        } label: {
            Label(title, systemImage: icon)
        }
    }

    // MARK: - Footnotes Visual Editor Section

    private func stableFootnoteUUID(for id: String) -> UUID {
        if let existing = footnoteFieldIDs[id] {
            return existing
        }
        // Deterministic UUID derived from footnote id hash without mutating state during render.
        let bytes = Array(id.utf8)
        var uuidBytes = [UInt8](repeating: 0, count: 16)
        for (i, b) in bytes.enumerated() {
            uuidBytes[i % 16] ^= b &+ UInt8(i &* 31 & 0xff)
        }
        uuidBytes[6] = (uuidBytes[6] & 0x0F) | 0x40
        uuidBytes[8] = (uuidBytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            uuidBytes[0], uuidBytes[1], uuidBytes[2], uuidBytes[3],
            uuidBytes[4], uuidBytes[5], uuidBytes[6], uuidBytes[7],
            uuidBytes[8], uuidBytes[9], uuidBytes[10], uuidBytes[11],
            uuidBytes[12], uuidBytes[13], uuidBytes[14], uuidBytes[15]
        ))
    }

    private var footnotesEditorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Label("Footnotes (\(document.footnotes.count))", systemImage: "text.append")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Button("wysiwyg.addFootnote") {
                    insertNewFootnote()
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            ForEach(Array(document.footnotes.enumerated()), id: \.element.id) { fnIdx, footnote in
                let fieldID = stableFootnoteUUID(for: footnote.id)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "[\(footnote.id)]")
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(palette.accent)
                        .frame(width: 38, alignment: .leading)

                    RichInlineTextEditor(
                        blockID: fieldID,
                        inlines: Binding(
                            get: {
                                document.footnotes.indices.contains(fnIdx) ? document.footnotes[fnIdx].inlines : footnote.inlines
                            },
                            set: { newInlines in
                                guard document.footnotes.indices.contains(fnIdx) else { return }
                                document.footnotes[fnIdx].inlines = newInlines
                                syncToMarkdown()
                            }
                        ),
                        placeholder: "Footnote explanation...",
                        baseNSFont: resolvedNSFont(size: max(12, settings.editorFontSize - 1)),
                        palette: palette,
                        controller: editorController,
                        lineSpacing: CGFloat(settings.editorLineSpacing),
                        allowNewlines: false,
                        onOpenWikilink: onOpenWikilink
                    )

                    Button(role: .destructive) {
                        recordUndoSnapshot()
                        document.footnotes.remove(at: fnIdx)
                        syncToMarkdown()
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
                .padding(8)
                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                .id("footnote-\(footnote.id)")
            }
        }
        .padding(.top, 8)
    }

    private var emptyCanvasPlaceholder: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("wysiwyg.startWritingWithoutMarkdown")
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.primaryText)
            Text("wysiwyg.useTheFormattingBar")
                .font(.subheadline)
                .foregroundStyle(palette.secondaryText)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Popovers & Menus

    private var slashMenuPopover: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("wysiwyg.filterBlocks", text: $slashSearch)
                .textFieldStyle(.roundedBorder)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    insertBlockMenuItems(fromSlashMenu: true)
                }
            }
            .frame(height: 290)
        }
        .padding(12)
        .frame(width: 265)
    }

    @ViewBuilder
    private func insertBlockMenuItems(fromSlashMenu: Bool) -> some View {
        let deliver: (MarkdownBlock) -> Void = { block in
            let capturedNested = nestedSlashHandler
            let capturedTargetID = slashMenuBlockID
            if fromSlashMenu {
                slashMenuBlockID = nil
                nestedSlashHandler = nil
                isBottomSlashMenuPresented = false
                slashSearch = ""
            }
            if let capturedNested, fromSlashMenu {
                capturedNested(block)
            } else if fromSlashMenu {
                insertBlockFromSlashMenu(block, targetBlockID: capturedTargetID)
            } else {
                recordUndoSnapshot()
                appendBlock(block)
                if let focusID = firstEditableFieldID(in: block) {
                    editorController.focus(blockID: focusID, atEnd: false)
                }
            }
        }

        blockChoice("Heading 1", icon: "textformat.size.larger", fromSlash: fromSlashMenu) {
            deliver(.heading(level: 1, inlines: [.text("")], lineNumber: 1))
        }
        blockChoice("Heading 2", icon: "textformat.size", fromSlash: fromSlashMenu) {
            deliver(.heading(level: 2, inlines: [.text("")], lineNumber: 1))
        }
        blockChoice("Paragraph", icon: "text.alignleft", fromSlash: fromSlashMenu) {
            deliver(.paragraph(inlines: [.text("")], lineNumber: 1))
        }
        blockChoice("Checklist", icon: "checklist", fromSlash: fromSlashMenu) {
            deliver(.taskList(items: [MarkdownTaskItem(isChecked: false, inlines: [.text("")], lineNumber: 1)], showProgress: settings.syntaxExtensions.allowsInteractiveWidgets, lineNumber: 1))
        }
        blockChoice("Bullet List", icon: "list.bullet", fromSlash: fromSlashMenu) {
            deliver(.bulletList(items: [MarkdownListItem(inlines: [.text("")])], lineNumber: 1))
        }
        blockChoice("Numbered List", icon: "list.number", fromSlash: fromSlashMenu) {
            deliver(.orderedList(start: 1, items: [MarkdownListItem(inlines: [.text("")])], lineNumber: 1))
        }
        blockChoice("Quote", icon: "quote.opening", fromSlash: fromSlashMenu) {
            deliver(.blockquote(blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)], lineNumber: 1))
        }
        blockChoice("Note Callout", icon: "info.circle", fromSlash: fromSlashMenu) {
            deliver(.callout(type: "note", title: "Note", foldable: false, defaultCollapsed: false, blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)], lineNumber: 1))
        }
        blockChoice("Tip Callout", icon: "flame", fromSlash: fromSlashMenu) {
            deliver(.callout(type: "tip", title: "Tip", foldable: true, defaultCollapsed: false, blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)], lineNumber: 1))
        }
        blockChoice("Warning Callout", icon: "exclamationmark.triangle", fromSlash: fromSlashMenu) {
            deliver(.callout(type: "warning", title: "Warning", foldable: false, defaultCollapsed: false, blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)], lineNumber: 1))
        }
        if settings.syntaxExtensions.allowsDetailsBlocks {
            blockChoice("Collapsible Details", icon: "chevron.down.square", fromSlash: fromSlashMenu) {
                deliver(.details(summary: "Expandable section", isOpen: true, blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)], lineNumber: 1))
            }
        }
        if settings.syntaxExtensions.htmlTagsPluginEnabled {
            blockChoice("HTML Block", icon: "chevron.left.forwardslash.chevron.right", fromSlash: fromSlashMenu) {
                deliver(.htmlBlock(rawHTML: "<div style=\"padding: 8px; border: 1px solid gray;\">\n  HTML block content\n</div>", lineNumber: 1))
            }
        }
        blockChoice("Table (2×2)", icon: "tablecells", fromSlash: fromSlashMenu) {
            deliver(.table(
                headers: [[.text("Column A")], [.text("Column B")]],
                alignments: [.left, .left],
                rows: [[[.text("Value 1")], [.text("Value 2")]]],
                lineNumber: 1
            ))
        }
        blockChoice("Math Formula (LaTeX)", icon: "x.squareroot", fromSlash: fromSlashMenu) {
            deliver(.mathBlock(latex: "f(x) = \\frac{1}{\\sigma\\sqrt{2\\pi}}", lineNumber: 1))
        }
        blockChoice("Mermaid Flowchart", icon: "point.3.connected.trianglepath.dotted", fromSlash: fromSlashMenu) {
            deliver(.codeBlock(language: "mermaid", code: "flowchart TD\n    A([Start]) --> B[Process]\n    B --> C([Finish])", lineNumber: 1))
        }
        blockChoice("Code Block", icon: "curlybraces", fromSlash: fromSlashMenu) {
            deliver(.codeBlock(language: "swift", code: "// Write code here", lineNumber: 1))
        }
        blockChoice("Embed File / Sketch", icon: "photo.on.rectangle", fromSlash: fromSlashMenu) {
            let target = availableFilePaths.first ?? availableNoteTitles.first ?? "Note"
            let ref = MarkdownParser.parseWikilinkInner(target, raw: "![[\(target)]]", isEmbed: true, lineNumber: 1)
            deliver(.embed(reference: ref, lineNumber: 1))
        }
        if settings.syntaxExtensions.allowsMultiColumnBlocks {
            blockChoice("Two Columns", icon: "rectangle.split.2x1", fromSlash: fromSlashMenu) {
                deliver(.columns(columns: [
                    [.paragraph(inlines: [.text("Left column")], lineNumber: 1)],
                    [.paragraph(inlines: [.text("Right column")], lineNumber: 1)]
                ], lineNumber: 1))
            }
        }
        if settings.syntaxExtensions.allowsInteractiveWidgets {
            blockChoice("Tabs Container", icon: "menubar.rectangle", fromSlash: fromSlashMenu) {
                deliver(.tabs(sections: [
                    MarkdownTabSection(title: "Overview", blocks: [.paragraph(inlines: [.text("Tab 1 content")], lineNumber: 1)]),
                    MarkdownTabSection(title: "Details", blocks: [.paragraph(inlines: [.text("Tab 2 content")], lineNumber: 1)])
                ], lineNumber: 1))
            }
            blockChoice("Progress Bar", icon: "chart.bar.xaxis", fromSlash: fromSlashMenu) {
                deliver(.progressBar(label: "Milestone", percentage: 50, lineNumber: 1))
            }
        }
        blockChoice("Divider", icon: "minus", fromSlash: fromSlashMenu) {
            deliver(.horizontalRule(lineNumber: 1))
        }
    }

    @ViewBuilder
    private func blockChoice(_ title: String, icon: String, fromSlash: Bool, action: @escaping () -> Void) -> some View {
        if !fromSlash || slashSearch.isEmpty || title.localizedCaseInsensitiveContains(slashSearch) {
            Button {
                action()
            } label: {
                Label(title, systemImage: icon)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var wikilinkPickerPopover: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(editingTokenTarget != nil ? L10n.tr("wysiwyg.changeLinkedNote") : L10n.tr("wysiwyg.linkToNote"))
                .font(.headline)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(availableNoteTitles, id: \.self) { title in
                        Button {
                            if let edit = editingTokenTarget {
                                editorController.replaceToken(
                                    in: edit.blockID,
                                    range: edit.range,
                                    displayText: title,
                                    semanticAttributes: [.textraWikilinkRaw: "[[\(title)]]"]
                                )
                                editingTokenTarget = nil
                            } else {
                                editorController.insertWikilink(title: title)
                            }
                            isWikilinkPickerPresented = false
                        } label: {
                            Label(title, systemImage: "doc.text")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 220)
        }
        .padding(12)
        .frame(width: 250)
    }

    private var externalLinkPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(editingTokenTarget != nil ? L10n.tr("wysiwyg.editWebLink") : L10n.tr("wysiwyg.insertWebLink"))
                .font(.headline)
            TextField("wysiwyg.displayLabel", text: $extLinkLabel)
                .textFieldStyle(.roundedBorder)
                    TextField(text: $extLinkURL, prompt: Text(verbatim: "https://example.com")) { EmptyView() }
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(editingTokenTarget != nil ? L10n.tr("common.save") : L10n.tr("wysiwyg.insert")) {
                    if let edit = editingTokenTarget {
                        let cleanURL = extLinkURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanLabel = extLinkLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                        editorController.replaceToken(
                            in: edit.blockID,
                            range: edit.range,
                            displayText: cleanLabel.isEmpty ? cleanURL : cleanLabel,
                            semanticAttributes: [.textraExternalLinkURL: cleanURL]
                        )
                        editingTokenTarget = nil
                    } else {
                        editorController.insertExternalLink(label: extLinkLabel, url: extLinkURL)
                    }
                    isExternalLinkPopoverPresented = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private var badgePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(editingTokenTarget != nil ? L10n.tr("wysiwyg.editStatusBadge") : L10n.tr("wysiwyg.insertStatusBadge"))
                .font(.headline)
            Picker("wysiwyg.color", selection: $badgeColor) {
                ForEach(["green", "blue", "orange", "red", "purple", "teal", "pink", "yellow"], id: \.self) { c in
                    Text(c.capitalized).tag(c)
                }
            }
            TextField("wysiwyg.badgeText", text: $badgeLabel)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(editingTokenTarget != nil ? L10n.tr("common.save") : L10n.tr("wysiwyg.insert")) {
                    if let edit = editingTokenTarget {
                        let clean = badgeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                        editorController.replaceToken(
                            in: edit.blockID,
                            range: edit.range,
                            displayText: clean.isEmpty ? "Badge" : clean,
                            semanticAttributes: [.textraBadgeColor: badgeColor]
                        )
                        editingTokenTarget = nil
                    } else {
                        editorController.insertBadge(color: badgeColor, label: badgeLabel)
                    }
                    isBadgePopoverPresented = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 240)
    }

    private var inlineMathPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(editingTokenTarget != nil ? L10n.tr("wysiwyg.editInlineFormula") : L10n.tr("wysiwyg.insertInlineFormula"))
                .font(.headline)
            TextField("wysiwyg.latexEGE", text: $inlineMathInput)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            HStack(spacing: 6) {
                ForEach(["\\frac{a}{b}", "\\sqrt{x}", "\\alpha + \\beta", "x^2"], id: \.self) { preset in
                    Button(preset) { inlineMathInput = preset }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
            }
            HStack {
                Spacer()
                Button(editingTokenTarget != nil ? L10n.tr("common.save") : L10n.tr("wysiwyg.insert")) {
                    if let edit = editingTokenTarget {
                        let clean = inlineMathInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        let preview = LaTeXParser.plainUnicodePreview(clean)
                        editorController.replaceToken(
                            in: edit.blockID,
                            range: edit.range,
                            displayText: preview.isEmpty ? clean : preview,
                            semanticAttributes: [.textraInlineMath: clean]
                        )
                        editingTokenTarget = nil
                    } else {
                        editorController.insertInlineMath(latex: inlineMathInput)
                    }
                    isMathPopoverPresented = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var tagPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(editingTokenTarget != nil ? L10n.tr("wysiwyg.editTag") : L10n.tr("wysiwyg.insertTag"))
                .font(.headline)
            TextField("wysiwyg.eGProjectSwift", text: $tagInput)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(editingTokenTarget != nil ? L10n.tr("common.save") : L10n.tr("wysiwyg.insert")) {
                    if let edit = editingTokenTarget {
                        let clean = tagInput.trimmingCharacters(in: CharacterSet(charactersIn: "# \t\n"))
                        if !clean.isEmpty {
                            editorController.replaceToken(
                                in: edit.blockID,
                                range: edit.range,
                                displayText: "#\(clean)",
                                semanticAttributes: [.textraTag: clean]
                            )
                        }
                        editingTokenTarget = nil
                    } else {
                        editorController.insertTag(name: tagInput)
                    }
                    isTagPopoverPresented = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 240)
    }

    private func presentPopover(for token: EditableInlineToken) {
        editingTokenTarget = token
        switch token.kind {
        case .wikilink:
            isWikilinkPickerPresented = true
        case .externalLink(let label, let url):
            extLinkLabel = label
            extLinkURL = url
            isExternalLinkPopoverPresented = true
        case .badge(let color, let label):
            badgeColor = color
            badgeLabel = label
            isBadgePopoverPresented = true
        case .inlineMath(let latex):
            inlineMathInput = latex
            isMathPopoverPresented = true
        case .tag(let name):
            tagInput = name
            isTagPopoverPresented = true
        }
    }

    // MARK: - Typography Helpers

    private func resolvedNSFont(size: CGFloat, weight: TextraPlatformFontWeight = .regular) -> TextraPlatformFont {
        TextraFontFactory.systemFont(size: size, weight: weight, family: settings.editorFontFamily)
    }

    private func bodyNSFont() -> TextraPlatformFont {
        resolvedNSFont(size: settings.editorFontSize, weight: .regular)
    }

    private func headingNSFont(level: Int) -> TextraPlatformFont {
        let offset = CGFloat(max(1, 14 - level * 2))
        let size = (settings.editorFontSize + offset) * settings.headingScale
        return resolvedNSFont(size: size, weight: .bold)
    }

    // MARK: - Document Undo/Redo

    private func recordUndoSnapshot() {
        undoStack.append(document)
        if undoStack.count > 60 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    private func performDocumentUndo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(document)
        document = previous
        syncToMarkdown()
    }

    private func performDocumentRedo() {
        guard let restored = redoStack.popLast() else { return }
        undoStack.append(document)
        document = restored
        syncToMarkdown()
    }

    private func installUndoMonitor() {
        #if os(macOS)
        guard undoMonitor == nil else { return }
        undoMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // Hardware keyCode 6 is Z on EN and RU layouts.
            guard event.keyCode == 6,
                  flags == .command || flags == [.command, .shift] else {
                return event
            }
            let isRedo = flags.contains(.shift)
            if let activeTV = editorController.activeTextView,
               activeTV.window?.firstResponder === activeTV,
               let um = activeTV.undoManager {
                if isRedo ? um.canRedo : um.canUndo {
                    return event
                }
            }
            if isRedo {
                guard !redoStack.isEmpty else { return event }
                performDocumentRedo()
                return nil
            } else {
                guard !undoStack.isEmpty else { return event }
                performDocumentUndo()
                return nil
            }
        }
        #endif
    }

    private func removeUndoMonitor() {
        #if os(macOS)
        if let monitor = undoMonitor {
            NSEvent.removeMonitor(monitor)
            undoMonitor = nil
        }
        #endif
    }

    // MARK: - Cross-Block Navigation & Editing Helpers

    private func orderedEditableFieldIDs() -> [UUID] {
        var result: [UUID] = []
        func collect(from block: MarkdownBlock) {
            switch block {
            case .heading(let id, _, _, _), .paragraph(let id, _, _):
                result.append(id)
            case .taskList(_, let items, _, _):
                for item in items { result.append(item.id) }
            case .bulletList(_, let items, _), .orderedList(_, _, let items, _):
                for item in items {
                    result.append(item.id)
                    for child in item.children { collect(from: child) }
                }
            case .blockquote(_, let inner, _), .callout(_, _, _, _, _, let inner, _), .details(_, _, _, let inner, _):
                for b in inner { collect(from: b) }
            case .columns(_, let cols, _):
                for col in cols {
                    for b in col { collect(from: b) }
                }
            case .tabs(_, let sections, _):
                for s in sections {
                    for b in s.blocks { collect(from: b) }
                }
            default:
                break
            }
        }
        for block in document.blocks {
            collect(from: block)
        }
        return result
    }

    private func moveFocusAdjacent(from fieldID: UUID, delta: Int) {
        let allIDs = orderedEditableFieldIDs()
        guard let idx = allIDs.firstIndex(of: fieldID) else { return }
        let targetIdx = idx + delta
        guard allIDs.indices.contains(targetIdx) else { return }
        editorController.focus(blockID: allIDs[targetIdx], atEnd: delta < 0)
    }

    private func lastEditableFieldID(beforeTopIndex idx: Int) -> UUID? {
        guard idx > 0 else { return nil }
        let prefixBlocks = Array(document.blocks.prefix(idx))
        let tempDoc = MarkdownDocument(blocks: prefixBlocks)
        var ids: [UUID] = []
        for b in tempDoc.blocks {
            switch b {
            case .heading(let id, _, _, _), .paragraph(let id, _, _):
                ids.append(id)
            case .taskList(_, let items, _, _):
                ids.append(contentsOf: items.map(\.id))
            case .bulletList(_, let items, _), .orderedList(_, _, let items, _):
                ids.append(contentsOf: items.map(\.id))
            default:
                break
            }
        }
        return ids.last
    }

    private func handleBackspaceAtStartOfParagraph(at idx: Int, inlines: [MarkdownInline]) {
        guard document.blocks.indices.contains(idx) else { return }
        let isEmpty = MarkdownInline.plainText(from: inlines).isEmpty
        if isEmpty {
            guard idx > 0 else { return }
            recordUndoSnapshot()
            let prevID = lastEditableFieldID(beforeTopIndex: idx)
            removeBlock(at: idx)
            if let prevID {
                editorController.focus(blockID: prevID, atEnd: true)
            }
            return
        }

        if idx > 0, case .paragraph(let prevID, let prevInlines, let prevLine) = document.blocks[idx - 1] {
            recordUndoSnapshot()
            let merged = prevInlines + inlines
            document.blocks[idx - 1] = .paragraph(id: prevID, inlines: merged, lineNumber: prevLine)
            document.blocks.remove(at: idx)
            syncToMarkdown()
            editorController.focus(blockID: prevID, atEnd: true)
        }
    }

    // MARK: - Block Mutations & Sync

    private enum BlockStyleTarget {
        case paragraph
        case heading(Int)
        case blockquote
        case bulletList
        case orderedList
        case taskList
    }

    private func reloadFromRaw() {
        document = MarkdownParser.parse(rawMarkdown, syntax: settings.syntaxExtensions)
        lastSerializedMarkdown = rawMarkdown
    }

    private func scrollToTargetLineIfNeeded(proxy: ScrollViewProxy) {
        guard let targetLine = scrollToLine, targetLine != lastScrolledLine else { return }
        lastScrolledLine = targetLine
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let matchedBlock = document.blocks.first(where: { $0.lineNumber == targetLine })
                ?? document.blocks.last(where: { $0.lineNumber <= targetLine })
                ?? document.blocks.first
            guard let matchedBlock else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(matchedBlock.id, anchor: .center)
            }
        }
    }

    private func triggerNavigationHighlightIfNeeded(proxy: ScrollViewProxy) {
        guard let token = navigationHighlightToken, token != lastHandledNavToken else { return }
        lastHandledNavToken = token
        guard let targetLine = navigationHighlightLine else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let matchedBlock = document.blocks.first(where: { $0.lineNumber == targetLine })
                ?? document.blocks.last(where: { $0.lineNumber <= targetLine })
                ?? document.blocks.first
            guard let matchedBlock else { return }

            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(matchedBlock.id, anchor: .center)
            }
            withAnimation(.easeInOut(duration: 0.2)) {
                highlightedBlockID = matchedBlock.id
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if highlightedBlockID == matchedBlock.id && lastHandledNavToken == token {
                    withAnimation(.easeOut(duration: 0.3)) {
                        highlightedBlockID = nil
                    }
                }
            }
        }
    }

    private func syncToMarkdown() {
        let serialized = MarkdownSerializer.serialize(document, escapePlainText: true)
        lastSerializedMarkdown = serialized
        rawMarkdown = serialized
    }

    private func appendBlock(_ block: MarkdownBlock) {
        document.blocks.append(block)
        selectedBlockID = block.id
        syncToMarkdown()
    }

    private func insertBlock(_ block: MarkdownBlock, after index: Int) {
        let target = min(document.blocks.count, index + 1)
        document.blocks.insert(block, at: target)
        selectedBlockID = block.id
        syncToMarkdown()
    }

    private func firstEditableFieldID(in block: MarkdownBlock) -> UUID? {
        switch block {
        case .heading(let id, _, _, _), .paragraph(let id, _, _):
            return id
        case .taskList(_, let items, _, _):
            return items.first?.id
        case .bulletList(_, let items, _), .orderedList(_, _, let items, _):
            return items.first?.id
        case .blockquote(_, let inner, _),
             .callout(_, _, _, _, _, let inner, _),
             .details(_, _, _, let inner, _):
            return inner.first.flatMap { firstEditableFieldID(in: $0) }
        case .columns(_, let cols, _):
            return cols.first?.first.flatMap { firstEditableFieldID(in: $0) }
        case .tabs(_, let sections, _):
            return sections.first?.blocks.first.flatMap { firstEditableFieldID(in: $0) }
        default:
            return nil
        }
    }

    private func insertBlockFromSlashMenu(_ block: MarkdownBlock, targetBlockID: UUID?) {
        recordUndoSnapshot()
        if let targetID = targetBlockID,
           let idx = document.blocks.firstIndex(where: { $0.id == targetID })
        {
            let isEmptyBlock: Bool
            switch document.blocks[idx] {
            case .paragraph(_, let inlines, _), .heading(_, _, let inlines, _):
                isEmptyBlock = MarkdownInline.plainText(from: inlines)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty
            default:
                isEmptyBlock = false
            }
            if isEmptyBlock {
                document.blocks[idx] = block
            } else {
                document.blocks.insert(block, at: idx + 1)
            }
            selectedBlockID = block.id
            onSelectLine?(resolvedLineNumber(for: idx))
            syncToMarkdown()
            if let focusID = firstEditableFieldID(in: block) {
                editorController.focus(blockID: focusID, atEnd: false)
            }
            return
        }
        appendBlock(block)
        if let focusID = firstEditableFieldID(in: block) {
            editorController.focus(blockID: focusID, atEnd: false)
        }
    }

    private func removeBlock(at index: Int) {
        guard document.blocks.indices.contains(index) else { return }
        document.blocks.remove(at: index)
        syncToMarkdown()
    }

    private func moveBlock(at index: Int, offset: Int) {
        let dest = index + offset
        guard document.blocks.indices.contains(index), document.blocks.indices.contains(dest) else { return }
        document.blocks.swapAt(index, dest)
        syncToMarkdown()
    }

    private func insertNewFootnote() {
        recordUndoSnapshot()
        var nextNum = document.footnotes.count + 1
        while document.footnotes.contains(where: { $0.id == "\(nextNum)" }) {
            nextNum += 1
        }
        let fnID = "\(nextNum)"
        editorController.insertFootnoteRef(id: fnID)
        document.footnotes.append(MarkdownFootnote(id: fnID, inlines: [.text("Footnote explanation")], lineNumber: 1))
        syncToMarkdown()
    }

    private func convertSelectedBlockTo(_ target: BlockStyleTarget) {
        guard let idx = selectedIndexOrLast() else { return }
        let block = document.blocks[idx]
        let existingInlines: [MarkdownInline]
        switch block {
        case .heading(_, _, let inlines, _), .paragraph(_, let inlines, _):
            existingInlines = inlines
        case .blockquote(_, let inner, _):
            if case .paragraph(_, let inlines, _) = inner.first {
                existingInlines = inlines
            } else {
                return
            }
        case .bulletList(_, let items, _), .orderedList(_, _, let items, _):
            existingInlines = items.first?.inlines ?? [.text("")]
        case .taskList(_, let items, _, _):
            existingInlines = items.first?.inlines ?? [.text("")]
        default:
            return
        }

        recordUndoSnapshot()
        let focusID: UUID
        switch target {
        case .paragraph:
            document.blocks[idx] = .paragraph(id: block.id, inlines: existingInlines, lineNumber: block.lineNumber)
            focusID = block.id
        case .heading(let level):
            document.blocks[idx] = .heading(id: block.id, level: level, inlines: existingInlines, lineNumber: block.lineNumber)
            focusID = block.id
        case .blockquote:
            let innerPara = MarkdownBlock.paragraph(inlines: existingInlines, lineNumber: block.lineNumber)
            document.blocks[idx] = .blockquote(id: block.id, blocks: [innerPara], lineNumber: block.lineNumber)
            focusID = innerPara.id
        case .bulletList:
            let item = MarkdownListItem(inlines: existingInlines)
            document.blocks[idx] = .bulletList(id: block.id, items: [item], lineNumber: block.lineNumber)
            focusID = item.id
        case .orderedList:
            let item = MarkdownListItem(inlines: existingInlines)
            document.blocks[idx] = .orderedList(id: block.id, start: 1, items: [item], lineNumber: block.lineNumber)
            focusID = item.id
        case .taskList:
            let item = MarkdownTaskItem(isChecked: false, inlines: existingInlines, lineNumber: block.lineNumber)
            document.blocks[idx] = .taskList(id: block.id, items: [item], showProgress: settings.syntaxExtensions.allowsInteractiveWidgets, lineNumber: block.lineNumber)
            focusID = item.id
        }
        syncToMarkdown()
        editorController.focus(blockID: focusID, atEnd: true)
    }

    private func selectedIndexOrLast() -> Int? {
        if let selectedBlockID,
           let idx = document.blocks.firstIndex(where: { $0.id == selectedBlockID }) {
            return idx
        }
        return document.blocks.indices.last
    }

    private func resolvedLineNumber(for blockIndex: Int) -> Int {
        guard blockIndex >= 0 && blockIndex <= document.blocks.count else { return 0 }
        let prefixDoc = MarkdownDocument(
            frontmatter: document.frontmatter,
            blocks: Array(document.blocks.prefix(blockIndex))
        )
        let prefixText = MarkdownSerializer.serialize(prefixDoc, escapePlainText: true)
        let trimmed = prefixText.trimmingCharacters(in: .newlines)
        if trimmed.isEmpty { return 0 }
        return trimmed.components(separatedBy: .newlines).count + 1
    }
}

// MARK: - Helper Visual Subviews

private struct SimplifiedListBlockView: View {
    let blockID: UUID
    let isOrdered: Bool
    let startNumber: Int
    let items: [MarkdownListItem]
    let palette: TextraThemePalette
    let bodyFont: TextraPlatformFont
    let lineSpacing: CGFloat
    let controller: RichInlineEditorController
    let onRecordUndo: () -> Void
    let onChangeItems: ([MarkdownListItem]) -> Void
    let onConvertToParagraph: () -> Void
    let onMoveFocusAdjacent: (UUID, Int) -> Void
    let onFocusRow: () -> Void
    let onOpenWikilink: ((WikilinkReference) -> Void)?
    let onJumpToFootnote: ((String) -> Void)?
    let onEditInlineToken: (EditableInlineToken) -> Void
    let onOpenOutliner: (() -> Void)?
    let onSelectForOutliner: () -> Void
    let renderNestedChild: (Binding<MarkdownBlock>) -> AnyView

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.element.id) { itemIdx, item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if isOrdered {
                            Text(verbatim: "\(startNumber + itemIdx).")
                                .foregroundStyle(palette.secondaryText)
                                .monospacedDigit()
                        } else {
                            Text("reading.label")
                                .foregroundStyle(palette.accent)
                                .font(.system(size: bodyFont.pointSize, weight: .bold))
                        }

                        RichInlineTextEditor(
                            blockID: item.id,
                            inlines: Binding(
                                get: { items.indices.contains(itemIdx) ? items[itemIdx].inlines : item.inlines },
                                set: { newInlines in
                                    var updated = items
                                    guard updated.indices.contains(itemIdx) else { return }
                                    updated[itemIdx].inlines = newInlines
                                    onChangeItems(updated)
                                }
                            ),
                            placeholder: isOrdered ? "Step \(startNumber + itemIdx)" : "List item",
                            baseNSFont: bodyFont,
                            palette: palette,
                            controller: controller,
                            lineSpacing: lineSpacing,
                            allowNewlines: false,
                            onSubmitLine: {
                                onRecordUndo()
                                var updated = items
                                let newItem = MarkdownListItem(inlines: [.text("")])
                                updated.insert(newItem, at: min(updated.count, itemIdx + 1))
                                onChangeItems(updated)
                                controller.focus(blockID: newItem.id, atEnd: false)
                            },
                            onDeleteAtStart: {
                                guard MarkdownInline.plainText(from: item.inlines).isEmpty && item.children.isEmpty else { return }
                                if items.count > 1 {
                                    onRecordUndo()
                                    let focusID = itemIdx > 0 ? items[itemIdx - 1].id : items[1].id
                                    var updated = items
                                    updated.remove(at: itemIdx)
                                    onChangeItems(updated)
                                    controller.focus(blockID: focusID, atEnd: itemIdx > 0)
                                } else {
                                    onConvertToParagraph()
                                }
                            },
                            onMoveUpOut: { onMoveFocusAdjacent(item.id, -1) },
                            onMoveDownOut: { onMoveFocusAdjacent(item.id, 1) },
                            onIndent: itemIdx > 0 ? { indentItem(at: itemIdx) } : nil,
                            onFocus: onFocusRow,
                            onOpenWikilink: onOpenWikilink,
                            onJumpToFootnote: onJumpToFootnote,
                            onEditInlineToken: onEditInlineToken
                        )

                        if itemIdx > 0 {
                            Button {
                                indentItem(at: itemIdx)
                            } label: {
                                Image(systemName: "increase.indent")
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("wysiwyg.indentTab")
                        }

                        if items.count > 1 {
                            Button {
                                onRecordUndo()
                                var updated = items
                                updated.remove(at: itemIdx)
                                onChangeItems(updated)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help(isOrdered ? "Remove Step" : "Remove Item")
                        }
                    }

                    if !item.children.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(item.children.enumerated()), id: \.element.id) { childIdx, childBlock in
                                HStack(alignment: .top, spacing: 4) {
                                    renderNestedChild(Binding(
                                        get: {
                                            guard items.indices.contains(itemIdx),
                                                  items[itemIdx].children.indices.contains(childIdx) else { return childBlock }
                                            return items[itemIdx].children[childIdx]
                                        },
                                        set: { newChild in
                                            var updated = items
                                            guard updated.indices.contains(itemIdx),
                                                  updated[itemIdx].children.indices.contains(childIdx) else { return }
                                            updated[itemIdx].children[childIdx] = newChild
                                            onChangeItems(updated)
                                        }
                                    ))

                                    Button {
                                        outdentChildBlock(parentIdx: itemIdx, childIdx: childIdx)
                                    } label: {
                                        Image(systemName: "decrease.indent")
                                            .font(.caption2)
                                            .foregroundStyle(palette.secondaryText)
                                    }
                                    .buttonStyle(.plain)
                                    .help("wysiwyg.outdentToParentLevel")
                                }
                            }
                        }
                        .padding(.leading, 22)
                    }
                }
            }

            HStack(spacing: 12) {
                Button(isOrdered ? L10n.tr("wysiwyg.addStep") : L10n.tr("wysiwyg.addItem")) {
                    onRecordUndo()
                    var updated = items
                    let newItem = MarkdownListItem(inlines: [.text("")])
                    updated.append(newItem)
                    onChangeItems(updated)
                    controller.focus(blockID: newItem.id, atEnd: false)
                }
                .font(.caption)
                .buttonStyle(.borderless)

                if let onOpenOutliner {
                    Button {
                        onSelectForOutliner()
                        onOpenOutliner()
                    } label: {
                        Label("wysiwyg.openInOutliner", systemImage: "list.bullet.indent")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func indentItem(at itemIdx: Int) {
        guard itemIdx > 0, items.indices.contains(itemIdx) else { return }
        onRecordUndo()
        var updated = items
        let movingItem = updated.remove(at: itemIdx)
        let prevIdx = itemIdx - 1
        let childBlock: MarkdownBlock = isOrdered
            ? .orderedList(start: 1, items: [movingItem], lineNumber: 1)
            : .bulletList(items: [movingItem], lineNumber: 1)
        if let lastChild = updated[prevIdx].children.last {
            switch (isOrdered, lastChild) {
            case (false, .bulletList(let cid, var cItems, let cline)):
                cItems.append(movingItem)
                updated[prevIdx].children[updated[prevIdx].children.count - 1] = .bulletList(id: cid, items: cItems, lineNumber: cline)
            case (true, .orderedList(let cid, let cstart, var cItems, let cline)):
                cItems.append(movingItem)
                updated[prevIdx].children[updated[prevIdx].children.count - 1] = .orderedList(id: cid, start: cstart, items: cItems, lineNumber: cline)
            default:
                updated[prevIdx].children.append(childBlock)
            }
        } else {
            updated[prevIdx].children.append(childBlock)
        }
        onChangeItems(updated)
        controller.focus(blockID: movingItem.id, atEnd: true)
    }

    private func outdentChildBlock(parentIdx: Int, childIdx: Int) {
        guard items.indices.contains(parentIdx), items[parentIdx].children.indices.contains(childIdx) else { return }
        onRecordUndo()
        var updated = items
        let child = updated[parentIdx].children.remove(at: childIdx)
        let liftedItems: [MarkdownListItem]
        switch child {
        case .bulletList(_, let childItems, _), .orderedList(_, _, let childItems, _):
            liftedItems = childItems
        case .taskList(_, let taskItems, _, _):
            liftedItems = taskItems.map { MarkdownListItem(inlines: $0.inlines) }
        default:
            return
        }
        updated.insert(contentsOf: liftedItems, at: min(updated.count, parentIdx + 1))
        onChangeItems(updated)
        if let first = liftedItems.first {
            controller.focus(blockID: first.id, atEnd: true)
        }
    }
}

private struct SimplifiedTableBlockView: View {
    let tableID: UUID
    let headers: [[MarkdownInline]]
    let alignments: [TableColumnAlignment]
    let rows: [[[MarkdownInline]]]
    let lineNumber: Int
    let syntax: SyntaxExtensionSettings
    let evaluateFormulas: Bool
    let palette: TextraThemePalette
    let fontSize: Double
    let onUpdateTable: ([[MarkdownInline]], [TableColumnAlignment], [[[MarkdownInline]]]) -> Void
    let onOpenTableEditor: (() -> Void)?

    @State private var editingCellTarget: CellCoord?
    @State private var editingCellText: String = ""

    private struct CellCoord: Identifiable, Equatable {
        let isHeader: Bool
        let row: Int
        let col: Int
        var id: String { "\(isHeader ? "h" : "r")-\(row)-\(col)" }
    }

    private var rawGrid: [[String]] {
        rows.map { row in
            row.map { MarkdownSerializer.serializeInlines($0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Table · \(headers.count)×\(rows.count)", systemImage: "tablecells")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                if let onOpenTableEditor {
                    Button(action: onOpenTableEditor) {
                        Label("wysiwyg.editTable", systemImage: "tablecells.badge.ellipsis")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Array(headers.enumerated()), id: \.offset) { colIdx, header in
                            tableCellButton(
                                coord: CellCoord(isHeader: true, row: 0, col: colIdx),
                                inlines: header,
                                colIdx: colIdx,
                                rowIdx: -1,
                                isHeader: true
                            )
                        }
                    }

                    ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { colIdx, cell in
                                tableCellButton(
                                    coord: CellCoord(isHeader: false, row: rowIdx, col: colIdx),
                                    inlines: cell,
                                    colIdx: colIdx,
                                    rowIdx: rowIdx,
                                    isHeader: false
                                )
                            }
                        }
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .textraScrollableEdgeFade(fadeWidth: 24)
        }
        .padding(10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func tableCellButton(
        coord: CellCoord,
        inlines: [MarkdownInline],
        colIdx: Int,
        rowIdx: Int,
        isHeader: Bool
    ) -> some View {
        let rawText = MarkdownSerializer.serializeInlines(inlines)
        let isFormula = !isHeader && evaluateFormulas && rawText.trimmingCharacters(in: .whitespaces).hasPrefix("=")
        let cellBg = isHeader
            ? palette.border.opacity(0.35)
            : (rowIdx.isMultiple(of: 2) ? Color.clear : palette.border.opacity(0.18))

        Button {
            editingCellText = rawText
            editingCellTarget = coord
        } label: {
            Group {
                if isFormula {
                    let computed = AdvancedTablesEngine.evaluateCell(
                        rawText,
                        rowIndex: rowIdx,
                        colIndex: colIdx,
                        rows: rawGrid
                    )
                    Text(computed)
                        .font(.system(size: max(11, fontSize - 2), weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .help(L10n.fmt("wysiwyg.formulaClickToEdit", "\(rawText)"))
                } else {
                    Text(styledCellText(from: inlines, isHeader: isHeader))
                        .foregroundStyle(palette.primaryText)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minWidth: 96, maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(for: colIdx))
            .background(cellBg, in: Rectangle())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(
            isPresented: Binding(
                get: { editingCellTarget == coord },
                set: { if !$0 { editingCellTarget = nil } }
            )
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text(isHeader ? L10n.tr("wysiwyg.editHeaderCell") : L10n.tr("wysiwyg.editTableCell"))
                    .font(.headline)
                TextField("wysiwyg.textOrSUMAbove", text: $editingCellText)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("common.save") {
                        commitCellEdit(coord: coord, newRaw: editingCellText)
                        editingCellTarget = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(12)
            .frame(width: 240)
        }
    }

    private func commitCellEdit(coord: CellCoord, newRaw: String) {
        let trimmed = newRaw.trimmingCharacters(in: .newlines)
        let parsed = MarkdownParser.parseInlines(trimmed, lineNumber: lineNumber, syntax: syntax)
        if coord.isHeader {
            var updatedHeaders = headers
            guard updatedHeaders.indices.contains(coord.col) else { return }
            updatedHeaders[coord.col] = parsed
            onUpdateTable(updatedHeaders, alignments, rows)
        } else {
            var updatedRows = rows
            guard updatedRows.indices.contains(coord.row),
                  updatedRows[coord.row].indices.contains(coord.col) else { return }
            updatedRows[coord.row][coord.col] = parsed
            onUpdateTable(headers, alignments, updatedRows)
        }
    }

    private func alignment(for colIdx: Int) -> Alignment {
        guard colIdx < alignments.count else { return .leading }
        switch alignments[colIdx] {
        case .center: return .center
        case .right: return .trailing
        case .left, .none: return .leading
        }
    }

    private func styledCellText(from inlines: [MarkdownInline], isHeader: Bool) -> AttributedString {
        var result = AttributedString()
        let baseWeight: Font.Weight = isHeader ? .semibold : .regular
        let cellSize = max(11, fontSize - 2)
        func appendInlines(_ nodes: [MarkdownInline], bold: Bool, italic: Bool, strike: Bool, underline: Bool = false) {
            for node in nodes {
                switch node {
                case .text(let s):
                    var chunk = AttributedString(s)
                    var font = Font.system(size: cellSize, weight: bold ? .bold : baseWeight)
                    if italic { font = font.italic() }
                    chunk.font = font
                    if strike { chunk.strikethroughStyle = .single }
                    if underline { chunk.underlineStyle = .single }
                    result.append(chunk)
                case .bold(let inner):
                    appendInlines(inner, bold: true, italic: italic, strike: strike, underline: underline)
                case .italic(let inner):
                    appendInlines(inner, bold: bold, italic: true, strike: strike, underline: underline)
                case .underline(let inner):
                    appendInlines(inner, bold: bold, italic: italic, strike: strike, underline: true)
                case .strikethrough(let inner):
                    appendInlines(inner, bold: bold, italic: italic, strike: true, underline: underline)
                case .inlineCode(let code):
                    var chunk = AttributedString(code)
                    chunk.font = .system(size: cellSize, design: .monospaced)
                    chunk.foregroundColor = palette.accent
                    result.append(chunk)
                default:
                    var chunk = AttributedString(MarkdownInline.plainText(from: [node]))
                    chunk.font = .system(size: cellSize, weight: baseWeight)
                    result.append(chunk)
                }
            }
        }
        appendInlines(inlines, bold: isHeader, italic: false, strike: false)
        return result
    }
}

private struct SimplifiedTabsBlockEditor: View {
    let sections: [MarkdownTabSection]
    let palette: TextraThemePalette
    let onRecordUndo: () -> Void
    let onUpdateSections: ([MarkdownTabSection]) -> Void
    let renderNestedBlocks: (Binding<[MarkdownBlock]>) -> AnyView

    @State private var selectedIndex = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Array(sections.enumerated()), id: \.element.id) { idx, section in
                    Button {
                        withAnimation(.snappy(duration: 0.16)) { selectedIndex = idx }
                    } label: {
                        Text(section.title.isEmpty ? "Tab \(idx + 1)" : section.title)
                            .font(.caption.weight(selectedIndex == idx ? .semibold : .regular))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(selectedIndex == idx ? palette.accent.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                            .foregroundStyle(selectedIndex == idx ? palette.accent : palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    onRecordUndo()
                    var updated = sections
                    updated.append(MarkdownTabSection(title: "Tab \(updated.count + 1)", blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)]))
                    selectedIndex = updated.count - 1
                    onUpdateSections(updated)
                } label: {
                    Text(verbatim: "+ Tab")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                if sections.count > 1 {
                    Button {
                        onRecordUndo()
                        var updated = sections
                        let removeIdx = min(selectedIndex, updated.count - 1)
                        updated.remove(at: removeIdx)
                        selectedIndex = max(0, min(selectedIndex, updated.count - 1))
                        onUpdateSections(updated)
                    } label: {
                        Text(verbatim: "- Tab")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            if !sections.isEmpty {
                let safeIdx = min(selectedIndex, sections.count - 1)
                TextField("wysiwyg.tabTitle", text: Binding(
                    get: { sections[safeIdx].title },
                    set: { newTitle in
                        var updated = sections
                        updated[safeIdx].title = newTitle
                        onUpdateSections(updated)
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.caption)

                Divider()

                renderNestedBlocks(Binding(
                    get: { sections[safeIdx].blocks },
                    set: { newBlocks in
                        var updated = sections
                        updated[safeIdx].blocks = newBlocks
                        onUpdateSections(updated)
                    }
                ))
            }
        }
        .padding(10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
    }
}

private struct SimplifiedCodeBlockEditor: View {
    let language: String?
    let code: String
    let palette: TextraThemePalette
    let fontSize: Double
    let pluginContext: ReadingPluginContext?
    let onChangeLanguage: (String?) -> Void
    let onChangeCode: (String) -> Void

    @State private var showLivePreview = true

    private let languages = ["swift", "python", "json", "javascript", "bash", "markdown", "mermaid", "dataview", "tasks", "plain"]

    var body: some View {
        let currentLang = language?.lowercased() ?? "plain"
        let isMermaid = currentLang == "mermaid"
        let isDataview = currentLang == "dataview" && (pluginContext?.enabledPlugins.contains(.dataviewBases) ?? false)
        let isTasks = currentLang == "tasks" && (pluginContext?.enabledPlugins.contains(.tasks) ?? false)
        let isPreviewable = isMermaid || isDataview || isTasks

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("wysiwyg.language", selection: Binding(
                    get: { currentLang },
                    set: { newLang in
                        onChangeLanguage(newLang == "plain" ? nil : newLang)
                    }
                )) {
                    ForEach(languages, id: \.self) { lang in
                        Text(lang.uppercased()).tag(lang)
                    }
                }
                .labelsHidden()
                .frame(width: 140)

                Spacer()

                if isPreviewable {
                    Button(showLivePreview ? L10n.tr("wysiwyg.editCode") : L10n.tr("editor.submode.livePreview")) {
                        withAnimation(.snappy(duration: 0.16)) { showLivePreview.toggle() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if showLivePreview && isMermaid {
                MermaidDiagramView(source: code, palette: palette)
            } else if showLivePreview && isDataview, let ctx = pluginContext {
                DataviewQueryBlockView(
                    source: code,
                    entries: ctx.vaultEntries,
                    palette: palette,
                    onOpenNote: { ctx.onOpenNoteAtLine($0, nil) },
                    onToggleTask: { ctx.onToggleVaultTask($0) }
                )
            } else if showLivePreview && isTasks, let ctx = pluginContext {
                TasksQueryBlockView(
                    source: code,
                    entries: ctx.vaultEntries,
                    palette: palette,
                    onOpenNote: { ctx.onOpenNoteAtLine($0, $1) },
                    onToggleTask: { ctx.onToggleVaultTask($0) }
                )
            } else {
                TextEditor(text: Binding(
                    get: { code },
                    set: { onChangeCode($0) }
                ))
                .font(.system(size: max(12, fontSize - 1), design: .monospaced))
                .frame(minHeight: 80)
                .scrollContentBackground(.hidden)
            }
        }
        .padding(10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
    }
}

private struct SimplifiedEmbedBlockEditor: View {
    let reference: WikilinkReference
    let vaultRootURL: URL?
    let currentNoteRelativePath: String?
    let availableFilePaths: [String]
    let availableNoteTitles: [String]
    let syntax: SyntaxExtensionSettings
    let fontSize: Double
    let pluginContext: ReadingPluginContext
    let palette: TextraThemePalette
    let readNoteExcerpt: ((String) -> String?)?
    let onOpenNote: ((WikilinkReference) -> Void)?
    let onUpdateRawTarget: (String) -> Void

    @State private var widthInput: String = ""

    var body: some View {
        let choices = availableFilePaths.isEmpty ? availableNoteTitles : availableFilePaths
        let targetWithFragment = reference.heading.map { "\(reference.target)#\($0)" } ?? reference.target
        let resolvedRelPath = pluginContext.resolveWikilinkPath(reference.target)
            ?? VaultAssetResolver.resolveAssetRelativePath(
                targetWithFragment,
                fromNotePath: currentNoteRelativePath,
                allVaultFiles: availableFilePaths,
                vaultRootURL: vaultRootURL
            )
            ?? VaultAssetResolver.parseTargetFragment(targetWithFragment).cleanPath
        let parsedPage = VaultAssetResolver.parseTargetFragment(targetWithFragment).pageNumber
        let isImage = VaultAssetResolver.isImagePath(resolvedRelPath)
        let isPDF = VaultAssetResolver.isPDFPath(resolvedRelPath)
        let isSketch = resolvedRelPath.lowercased().hasSuffix(".textrasketch")
        let targetRawMarkdown: String? = {
            guard !isImage && !isPDF && !isSketch else { return nil }
            let lookupPath = reference.target.isEmpty ? (currentNoteRelativePath ?? "") : resolvedRelPath
            return pluginContext.readLiveNoteText(lookupPath) ?? readNoteExcerpt?(lookupPath) ?? readNoteExcerpt?(reference.target)
        }()
        let availableBlockIDs = targetRawMarkdown.map { BlockEmbedResolver.listBlockIDs(in: $0) } ?? []

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(
                    reference.blockID != nil ? "Synced Block Embed" : "Embedded Item",
                    systemImage: reference.blockID != nil ? "arrow.triangle.2.circlepath" : "photo.on.rectangle"
                )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(reference.blockID != nil ? palette.accent : palette.secondaryText)

                Spacer()

                if isImage {
                    HStack(spacing: 4) {
                        Text("wysiwyg.width")
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryText)
                        TextField("wysiwyg.auto", text: $widthInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                            .frame(width: 58)
                            .onSubmit {
                                applyImageWidth()
                            }
                    }
                } else if isPDF {
                    let currentPage = max(1, parsedPage ?? 1)
                    Stepper("Page \(currentPage)", value: Binding(
                        get: { currentPage },
                        set: { newPage in
                            onUpdateRawTarget("\(reference.target)#page=\(max(1, newPage))")
                        }
                    ), in: 1...9999)
                    .font(.caption2)
                } else if !isSketch && !availableBlockIDs.isEmpty {
                    Menu {
                        if reference.blockID != nil {
                            Button("wysiwyg.entireNote") {
                                onUpdateRawTarget(reference.target)
                            }
                            Divider()
                        }
                        ForEach(availableBlockIDs) { summary in
                            Button("^\(summary.blockID) — \(summary.preview)") {
                                onUpdateRawTarget("\(reference.target)#^\(summary.blockID)")
                            }
                        }
                    } label: {
                        Label(
                            reference.blockID.map { "^\($0)" } ?? "^Block",
                            systemImage: "number"
                        )
                        .font(.caption2)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if !choices.isEmpty {
                    Picker("wysiwyg.target", selection: Binding(
                        get: { reference.target },
                        set: { onUpdateRawTarget($0) }
                    )) {
                        Text(reference.displayText).tag(reference.target)
                        ForEach(choices, id: \.self) { choice in
                            Text(choice).tag(choice)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
            }

            if let blockID = reference.blockID, !blockID.isEmpty {
                SyncedBlockEmbedView(
                    reference: reference,
                    blockID: blockID,
                    currentNoteRelativePath: currentNoteRelativePath,
                    syntax: syntax,
                    palette: palette,
                    fontSize: fontSize,
                    vaultRootURL: vaultRootURL,
                    allVaultFilePaths: availableFilePaths,
                    resolveWikilink: { target in
                        pluginContext.resolveWikilinkPath(target)
                            ?? VaultAssetResolver.resolveAssetRelativePath(
                                target,
                                fromNotePath: currentNoteRelativePath,
                                allVaultFiles: availableFilePaths,
                                vaultRootURL: vaultRootURL
                            )
                    },
                    pluginContext: pluginContext,
                    styleOptions: ReadingStyleOptions(),
                    onOpenWikilink: { ref in
                        onOpenNote?(ref)
                    }
                )
            } else if let rootURL = vaultRootURL,
               resolvedRelPath.lowercased().hasSuffix(".textrasketch"),
               let raw = try? String(contentsOf: rootURL.appendingPathComponent(resolvedRelPath), encoding: .utf8)
            {
                FreehandSketchPreviewView(document: SketchCodec.decode(raw), palette: palette, vaultRootURL: rootURL)
            } else if isImage {
                let fileURL = vaultRootURL?.appendingPathComponent(resolvedRelPath)
                let sizeHint = VaultAssetResolver.parseImageDimensions(from: reference.alias)
                if let fileURL, let image = VaultImageCache.shared.image(at: fileURL) {
                    let _ = VaultImageDimensionsStore.shared.record(
                        size: image.size,
                        url: fileURL,
                        relativePath: resolvedRelPath
                    )
                    Image(textraPlatformImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(
                            maxWidth: sizeHint.width.map { CGFloat($0) },
                            maxHeight: sizeHint.height.map { CGFloat($0) } ?? 340
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border.opacity(0.6), lineWidth: 1))
                } else {
                    let remembered = VaultImageDimensionsStore.shared.size(
                        forURL: fileURL,
                        relativePath: resolvedRelPath
                    )
                    MissingImagePlaceholderView(
                        filename: (resolvedRelPath as NSString).lastPathComponent,
                        rememberedSize: remembered,
                        explicitWidth: sizeHint.width,
                        explicitHeight: sizeHint.height,
                        maxHeight: 340,
                        palette: palette
                    )
                }
            } else if let rootURL = vaultRootURL,
                      isPDF,
                      FileManager.default.fileExists(atPath: rootURL.appendingPathComponent(resolvedRelPath).path)
            {
                PDFPageThumbnailView(
                    fileURL: rootURL.appendingPathComponent(resolvedRelPath),
                    displayTitle: (resolvedRelPath as NSString).lastPathComponent,
                    targetPage: parsedPage,
                    palette: palette
                )
            } else if let rootURL = vaultRootURL,
                      VaultAssetResolver.isAudioPath(resolvedRelPath),
                      FileManager.default.fileExists(atPath: rootURL.appendingPathComponent(resolvedRelPath).path)
            {
                VaultAudioPlayerView(
                    fileURL: rootURL.appendingPathComponent(resolvedRelPath),
                    displayTitle: (resolvedRelPath as NSString).lastPathComponent,
                    palette: palette,
                    compact: true
                )
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .foregroundStyle(palette.accent)
                        Text(reference.displayText)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        if let onOpenNote {
                            Button("common.open") {
                                onOpenNote(reference)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }

                    if let excerpt = readNoteExcerpt?(resolvedRelPath) ?? readNoteExcerpt?(reference.target),
                       !excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        let snippet = excerpt
                            .components(separatedBy: .newlines)
                            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                            .prefix(5)
                            .joined(separator: "\n")
                        Text(snippet)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(5)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.editorBackground.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
        .onAppear {
            let hint = VaultAssetResolver.parseImageDimensions(from: reference.alias)
            widthInput = hint.width.map { String(Int($0)) } ?? ""
        }
        .onChange(of: reference.alias) { _, newAlias in
            let hint = VaultAssetResolver.parseImageDimensions(from: newAlias)
            widthInput = hint.width.map { String(Int($0)) } ?? ""
        }
    }

    private func applyImageWidth() {
        let trimmed = widthInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            onUpdateRawTarget(reference.target)
        } else if let width = Int(trimmed), width > 0 {
            onUpdateRawTarget("\(reference.target)|\(width)")
        }
    }
}

private struct HTMLBlockWYSIWYGCard: View {
    @Binding var rawHTML: String
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    let currentNoteRelativePath: String?
    let allVaultFilePaths: [String]
    let syntax: SyntaxExtensionSettings
    let onOpenWikilink: (WikilinkReference) -> Void
    let onRecordUndo: () -> Void

    @State private var isEditingCode = false

    private var detectedTagBadge: String {
        let trimmed = rawHTML.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("<!--") {
            return "HTML <!-- -->"
        }
        if let (tagName, _, _, _) = HTMLDocumentParser.parseOpeningTag(in: trimmed, at: trimmed.startIndex) {
            return "HTML <\(tagName)>"
        }
        return "HTML"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label {
                    Text(verbatim: detectedTagBadge)
                } icon: {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.accent)

                Spacer()

                Button {
                    withAnimation(.snappy(duration: 0.16)) {
                        isEditingCode.toggle()
                    }
                } label: {
                    Label(
                        isEditingCode ? L10n.tr("wysiwyg.htmlPreview") : L10n.tr("wysiwyg.htmlCode"),
                        systemImage: isEditingCode ? "eye" : "curlybraces"
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if isEditingCode {
                TextEditor(text: Binding(
                    get: { rawHTML },
                    set: { newVal in
                        onRecordUndo()
                        rawHTML = newVal
                    }
                ))
                .font(.system(size: max(12, fontSize - 1.5), design: .monospaced))
                .frame(minHeight: 88, maxHeight: 280)
                .padding(6)
                .background(palette.editorBackground, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
            } else if HTMLDocumentParser.isCompletelyInvisible(rawHTML) {
                Text(L10n.tr("wysiwyg.htmlInvisibleHint"))
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .italic()
            } else {
                NativeHTMLBlockView(
                    rawHTML: rawHTML,
                    palette: palette,
                    fontSize: fontSize,
                    vaultRootURL: vaultRootURL,
                    currentNoteRelativePath: currentNoteRelativePath,
                    allVaultFilePaths: allVaultFilePaths,
                    syntax: syntax,
                    onOpenWikilink: onOpenWikilink
                )
            }
        }
        .padding(10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
    }
}
