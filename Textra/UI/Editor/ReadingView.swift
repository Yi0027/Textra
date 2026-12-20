//
//  ReadingView.swift
//  Textra
//
//  Native SwiftUI rich renderer for MarkdownDocument supporting CommonMark, GFM tables,
//  interactive checklists, Obsidian callouts, <details>, wikilinks, embeds, and Textra extensions.
//

import SwiftUI
import ImageIO

/// Optional vault-level plugin context passed to ReadingView for live Dataview, Tasks, and synced embeds.
public struct ReadingPluginContext {
    public let vaultEntries: [IndexedNoteEntry]
    public let enabledPlugins: Set<BuiltInPluginID>
    public let blockSyncRevision: Int
    public let visitedBlockEmbedKeys: Set<String>
    public let onOpenNoteAtLine: (String, Int?) -> Void
    public let onToggleVaultTask: (VaultTask) -> Void
    public let readLiveNoteText: (String) -> String?
    public let resolveWikilinkPath: (String) -> String?
    public let onUpdateEmbeddedBlock: (String, String, String) -> Void

    public init(
        vaultEntries: [IndexedNoteEntry] = [],
        enabledPlugins: Set<BuiltInPluginID> = BuiltInPluginRegistry.defaultEnabledSet,
        blockSyncRevision: Int = 0,
        visitedBlockEmbedKeys: Set<String> = [],
        onOpenNoteAtLine: @escaping (String, Int?) -> Void = { _, _ in },
        onToggleVaultTask: @escaping (VaultTask) -> Void = { _ in },
        readLiveNoteText: @escaping (String) -> String? = { _ in nil },
        resolveWikilinkPath: @escaping (String) -> String? = { _ in nil },
        onUpdateEmbeddedBlock: @escaping (String, String, String) -> Void = { _, _, _ in }
    ) {
        self.vaultEntries = vaultEntries
        self.enabledPlugins = enabledPlugins
        self.blockSyncRevision = blockSyncRevision
        self.visitedBlockEmbedKeys = visitedBlockEmbedKeys
        self.onOpenNoteAtLine = onOpenNoteAtLine
        self.onToggleVaultTask = onToggleVaultTask
        self.readLiveNoteText = readLiveNoteText
        self.resolveWikilinkPath = resolveWikilinkPath
        self.onUpdateEmbeddedBlock = onUpdateEmbeddedBlock
    }

    func advancingRecursion(forEmbedKey key: String) -> ReadingPluginContext {
        ReadingPluginContext(
            vaultEntries: vaultEntries,
            enabledPlugins: enabledPlugins,
            blockSyncRevision: blockSyncRevision,
            visitedBlockEmbedKeys: visitedBlockEmbedKeys.union([key]),
            onOpenNoteAtLine: onOpenNoteAtLine,
            onToggleVaultTask: onToggleVaultTask,
            readLiveNoteText: readLiveNoteText,
            resolveWikilinkPath: resolveWikilinkPath,
            onUpdateEmbeddedBlock: onUpdateEmbeddedBlock
        )
    }
}

/// Visual typography and layout overrides driven by Style Settings.
public struct ReadingStyleOptions: Equatable, Sendable {
    public var fontFamily: EditorFontFamily
    public var maxWidth: Double
    public var headingScale: Double

    public init(
        fontFamily: EditorFontFamily = .system,
        maxWidth: Double = 820,
        headingScale: Double = 1.0
    ) {
        self.fontFamily = fontFamily
        self.maxWidth = maxWidth
        self.headingScale = headingScale
    }

    public init(settings: AppSettings) {
        self.fontFamily = settings.editorFontFamily
        self.maxWidth = settings.editorMaxWidth
        self.headingScale = settings.headingScale
    }
}

private extension EditorFontFamily {
    var fontDesign: Font.Design {
        switch self {
        case .system: return .default
        case .serif: return .serif
        case .rounded: return .rounded
        case .monospaced: return .monospaced
        }
    }
}

/// Renders parsed Markdown blocks cleanly with interactive checkboxes, tabs, <details>, and links.
public struct ReadingView: View {
    public let rawMarkdown: String
    public let syntax: SyntaxExtensionSettings
    public let palette: TextraThemePalette
    public let fontSize: Double
    public let vaultRootURL: URL?
    public let currentNoteRelativePath: String?
    public let allVaultFilePaths: [String]
    public let resolveWikilink: (String) -> String?
    public let scrollToLine: Int?
    public let navigationHighlightLine: Int?
    public let navigationHighlightToken: UUID?
    public let pluginContext: ReadingPluginContext
    public let styleOptions: ReadingStyleOptions
    public let onOpenWikilink: (WikilinkReference) -> Void
    public let onToggleTaskLine: (Int) -> Void

    @State private var highlightedFootnoteID: String?
    @State private var highlightedBlockLine: Int?
    @State private var lastHandledNavToken: UUID?
    @State private var footnoteRevealSignal: FootnoteRevealSignal?
    @State private var previewRenderedTemplate: Bool = false
    @State private var previewFlashcards: Bool = false
    @State private var revealedPreviewCardIDs: Set<String> = []

    public init(
        rawMarkdown: String,
        syntax: SyntaxExtensionSettings,
        palette: TextraThemePalette,
        fontSize: Double,
        vaultRootURL: URL?,
        currentNoteRelativePath: String? = nil,
        allVaultFilePaths: [String] = [],
        resolveWikilink: @escaping (String) -> String?,
        scrollToLine: Int? = nil,
        navigationHighlightLine: Int? = nil,
        navigationHighlightToken: UUID? = nil,
        pluginContext: ReadingPluginContext = ReadingPluginContext(),
        styleOptions: ReadingStyleOptions = ReadingStyleOptions(),
        onOpenWikilink: @escaping (WikilinkReference) -> Void,
        onToggleTaskLine: @escaping (Int) -> Void
    ) {
        self.rawMarkdown = rawMarkdown
        self.syntax = syntax
        self.palette = palette
        self.fontSize = fontSize
        self.vaultRootURL = vaultRootURL
        self.currentNoteRelativePath = currentNoteRelativePath
        self.allVaultFilePaths = allVaultFilePaths
        self.resolveWikilink = resolveWikilink
        self.scrollToLine = scrollToLine
        self.navigationHighlightLine = navigationHighlightLine
        self.navigationHighlightToken = navigationHighlightToken
        self.pluginContext = pluginContext
        self.styleOptions = styleOptions
        self.onOpenWikilink = onOpenWikilink
        self.onToggleTaskLine = onToggleTaskLine
    }

    public var body: some View {
        let isTemplaterFile = rawMarkdown.contains("<% tp.")
        let displayedMarkdown = (isTemplaterFile && previewRenderedTemplate)
            ? TemplaterEngine.render(rawMarkdown, noteTitle: "Preview Note", folderPath: "").renderedText
            : rawMarkdown
        let doc = MarkdownParser.parseCached(displayedMarkdown, syntax: syntax)
        let isDeckNote = doc.tags.contains { ["flashcards", "cards", "srs"].contains($0.lowercased()) }
            || rawMarkdown.lowercased().contains("#flashcards")
            || rawMarkdown.lowercased().contains("#cards")
            || rawMarkdown.lowercased().contains("#srs")
        let deckCards = isDeckNote
            ? SpacedRepetitionEngine.extractCardsFromMarkdown(displayedMarkdown, sourcePath: "preview", sourceTitle: "Deck")
            : []

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if isTemplaterFile {
                        HStack(spacing: 10) {
                            Image(systemName: "doc.badge.gearshape")
                                .foregroundStyle(palette.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("reading.templaterTemplate")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.primaryText)
                                Text(previewRenderedTemplate
                                     ? "Showing evaluated preview for sample note"
                                     : "Raw template tags preserved — preview evaluated output anytime")
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryText)
                            }
                            Spacer()
                            Button(previewRenderedTemplate ? L10n.tr("reading.showRawTags") : L10n.tr("reading.previewRendered")) {
                                withAnimation(.snappy(duration: 0.18)) {
                                    previewRenderedTemplate.toggle()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(palette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(palette.accent.opacity(0.28), lineWidth: 1)
                        )
                    }

                    if !deckCards.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "rectangle.stack.badge.play")
                                .foregroundStyle(palette.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L10n.fmt("reading.flashcardsDeckCards", "\(deckCards.count)"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.primaryText)
                                Text(previewFlashcards
                                     ? "Click any card to flip between question and answer"
                                     : "Interactive SM-2 deck detected — preview cards cleanly here")
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryText)
                            }
                            Spacer()
                            if previewFlashcards {
                                Button(revealedPreviewCardIDs.count == deckCards.count ? L10n.tr("reading.hideAll") : L10n.tr("reading.revealAll")) {
                                    withAnimation(.snappy(duration: 0.18)) {
                                        if revealedPreviewCardIDs.count == deckCards.count {
                                            revealedPreviewCardIDs.removeAll()
                                        } else {
                                            revealedPreviewCardIDs = Set(deckCards.map(\.id))
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Button(previewFlashcards ? L10n.tr("reading.showNote") : L10n.tr("reading.previewCards")) {
                                withAnimation(.snappy(duration: 0.18)) {
                                    previewFlashcards.toggle()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(palette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(palette.accent.opacity(0.28), lineWidth: 1)
                        )
                    }

                    if !doc.frontmatter.isEmpty {
                        PropertiesBarView(properties: doc.frontmatter, palette: palette)
                    }

                    if previewFlashcards && !deckCards.isEmpty {
                        FlashcardsDeckPreviewList(
                            cards: deckCards,
                            revealedIDs: $revealedPreviewCardIDs,
                            palette: palette,
                            fontSize: fontSize,
                            syntax: syntax,
                            onOpenWikilink: onOpenWikilink
                        )
                    } else {
                        let documentStyleSheet: HTMLStyleSheet = {
                            var sheet = HTMLStyleSheet()
                            for block in doc.blocks {
                                if case .htmlBlock(_, let rawHTML, _) = block,
                                   rawHTML.lowercased().contains("<style") {
                                    sheet.merge(HTMLStyleSheet.parse(fromHTML: rawHTML))
                                }
                            }
                            return sheet
                        }()
                        let visibleBlocks = doc.blocks.filter { block in
                            if case .paragraph(_, let inlines, _) = block,
                               BlockEmbedResolver.standaloneBlockID(from: inlines) != nil {
                                return false
                            }
                            if case .htmlBlock(_, let rawHTML, _) = block,
                               HTMLDocumentParser.isCompletelyInvisible(rawHTML) {
                                return false
                            }
                            return true
                        }
                        ForEach(visibleBlocks) { block in
                            let isBlockHighlighted = highlightedBlockLine == block.lineNumber
                            let isEmbedBlock: Bool = {
                                if case .embed = block { return true }
                                return false
                            }()
                            MarkdownBlockView(
                                block: block,
                                palette: palette,
                                fontSize: fontSize,
                                vaultRootURL: vaultRootURL,
                                currentNoteRelativePath: currentNoteRelativePath,
                                allVaultFilePaths: allVaultFilePaths,
                                resolveWikilink: resolveWikilink,
                                syntax: syntax,
                                pluginContext: pluginContext,
                                styleOptions: styleOptions,
                                styleSheet: documentStyleSheet,
                                footnoteRevealSignal: footnoteRevealSignal,
                                onOpenWikilink: onOpenWikilink,
                                onToggleTaskLine: onToggleTaskLine,
                                onJumpToFootnote: { footnoteID in
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        proxy.scrollTo("footnote-def-\(footnoteID)", anchor: .center)
                                    }
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        highlightedFootnoteID = footnoteID
                                    }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                        if highlightedFootnoteID == footnoteID {
                                            withAnimation(.easeOut(duration: 0.3)) {
                                                highlightedFootnoteID = nil
                                            }
                                        }
                                    }
                                },
                                onJumpToAnchor: { rawAnchor in
                                    guard let targetLine = resolveAnchorTargetLine(rawAnchor, in: doc) else {
                                        return
                                    }
                                    let matchedLine = matchingBlockLine(for: targetLine, in: doc.blocks) ?? targetLine
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        proxy.scrollTo(matchedLine, anchor: .top)
                                    }
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        highlightedBlockLine = matchedLine
                                    }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                        if highlightedBlockLine == matchedLine {
                                            withAnimation(.easeOut(duration: 0.3)) {
                                                highlightedBlockLine = nil
                                            }
                                        }
                                    }
                                }
                            )
                            .padding(.horizontal, isBlockHighlighted ? 8 : 0)
                            .padding(.vertical, isBlockHighlighted ? 5 : 0)
                            .frame(maxWidth: isBlockHighlighted ? .infinity : nil, alignment: .leading)
                            .background(
                                isBlockHighlighted ? palette.accent.opacity(isEmbedBlock ? 0.14 : 0.20) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(
                                        isBlockHighlighted ? palette.accent : Color.clear,
                                        lineWidth: isEmbedBlock ? 2.5 : 1.0
                                    )
                            )
                            .animation(.easeInOut(duration: 0.25), value: highlightedBlockLine)
                            .id(block.lineNumber)
                        }

                        if !doc.footnotes.isEmpty {
                            FootnotesSectionView(
                                footnotes: doc.footnotes,
                                palette: palette,
                                fontSize: fontSize,
                                highlightedFootnoteID: highlightedFootnoteID,
                                onOpenWikilink: onOpenWikilink,
                                onJumpToAnchor: { rawAnchor in
                                    guard let targetLine = resolveAnchorTargetLine(rawAnchor, in: doc) else {
                                        return
                                    }
                                    let matchedLine = matchingBlockLine(for: targetLine, in: doc.blocks) ?? targetLine
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        proxy.scrollTo(matchedLine, anchor: .top)
                                    }
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        highlightedBlockLine = matchedLine
                                    }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                        if highlightedBlockLine == matchedLine {
                                            withAnimation(.easeOut(duration: 0.3)) {
                                                highlightedBlockLine = nil
                                            }
                                        }
                                    }
                                },
                                onJumpBackToReference: { footnoteID in
                                    if let refLine = firstLineContainingFootnoteRef(footnoteID, in: doc.blocks) {
                                        footnoteRevealSignal = FootnoteRevealSignal(footnoteID: footnoteID, token: UUID())
                                        withAnimation(.easeInOut(duration: 0.25)) {
                                            proxy.scrollTo(refLine, anchor: .center)
                                        }
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            highlightedBlockLine = refLine
                                        }
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                            if highlightedBlockLine == refLine {
                                                withAnimation(.easeOut(duration: 0.3)) {
                                                    highlightedBlockLine = nil
                                                }
                                            }
                                        }
                                    }
                                }
                            )
                        }
                    }
                }
                #if os(iOS)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 96)
                #else
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
                #endif
                .frame(maxWidth: styleOptions.maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .fontDesign(styleOptions.fontFamily.fontDesign)
            }
            .background(palette.editorBackground)
            .onAppear {
                triggerNavigationHighlightIfNeeded(blocks: doc.blocks, proxy: proxy)
                if navigationHighlightLine == nil, let targetLine = scrollToLine, targetLine > 1 {
                    let matched = matchingBlockLine(for: targetLine, in: doc.blocks) ?? targetLine
                    DispatchQueue.main.async {
                        proxy.scrollTo(matched, anchor: .top)
                    }
                }
            }
            .onChange(of: navigationHighlightToken) { _, _ in
                triggerNavigationHighlightIfNeeded(blocks: doc.blocks, proxy: proxy)
            }
            .onChange(of: scrollToLine) { _, targetLine in
                guard let targetLine else { return }
                let matched = matchingBlockLine(for: targetLine, in: doc.blocks) ?? targetLine
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(matched, anchor: .center)
                }
            }
        }
    }

    private func triggerNavigationHighlightIfNeeded(blocks: [MarkdownBlock], proxy: ScrollViewProxy) {
        guard let token = navigationHighlightToken, token != lastHandledNavToken else { return }
        lastHandledNavToken = token
        guard let targetLine = navigationHighlightLine,
              let matchedLine = matchingBlockLine(for: targetLine, in: blocks)
        else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(matchedLine, anchor: .center)
            }
            withAnimation(.easeInOut(duration: 0.2)) {
                highlightedBlockLine = matchedLine
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.55) {
            if highlightedBlockLine == matchedLine && lastHandledNavToken == token {
                withAnimation(.easeOut(duration: 0.3)) {
                    highlightedBlockLine = nil
                }
            }
        }
    }

    private func resolveAnchorTargetLine(_ rawAnchor: String, in doc: MarkdownDocument) -> Int? {
        let stripped = rawAnchor.trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutHash = stripped.hasPrefix("#") ? String(stripped.dropFirst()) : stripped
        let decoded = (withoutHash.removingPercentEncoding ?? withoutHash).trimmingCharacters(in: .whitespacesAndNewlines)
        if decoded.hasPrefix("^") {
            let blockID = String(decoded.dropFirst())
            if let slice = BlockEmbedResolver.extractBlock(blockID: blockID, from: rawMarkdown, syntax: syntax) {
                return slice.contentLineRange.lowerBound + 1
            }
        }
        if let headingLine = MarkdownParser.findHeadingLine(matchingAnchor: rawAnchor, in: doc.headings) {
            return headingLine
        }
        if !decoded.isEmpty {
            for block in doc.blocks {
                if case .htmlBlock(_, let rawHTML, let lineNumber) = block,
                   rawHTML.lowercased().contains("id="),
                   htmlFragmentContainsElementID(HTMLDocumentParser.parseFragment(rawHTML), targetID: decoded) {
                    return lineNumber
                }
            }
        }
        return nil
    }

    private func htmlFragmentContainsElementID(_ nodes: [HTMLNode], targetID: String) -> Bool {
        for node in nodes {
            if case .element(let el) = node {
                if let elID = el.attribute("id")?.trimmingCharacters(in: .whitespacesAndNewlines),
                   elID.caseInsensitiveCompare(targetID) == .orderedSame {
                    return true
                }
                if htmlFragmentContainsElementID(el.children, targetID: targetID) {
                    return true
                }
            }
        }
        return false
    }

    private func matchingBlockLine(for targetLine: Int, in blocks: [MarkdownBlock]) -> Int? {
        if let exact = blocks.first(where: { $0.lineNumber == targetLine }) {
            return exact.lineNumber
        }
        return blocks.last(where: { $0.lineNumber <= targetLine })?.lineNumber ?? blocks.first?.lineNumber
    }

    private func firstLineContainingFootnoteRef(_ targetID: String, in blocks: [MarkdownBlock]) -> Int? {
        for block in blocks {
            if blockContainsFootnoteRef(block, targetID: targetID) {
                return block.lineNumber
            }
        }
        return nil
    }
}

struct FootnoteRevealSignal: Equatable {
    let footnoteID: String
    let token: UUID
}

private func blockContainsFootnoteRef(_ block: MarkdownBlock, targetID: String) -> Bool {
    switch block {
    case .heading(_, _, let inlines, _), .paragraph(_, let inlines, _):
        return inlinesContainFootnoteRef(inlines, targetID: targetID)
    case .bulletList(_, let items, _), .orderedList(_, _, let items, _):
        return items.contains {
            inlinesContainFootnoteRef($0.inlines, targetID: targetID)
                || $0.children.contains { blockContainsFootnoteRef($0, targetID: targetID) }
        }
    case .taskList(_, let items, _, _):
        return items.contains { inlinesContainFootnoteRef($0.inlines, targetID: targetID) }
    case .blockquote(_, let inner, _), .callout(_, _, _, _, _, let inner, _), .details(_, _, _, let inner, _):
        return inner.contains { blockContainsFootnoteRef($0, targetID: targetID) }
    case .columns(_, let cols, _):
        return cols.contains { col in col.contains { blockContainsFootnoteRef($0, targetID: targetID) } }
    case .tabs(_, let sections, _):
        return sections.contains { sec in sec.blocks.contains { blockContainsFootnoteRef($0, targetID: targetID) } }
    case .table(_, let headers, _, let rows, _):
        return headers.contains { inlinesContainFootnoteRef($0, targetID: targetID) }
            || rows.contains { row in row.contains { inlinesContainFootnoteRef($0, targetID: targetID) } }
    default:
        return false
    }
}

private func inlinesContainFootnoteRef(_ inlines: [MarkdownInline], targetID: String) -> Bool {
    for inline in inlines {
        switch inline {
        case .footnoteRef(let id) where id == targetID:
            return true
        case .bold(let inner), .italic(let inner), .underline(let inner), .strikethrough(let inner),
             .highlight(_, let inner), .superscript(let inner), .subscriptText(let inner),
             .styledHTML(_, _, let inner):
            if inlinesContainFootnoteRef(inner, targetID: targetID) { return true }
        default:
            continue
        }
    }
    return false
}

// MARK: - YAML Frontmatter Summary Bar

private struct PropertiesBarView: View {
    let properties: [YAMLProperty]
    let palette: TextraThemePalette
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(properties) { prop in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(prop.key)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryText)
                            .frame(width: 110, alignment: .leading)
                        Text(prop.value)
                            .font(.caption)
                            .foregroundStyle(palette.primaryText)
                            .textSelection(.enabled)
                        Spacer()
                    }
                }
            }
            .padding(.top, 6)
        } label: {
            Label("Properties (\(properties.count))", systemImage: "list.bullet.rectangle")
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.secondaryText)
        }
        .padding(10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Block View

struct MarkdownBlockView: View {
    let block: MarkdownBlock
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    var currentNoteRelativePath: String? = nil
    var allVaultFilePaths: [String] = []
    let resolveWikilink: (String) -> String?
    var syntax: SyntaxExtensionSettings = .allEnabled
    var pluginContext: ReadingPluginContext = ReadingPluginContext()
    var styleOptions: ReadingStyleOptions = ReadingStyleOptions()
    var styleSheet: HTMLStyleSheet = HTMLStyleSheet()
    var footnoteRevealSignal: FootnoteRevealSignal? = nil
    let onOpenWikilink: (WikilinkReference) -> Void
    let onToggleTaskLine: (Int) -> Void
    var onJumpToFootnote: ((String) -> Void)? = nil
    var onJumpToAnchor: ((String) -> Void)? = nil

    var body: some View {
        switch block {
        case .heading(_, let level, let inlines, _):
            let displayInlines = MarkdownParser.strippingHeadingCustomAnchor(from: inlines)
            InlineRichTextView(
                inlines: displayInlines,
                palette: palette,
                baseFont: headingFont(level: level),
                styleSheet: styleSheet,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )
            .padding(.top, level == 1 ? 10 : 6)

        case .paragraph(_, let inlines, _):
            if pluginContext.enabledPlugins.contains(.drawingFlashcards),
               let flashcard = ParsedInlineFlashcard.parse(from: inlines) {
                InlineFlashcardBlockView(
                    flashcard: flashcard,
                    palette: palette,
                    fontSize: fontSize,
                    styleSheet: styleSheet,
                    onOpenWikilink: onOpenWikilink,
                    onJumpToFootnote: onJumpToFootnote,
                    onJumpToAnchor: onJumpToAnchor
                )
            } else {
                InlineRichTextView(
                    inlines: inlines,
                    palette: palette,
                    baseFont: .system(size: fontSize),
                    styleSheet: styleSheet,
                    onOpenWikilink: onOpenWikilink,
                    onJumpToFootnote: onJumpToFootnote,
                    onJumpToAnchor: onJumpToAnchor
                )
            }

        case .bulletList(_, let items, _):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("reading.label")
                                .foregroundStyle(palette.accent)
                                .font(.system(size: fontSize, weight: .bold))
                            InlineRichTextView(
                                inlines: item.inlines,
                                palette: palette,
                                baseFont: .system(size: fontSize),
                                onOpenWikilink: onOpenWikilink,
                                onJumpToFootnote: onJumpToFootnote,
                                onJumpToAnchor: onJumpToAnchor
                            )
                        }
                        if !item.children.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(item.children) { child in
                                    AnyView(MarkdownBlockView(
                                        block: child,
                                        palette: palette,
                                        fontSize: fontSize,
                                        vaultRootURL: vaultRootURL,
                                        currentNoteRelativePath: currentNoteRelativePath,
                                        allVaultFilePaths: allVaultFilePaths,
                                        resolveWikilink: resolveWikilink,
                                        syntax: syntax,
                                        pluginContext: pluginContext,
                                        styleOptions: styleOptions,
                                        styleSheet: styleSheet,
                                        footnoteRevealSignal: footnoteRevealSignal,
                                        onOpenWikilink: onOpenWikilink,
                                        onToggleTaskLine: onToggleTaskLine,
                                        onJumpToFootnote: onJumpToFootnote,
                                        onJumpToAnchor: onJumpToAnchor
                                    ))
                                }
                            }
                            .padding(.leading, 18)
                        }
                    }
                }
            }
            .padding(.leading, 8)

        case .orderedList(_, let start, let items, _):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: "\(start + idx).")
                                .foregroundStyle(palette.secondaryText)
                                .font(.system(size: fontSize, weight: .medium))
                                .monospacedDigit()
                            InlineRichTextView(
                                inlines: item.inlines,
                                palette: palette,
                                baseFont: .system(size: fontSize),
                                onOpenWikilink: onOpenWikilink,
                                onJumpToFootnote: onJumpToFootnote,
                                onJumpToAnchor: onJumpToAnchor
                            )
                        }
                        if !item.children.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(item.children) { child in
                                    AnyView(MarkdownBlockView(
                                        block: child,
                                        palette: palette,
                                        fontSize: fontSize,
                                        vaultRootURL: vaultRootURL,
                                        currentNoteRelativePath: currentNoteRelativePath,
                                        allVaultFilePaths: allVaultFilePaths,
                                        resolveWikilink: resolveWikilink,
                                        syntax: syntax,
                                        pluginContext: pluginContext,
                                        styleOptions: styleOptions,
                                        styleSheet: styleSheet,
                                        footnoteRevealSignal: footnoteRevealSignal,
                                        onOpenWikilink: onOpenWikilink,
                                        onToggleTaskLine: onToggleTaskLine,
                                        onJumpToFootnote: onJumpToFootnote,
                                        onJumpToAnchor: onJumpToAnchor
                                    ))
                                }
                            }
                            .padding(.leading, 20)
                        }
                    }
                }
            }
            .padding(.leading, 8)

        case .taskList(_, let items, let showProgress, _):
            VStack(alignment: .leading, spacing: 8) {
                if showProgress && items.count > 1 {
                    let doneCount = items.filter(\.isChecked).count
                    let ratio = Double(doneCount) / Double(items.count)
                    HStack(spacing: 8) {
                        ProgressView(value: ratio)
                            .tint(palette.accent)
                        Text(verbatim: "\(doneCount)/\(items.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Button {
                            onToggleTaskLine(item.lineNumber)
                        } label: {
                            Image(systemName: item.isChecked ? "checkmark.square.fill" : "square")
                                .foregroundStyle(item.isChecked ? palette.accent : palette.secondaryText)
                        }
                        .buttonStyle(.plain)

                        InlineRichTextView(
                            inlines: item.inlines,
                            palette: palette,
                            baseFont: .system(size: fontSize),
                            strikethroughOverride: item.isChecked,
                            onOpenWikilink: onOpenWikilink,
                            onJumpToFootnote: onJumpToFootnote,
                            onJumpToAnchor: onJumpToAnchor
                        )
                        .opacity(item.isChecked ? 0.65 : 1.0)
                    }
                }
            }
            .padding(.leading, 4)

        case .blockquote(_, let innerBlocks, _):
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(palette.accent.opacity(0.6))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(innerBlocks) { inner in
                        MarkdownBlockView(
                            block: inner,
                            palette: palette,
                            fontSize: fontSize,
                            vaultRootURL: vaultRootURL,
                            currentNoteRelativePath: currentNoteRelativePath,
                            allVaultFilePaths: allVaultFilePaths,
                            resolveWikilink: resolveWikilink,
                            syntax: syntax,
                            pluginContext: pluginContext,
                            styleOptions: styleOptions,
                            styleSheet: styleSheet,
                            footnoteRevealSignal: footnoteRevealSignal,
                            onOpenWikilink: onOpenWikilink,
                            onToggleTaskLine: onToggleTaskLine,
                            onJumpToFootnote: onJumpToFootnote,
                            onJumpToAnchor: onJumpToAnchor
                        )
                    }
                }
                .padding(.leading, 12)
            }
            .padding(.vertical, 2)

        case .callout(_, let type, let title, let foldable, let defaultCollapsed, let innerBlocks, _):
            CalloutBlockView(
                type: type,
                title: title,
                foldable: foldable,
                defaultCollapsed: defaultCollapsed,
                blocks: innerBlocks,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                resolveWikilink: resolveWikilink,
                syntax: syntax,
                footnoteRevealSignal: footnoteRevealSignal,
                onOpenWikilink: onOpenWikilink,
                onToggleTaskLine: onToggleTaskLine,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case .codeBlock(_, let language, let code, _):
            let lowerLang = language?.lowercased()
            if lowerLang == "mermaid" {
                MermaidDiagramView(source: code, palette: palette)
            } else if lowerLang == "dataview" && pluginContext.enabledPlugins.contains(.dataviewBases) {
                DataviewQueryBlockView(
                    source: code,
                    entries: pluginContext.vaultEntries,
                    palette: palette,
                    onOpenNote: { path in pluginContext.onOpenNoteAtLine(path, nil) },
                    onToggleTask: { task in pluginContext.onToggleVaultTask(task) }
                )
            } else if lowerLang == "tasks" && pluginContext.enabledPlugins.contains(.tasks) {
                TasksQueryBlockView(
                    source: code,
                    entries: pluginContext.vaultEntries,
                    palette: palette,
                    onOpenNote: { path, line in pluginContext.onOpenNoteAtLine(path, line) },
                    onToggleTask: { task in pluginContext.onToggleVaultTask(task) }
                )
            } else {
                CodeBlockView(language: language, code: code, palette: palette, fontSize: fontSize)
            }

        case .table(_, let headers, let alignments, let rows, _):
            MarkdownTableView(
                headers: headers,
                alignments: alignments,
                rows: rows,
                palette: palette,
                fontSize: fontSize,
                evaluateFormulas: pluginContext.enabledPlugins.contains(.outlinerTablesQuickAdd),
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case .horizontalRule:
            Divider()
                .padding(.vertical, 6)

        case .details(_, let summary, let isOpen, let innerBlocks, _):
            DetailsBlockView(
                summary: summary,
                initialOpen: isOpen,
                blocks: innerBlocks,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                resolveWikilink: resolveWikilink,
                syntax: syntax,
                pluginContext: pluginContext,
                styleOptions: styleOptions,
                styleSheet: styleSheet,
                footnoteRevealSignal: footnoteRevealSignal,
                onOpenWikilink: onOpenWikilink,
                onToggleTaskLine: onToggleTaskLine,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case .htmlBlock(_, let rawHTML, _):
            NativeHTMLBlockView(
                rawHTML: rawHTML,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case .columns(_, let columns, _):
            HStack(alignment: .top, spacing: 16) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, columnBlocks in
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(columnBlocks) { inner in
                            MarkdownBlockView(
                                block: inner,
                                palette: palette,
                                fontSize: fontSize,
                                vaultRootURL: vaultRootURL,
                                currentNoteRelativePath: currentNoteRelativePath,
                                allVaultFilePaths: allVaultFilePaths,
                                resolveWikilink: resolveWikilink,
                                syntax: syntax,
                                pluginContext: pluginContext,
                                styleOptions: styleOptions,
                                styleSheet: styleSheet,
                                footnoteRevealSignal: footnoteRevealSignal,
                                onOpenWikilink: onOpenWikilink,
                                onToggleTaskLine: onToggleTaskLine,
                                onJumpToFootnote: onJumpToFootnote,
                                onJumpToAnchor: onJumpToAnchor
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                }
            }

        case .tabs(_, let sections, _):
            TabbedBlockView(
                sections: sections,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                resolveWikilink: resolveWikilink,
                syntax: syntax,
                pluginContext: pluginContext,
                styleOptions: styleOptions,
                styleSheet: styleSheet,
                footnoteRevealSignal: footnoteRevealSignal,
                onOpenWikilink: onOpenWikilink,
                onToggleTaskLine: onToggleTaskLine,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case .progressBar(_, let label, let percentage, _):
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if let label {
                        Text(label)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.primaryText)
                    }
                    Spacer()
                    Text(verbatim: "\(Int(percentage.rounded()))%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(palette.accent)
                }
                ProgressView(value: percentage, total: 100)
                    .tint(palette.accent)
            }
            .padding(12)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))

        case .mathBlock(_, let latex, _):
            LaTeXMathView(latex: latex, isDisplay: true, palette: palette, fontSize: fontSize)

        case .embed(_, let reference, _):
            EmbedBlockView(
                reference: reference,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                resolveWikilink: resolveWikilink,
                syntax: syntax,
                pluginContext: pluginContext,
                styleOptions: styleOptions,
                onOpenWikilink: onOpenWikilink
            )
        }
    }

    private func headingFont(level: Int) -> Font {
        let scale = styleOptions.headingScale
        switch level {
        case 1: return .system(size: (fontSize + 13) * scale, weight: .bold)
        case 2: return .system(size: (fontSize + 8) * scale, weight: .bold)
        case 3: return .system(size: (fontSize + 5) * scale, weight: .semibold)
        case 4: return .system(size: (fontSize + 2) * scale, weight: .semibold)
        case 5: return .system(size: (fontSize + 1) * scale, weight: .medium)
        default: return .system(size: fontSize * scale, weight: .medium)
        }
    }
}

// MARK: - Subviews

private struct CalloutBlockView: View {
    let type: String
    let title: String
    let foldable: Bool
    let defaultCollapsed: Bool
    let blocks: [MarkdownBlock]
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    let resolveWikilink: (String) -> String?
    var syntax: SyntaxExtensionSettings = .allEnabled
    var footnoteRevealSignal: FootnoteRevealSignal? = nil
    let onOpenWikilink: (WikilinkReference) -> Void
    let onToggleTaskLine: (Int) -> Void
    var onJumpToFootnote: ((String) -> Void)? = nil
    var onJumpToAnchor: ((String) -> Void)? = nil

    @State private var isExpanded: Bool

    init(
        type: String,
        title: String,
        foldable: Bool,
        defaultCollapsed: Bool,
        blocks: [MarkdownBlock],
        palette: TextraThemePalette,
        fontSize: Double,
        vaultRootURL: URL?,
        resolveWikilink: @escaping (String) -> String?,
        syntax: SyntaxExtensionSettings = .allEnabled,
        footnoteRevealSignal: FootnoteRevealSignal? = nil,
        onOpenWikilink: @escaping (WikilinkReference) -> Void,
        onToggleTaskLine: @escaping (Int) -> Void,
        onJumpToFootnote: ((String) -> Void)? = nil,
        onJumpToAnchor: ((String) -> Void)? = nil
    ) {
        self.type = type
        self.title = title
        self.foldable = foldable
        self.defaultCollapsed = defaultCollapsed
        self.blocks = blocks
        self.palette = palette
        self.fontSize = fontSize
        self.vaultRootURL = vaultRootURL
        self.resolveWikilink = resolveWikilink
        self.syntax = syntax
        self.footnoteRevealSignal = footnoteRevealSignal
        self.onOpenWikilink = onOpenWikilink
        self.onToggleTaskLine = onToggleTaskLine
        self.onJumpToFootnote = onJumpToFootnote
        self.onJumpToAnchor = onJumpToAnchor
        _isExpanded = State(initialValue: !defaultCollapsed)
    }

    var body: some View {
        let style = calloutStyle(for: type)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: style.icon)
                    .foregroundStyle(style.color)
                Text(title)
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(style.color)
                Spacer()
                if foldable {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(style.color)
                    }
                    .buttonStyle(.plain)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if foldable {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isExpanded.toggle()
                    }
                }
            }

            if isExpanded && !blocks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(blocks) { inner in
                        MarkdownBlockView(
                            block: inner,
                            palette: palette,
                            fontSize: fontSize,
                            vaultRootURL: vaultRootURL,
                            resolveWikilink: resolveWikilink,
                            syntax: syntax,
                            footnoteRevealSignal: footnoteRevealSignal,
                            onOpenWikilink: onOpenWikilink,
                            onToggleTaskLine: onToggleTaskLine,
                            onJumpToFootnote: onJumpToFootnote,
                            onJumpToAnchor: onJumpToAnchor
                        )
                    }
                }
            }
        }
        .padding(12)
        .background(style.color.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(style.color.opacity(0.25), lineWidth: 1)
        )
        .onAppear { revealIfNeeded(for: footnoteRevealSignal) }
        .onChange(of: footnoteRevealSignal) { _, newSignal in revealIfNeeded(for: newSignal) }
    }

    private func revealIfNeeded(for signal: FootnoteRevealSignal?) {
        guard let signal, !isExpanded,
              blocks.contains(where: { blockContainsFootnoteRef($0, targetID: signal.footnoteID) }) else {
            return
        }
        withAnimation(.easeInOut(duration: 0.15)) {
            isExpanded = true
        }
    }

    private func calloutStyle(for type: String) -> (icon: String, color: Color) {
        switch type {
        case "tip", "hint": return ("flame.fill", .teal)
        case "warning", "caution": return ("exclamationmark.triangle.fill", .orange)
        case "danger", "error": return ("xmark.octagon.fill", .red)
        case "success", "check", "done": return ("checkmark.circle.fill", .green)
        case "question", "help": return ("questionmark.circle.fill", .yellow)
        case "example": return ("list.bullet.indent", .purple)
        case "quote": return ("quote.opening", .gray)
        default: return ("info.circle.fill", .blue)
        }
    }
}

private struct DetailsBlockView: View {
    let summary: String
    let blocks: [MarkdownBlock]
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    var currentNoteRelativePath: String? = nil
    var allVaultFilePaths: [String] = []
    let resolveWikilink: (String) -> String?
    var syntax: SyntaxExtensionSettings = .allEnabled
    var pluginContext: ReadingPluginContext = ReadingPluginContext()
    var styleOptions: ReadingStyleOptions = ReadingStyleOptions()
    var styleSheet: HTMLStyleSheet = HTMLStyleSheet()
    var footnoteRevealSignal: FootnoteRevealSignal? = nil
    let onOpenWikilink: (WikilinkReference) -> Void
    let onToggleTaskLine: (Int) -> Void
    var onJumpToFootnote: ((String) -> Void)? = nil
    var onJumpToAnchor: ((String) -> Void)? = nil

    @State private var isExpanded: Bool

    init(
        summary: String,
        initialOpen: Bool,
        blocks: [MarkdownBlock],
        palette: TextraThemePalette,
        fontSize: Double,
        vaultRootURL: URL?,
        currentNoteRelativePath: String? = nil,
        allVaultFilePaths: [String] = [],
        resolveWikilink: @escaping (String) -> String?,
        syntax: SyntaxExtensionSettings = .allEnabled,
        pluginContext: ReadingPluginContext = ReadingPluginContext(),
        styleOptions: ReadingStyleOptions = ReadingStyleOptions(),
        styleSheet: HTMLStyleSheet = HTMLStyleSheet(),
        footnoteRevealSignal: FootnoteRevealSignal? = nil,
        onOpenWikilink: @escaping (WikilinkReference) -> Void,
        onToggleTaskLine: @escaping (Int) -> Void,
        onJumpToFootnote: ((String) -> Void)? = nil,
        onJumpToAnchor: ((String) -> Void)? = nil
    ) {
        self.summary = summary
        self.blocks = blocks
        self.palette = palette
        self.fontSize = fontSize
        self.vaultRootURL = vaultRootURL
        self.currentNoteRelativePath = currentNoteRelativePath
        self.allVaultFilePaths = allVaultFilePaths
        self.resolveWikilink = resolveWikilink
        self.syntax = syntax
        self.pluginContext = pluginContext
        self.styleOptions = styleOptions
        self.styleSheet = styleSheet
        self.footnoteRevealSignal = footnoteRevealSignal
        self.onOpenWikilink = onOpenWikilink
        self.onToggleTaskLine = onToggleTaskLine
        self.onJumpToFootnote = onJumpToFootnote
        self.onJumpToAnchor = onJumpToAnchor
        _isExpanded = State(initialValue: initialOpen)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(blocks) { inner in
                    MarkdownBlockView(
                        block: inner,
                        palette: palette,
                        fontSize: fontSize,
                        vaultRootURL: vaultRootURL,
                        currentNoteRelativePath: currentNoteRelativePath,
                        allVaultFilePaths: allVaultFilePaths,
                        resolveWikilink: resolveWikilink,
                        syntax: syntax,
                        pluginContext: pluginContext,
                        styleOptions: styleOptions,
                        styleSheet: styleSheet,
                        footnoteRevealSignal: footnoteRevealSignal,
                        onOpenWikilink: onOpenWikilink,
                        onToggleTaskLine: onToggleTaskLine,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                }
            }
            .padding(.top, 8)
        } label: {
            InlineRichTextView(
                inlines: MarkdownParser.parseInlines(summary, syntax: syntax),
                palette: palette,
                baseFont: .system(size: fontSize, weight: .semibold),
                styleSheet: styleSheet,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )
        }
        .padding(12)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.border, lineWidth: 1)
        )
        .onAppear { revealIfNeeded(for: footnoteRevealSignal) }
        .onChange(of: footnoteRevealSignal) { _, newSignal in revealIfNeeded(for: newSignal) }
    }

    private func revealIfNeeded(for signal: FootnoteRevealSignal?) {
        guard let signal, !isExpanded,
              blocks.contains(where: { blockContainsFootnoteRef($0, targetID: signal.footnoteID) }) else {
            return
        }
        withAnimation(.easeInOut(duration: 0.15)) {
            isExpanded = true
        }
    }
}

private struct TabbedBlockView: View {
    let sections: [MarkdownTabSection]
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    var currentNoteRelativePath: String? = nil
    var allVaultFilePaths: [String] = []
    let resolveWikilink: (String) -> String?
    var syntax: SyntaxExtensionSettings = .allEnabled
    var pluginContext: ReadingPluginContext = ReadingPluginContext()
    var styleOptions: ReadingStyleOptions = ReadingStyleOptions()
    var styleSheet: HTMLStyleSheet = HTMLStyleSheet()
    var footnoteRevealSignal: FootnoteRevealSignal? = nil
    let onOpenWikilink: (WikilinkReference) -> Void
    let onToggleTaskLine: (Int) -> Void
    var onJumpToFootnote: ((String) -> Void)? = nil
    var onJumpToAnchor: ((String) -> Void)? = nil

    @State private var selectedIndex = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !sections.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { idx, section in
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                selectedIndex = idx
                            }
                        } label: {
                            Text(section.title)
                                .font(.subheadline.weight(selectedIndex == idx ? .semibold : .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    selectedIndex == idx ? palette.accent.opacity(0.18) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7)
                                )
                                .foregroundStyle(selectedIndex == idx ? palette.accent : palette.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                Divider()
                let safeIndex = min(selectedIndex, sections.count - 1)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(sections[safeIndex].blocks) { inner in
                        MarkdownBlockView(
                            block: inner,
                            palette: palette,
                            fontSize: fontSize,
                            vaultRootURL: vaultRootURL,
                            currentNoteRelativePath: currentNoteRelativePath,
                            allVaultFilePaths: allVaultFilePaths,
                            resolveWikilink: resolveWikilink,
                            syntax: syntax,
                            pluginContext: pluginContext,
                            styleOptions: styleOptions,
                            styleSheet: styleSheet,
                            footnoteRevealSignal: footnoteRevealSignal,
                            onOpenWikilink: onOpenWikilink,
                            onToggleTaskLine: onToggleTaskLine,
                            onJumpToFootnote: onJumpToFootnote,
                            onJumpToAnchor: onJumpToAnchor
                        )
                    }
                }
            }
        }
        .padding(12)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.border, lineWidth: 1)
        )
        .onAppear { revealTabIfNeeded(for: footnoteRevealSignal) }
        .onChange(of: footnoteRevealSignal) { _, newSignal in
            revealTabIfNeeded(for: newSignal)
        }
    }

    private func revealTabIfNeeded(for signal: FootnoteRevealSignal?) {
        guard let signal else { return }
        if let targetIdx = sections.firstIndex(where: { sec in
            sec.blocks.contains { blockContainsFootnoteRef($0, targetID: signal.footnoteID) }
        }), selectedIndex != targetIdx {
            withAnimation(.snappy(duration: 0.18)) {
                selectedIndex = targetIdx
            }
        }
    }
}

private struct CodeBlockView: View {
    let language: String?
    let code: String
    let palette: TextraThemePalette
    let fontSize: Double

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text((language?.isEmpty == false ? language! : "code").uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Button {
                    TextraPasteboard.copyString(code)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        copied = false
                    }
                } label: {
                    Label(copied ? L10n.tr("reading.copied") : L10n.tr("reading.copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(palette.border.opacity(0.5))

            ScrollView(.horizontal, showsIndicators: true) {
                Text(highlightedCode)
                    .font(.system(size: max(12, fontSize - 1.5), design: .monospaced))
                    .fontDesign(.monospaced)
                    .textSelection(.enabled)
                    .padding(12)
            }
        }
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.border, lineWidth: 1)
        )
    }

    private var highlightedCode: AttributedString {
        var attr = AttributedString(code)
        attr.foregroundColor = palette.primaryText

        let keywords = [
            "func", "struct", "class", "enum", "let", "var", "if", "else", "for", "while",
            "return", "import", "public", "private", "def", "async", "await", "const", "switch", "case", "guard"
        ]
        for kw in keywords {
            highlightPattern("\\b\(kw)\\b", color: palette.accent, in: &attr, source: code)
        }
        highlightPattern("\"(?:\\\\.|[^\"])*\"", color: .orange, in: &attr, source: code)
        highlightPattern("//[^\\n]*", color: .gray, in: &attr, source: code)
        highlightPattern("#[^\\n]*", color: .gray, in: &attr, source: code)
        return attr
    }

    private func highlightPattern(_ pattern: String, color: Color, in attr: inout AttributedString, source: String) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let nsRange = NSRange(source.startIndex..<source.endIndex, in: source)
        for match in regex.matches(in: source, range: nsRange) {
            if let swiftRange = Range(match.range, in: source),
               let lower = AttributedString.Index(swiftRange.lowerBound, within: attr),
               let upper = AttributedString.Index(swiftRange.upperBound, within: attr) {
                attr[lower..<upper].foregroundColor = color
            }
        }
    }
}

private struct MarkdownTableView: View {
    let headers: [[MarkdownInline]]
    let alignments: [TableColumnAlignment]
    let rows: [[[MarkdownInline]]]
    let palette: TextraThemePalette
    let fontSize: Double
    var evaluateFormulas: Bool = true
    let onOpenWikilink: (WikilinkReference) -> Void
    var onJumpToFootnote: ((String) -> Void)? = nil
    var onJumpToAnchor: ((String) -> Void)? = nil

    var body: some View {
        let rawGrid = rows.map { row in
            row.map { MarkdownInline.plainText(from: $0) }
        }

        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { colIdx, cell in
                        InlineRichTextView(
                            inlines: cell,
                            palette: palette,
                            baseFont: .system(size: fontSize - 1, weight: .semibold),
                            onOpenWikilink: onOpenWikilink,
                            onJumpToFootnote: onJumpToFootnote,
                            onJumpToAnchor: onJumpToAnchor
                        )
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(minWidth: 110, maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(for: colIdx))
                        .background(palette.cardBackground, in: Rectangle())
                    }
                }

                Divider()

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    let rowBg = rowIdx.isMultiple(of: 2) ? Color.clear : palette.cardBackground.opacity(0.45)
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { colIdx, cell in
                            let rawText = colIdx < rawGrid[rowIdx].count ? rawGrid[rowIdx][colIdx] : ""
                            let isFormula = evaluateFormulas && rawText.trimmingCharacters(in: .whitespaces).hasPrefix("=")
                            Group {
                                if isFormula {
                                    let computed = AdvancedTablesEngine.evaluateCell(
                                        rawText,
                                        rowIndex: rowIdx,
                                        colIndex: colIdx,
                                        rows: rawGrid
                                    )
                                    Text(computed)
                                        .font(.system(size: fontSize - 1, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .help(L10n.fmt("reading.formula", "\(rawText)"))
                                } else {
                                    InlineRichTextView(
                                        inlines: cell,
                                        palette: palette,
                                        baseFont: .system(size: fontSize - 1),
                                        onOpenWikilink: onOpenWikilink,
                                        onJumpToFootnote: onJumpToFootnote,
                                        onJumpToAnchor: onJumpToAnchor
                                    )
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .frame(minWidth: 110, maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(for: colIdx))
                            .background(rowBg, in: Rectangle())
                        }
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(palette.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .textraScrollableEdgeFade(fadeWidth: 24)
    }

    private func alignment(for colIdx: Int) -> Alignment {
        guard colIdx < alignments.count else { return .leading }
        switch alignments[colIdx] {
        case .center: return .center
        case .right: return .trailing
        case .left, .none: return .leading
        }
    }
}

private struct EmbedBlockView: View {
    let reference: WikilinkReference
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    var currentNoteRelativePath: String? = nil
    var allVaultFilePaths: [String] = []
    let resolveWikilink: (String) -> String?
    var syntax: SyntaxExtensionSettings = .allEnabled
    var pluginContext: ReadingPluginContext = ReadingPluginContext()
    var styleOptions: ReadingStyleOptions = ReadingStyleOptions()
    var styleSheet: HTMLStyleSheet = HTMLStyleSheet()
    let onOpenWikilink: (WikilinkReference) -> Void

    var body: some View {
        let targetWithFragment = reference.heading.map { "\(reference.target)#\($0)" } ?? reference.target
        let parsedTarget = VaultAssetResolver.parseTargetFragment(targetWithFragment)
        let resolvedRelPath = VaultAssetResolver.resolveAssetRelativePath(
            targetWithFragment,
            fromNotePath: currentNoteRelativePath,
            allVaultFiles: allVaultFilePaths,
            vaultRootURL: vaultRootURL
        ) ?? parsedTarget.cleanPath
        let sizeHint = VaultAssetResolver.parseImageDimensions(from: reference.alias)

        if let blockID = reference.blockID, !blockID.isEmpty {
            SyncedBlockEmbedView(
                reference: reference,
                blockID: blockID,
                currentNoteRelativePath: currentNoteRelativePath,
                syntax: syntax,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                allVaultFilePaths: allVaultFilePaths,
                resolveWikilink: resolveWikilink,
                pluginContext: pluginContext,
                styleOptions: styleOptions,
                onOpenWikilink: onOpenWikilink
            )
        } else if let rootURL = vaultRootURL,
           let sketchDoc = loadVaultSketch(rootURL: rootURL, target: resolvedRelPath) {
            VStack(alignment: .leading, spacing: 6) {
                Label(reference.displayText, systemImage: "pencil.and.outline")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                FreehandSketchPreviewView(document: sketchDoc, palette: palette, vaultRootURL: rootURL)
            }
        } else if VaultAssetResolver.isImagePath(resolvedRelPath) {
            let fileURL = vaultRootURL?.appendingPathComponent(resolvedRelPath)
            if let rootURL = vaultRootURL,
               let image = loadVaultImage(rootURL: rootURL, target: resolvedRelPath) {
                let _ = VaultImageDimensionsStore.shared.record(
                    size: TextraImageLoader.pixelSize(of: image),
                    url: fileURL,
                    relativePath: resolvedRelPath
                )
                Button {
                    onOpenWikilink(WikilinkReference(
                        raw: reference.raw,
                        target: resolvedRelPath,
                        isEmbed: true,
                        lineNumber: reference.lineNumber
                    ))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Image(textraPlatformImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(
                                maxWidth: sizeHint.width.map { CGFloat($0) },
                                maxHeight: sizeHint.height.map { CGFloat($0) } ?? 420
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(palette.border.opacity(0.6), lineWidth: 1)
                            )
                        if let alias = reference.alias, !alias.isEmpty, sizeHint.width == nil {
                            Text(alias)
                                .font(.caption)
                                .foregroundStyle(palette.secondaryText)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(L10n.fmt("reading.open", "\((resolvedRelPath as NSString).lastPathComponent)"))
            } else {
                let remembered = VaultImageDimensionsStore.shared.size(
                    forURL: fileURL,
                    relativePath: resolvedRelPath
                )
                VStack(alignment: .leading, spacing: 4) {
                    MissingImagePlaceholderView(
                        filename: (resolvedRelPath as NSString).lastPathComponent,
                        rememberedSize: remembered,
                        explicitWidth: sizeHint.width,
                        explicitHeight: sizeHint.height,
                        maxHeight: 420,
                        palette: palette
                    )
                    if let alias = reference.alias, !alias.isEmpty, sizeHint.width == nil {
                        Text(alias)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
            }
        } else if let rootURL = vaultRootURL,
                  VaultAssetResolver.isPDFPath(resolvedRelPath),
                  FileManager.default.fileExists(atPath: rootURL.appendingPathComponent(resolvedRelPath).path) {
            Button {
                onOpenWikilink(WikilinkReference(
                    raw: reference.raw,
                    target: resolvedRelPath,
                    heading: reference.heading,
                    isEmbed: true,
                    lineNumber: reference.lineNumber
                ))
            } label: {
                PDFPageThumbnailView(
                    fileURL: rootURL.appendingPathComponent(resolvedRelPath),
                    displayTitle: (resolvedRelPath as NSString).lastPathComponent,
                    targetPage: parsedTarget.pageNumber,
                    palette: palette
                )
            }
            .buttonStyle(.plain)
            .help(L10n.fmt("reading.open", "\((resolvedRelPath as NSString).lastPathComponent)"))
        } else if let rootURL = vaultRootURL,
                  VaultAssetResolver.isAudioPath(resolvedRelPath),
                  FileManager.default.fileExists(atPath: rootURL.appendingPathComponent(resolvedRelPath).path) {
            VaultAudioPlayerView(
                fileURL: rootURL.appendingPathComponent(resolvedRelPath),
                displayTitle: (resolvedRelPath as NSString).lastPathComponent,
                palette: palette,
                compact: true
            )
        } else {
            Button {
                onOpenWikilink(reference)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .foregroundStyle(palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.fmt("reading.embeddedNote", "\(reference.displayText)"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.primaryText)
                        if let resolved = resolveWikilink(reference.target) {
                            Text(resolved)
                                .font(.caption)
                                .foregroundStyle(palette.secondaryText)
                        }
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(12)
                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(palette.border, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func loadVaultImage(rootURL: URL, target: String) -> TextraPlatformImage? {
        guard VaultAssetResolver.isImagePath(target) else { return nil }
        let direct = rootURL.appendingPathComponent(target)
        return VaultImageCache.shared.image(at: direct)
    }

    private func loadVaultSketch(rootURL: URL, target: String) -> SketchDocument? {
        guard target.lowercased().hasSuffix(".textrasketch") else { return nil }
        let direct = rootURL.appendingPathComponent(target)
        guard let raw = try? String(contentsOf: direct, encoding: .utf8) else { return nil }
        return SketchCodec.decode(raw)
    }
}

/// Bounded in-memory image cache that downsamples large vault images on decode.
@MainActor
final class VaultImageCache {
    static let shared = VaultImageCache()

    private let cache: NSCache<NSString, TextraPlatformImage> = {
        let c = NSCache<NSString, TextraPlatformImage>()
        c.countLimit = 32
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()

    func image(at url: URL) -> TextraPlatformImage? {
        let mtime = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date)?.timeIntervalSince1970 ?? 0
        let key = "\(url.path)|\(mtime)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        if let decoded = TextraImageLoader.decodeImage(at: url, maxPixelSize: 1600) {
            let size = TextraImageLoader.pixelSize(of: decoded)
            VaultImageDimensionsStore.shared.record(size: size, url: url)
            let estimatedCost = max(1, Int(size.width * size.height * 4))
            cache.setObject(decoded, forKey: key, cost: estimatedCost)
            return decoded
        }
        return nil
    }
}

// MARK: - Rich Inline Text Renderer

public struct InlineRichTextView: View {
    let inlines: [MarkdownInline]
    let palette: TextraThemePalette
    let baseFont: Font
    var strikethroughOverride: Bool = false
    var styleSheet: HTMLStyleSheet = HTMLStyleSheet()
    var foregroundColorOverride: Color? = nil
    var singleLine: Bool = false
    let onOpenWikilink: (WikilinkReference) -> Void
    var onJumpToFootnote: ((String) -> Void)? = nil
    var onJumpToAnchor: ((String) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var parentOpenURL

    public var body: some View {
        let hasBlink = !reduceMotion && Self.inlinesContainBlink(inlines)
        let scrollSingleLine = !singleLine && Self.shouldRenderSingleLineScrollable(inlines)
        Group {
            if hasBlink {
                TimelineView(.periodic(from: .now, by: 0.65)) { context in
                    let tick = Int((context.date.timeIntervalSinceReferenceDate / 0.65).rounded(.down))
                    renderedText(blinkVisible: tick.isMultiple(of: 2), scrollSingleLine: scrollSingleLine)
                }
            } else {
                renderedText(blinkVisible: true, scrollSingleLine: scrollSingleLine)
            }
        }
    }

    @ViewBuilder
    private func renderedText(blinkVisible: Bool, scrollSingleLine: Bool) -> some View {
        if singleLine {
            styledText(blinkVisible: blinkVisible)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        } else if scrollSingleLine {
            ScrollView(.horizontal, showsIndicators: false) {
                styledText(blinkVisible: blinkVisible)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .textraScrollableEdgeFade(fadeWidth: 18)
        } else {
            styledText(blinkVisible: blinkVisible)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func styledText(blinkVisible: Bool) -> some View {
        Text(buildAttributedString(blinkVisible: blinkVisible))
            .font(baseFont)
            .foregroundStyle(foregroundColorOverride ?? palette.primaryText)
            .textSelection(.enabled)
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == "textra-anchor",
                   let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                       .queryItems?
                       .first(where: { $0.name == "target" })?
                       .value,
                   !target.isEmpty
                {
                    onJumpToAnchor?(target)
                    return .handled
                }
                if url.scheme == nil, url.path.isEmpty, let fragment = url.fragment, !fragment.isEmpty {
                    onJumpToAnchor?(fragment)
                    return .handled
                }
                if url.scheme == "textra-file-link" {
                    let rawDest = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?
                        .first(where: { $0.name == "raw" })?
                        .value ?? ""
                    if !rawDest.isEmpty {
                        let ref = Self.makeFileLinkReference(from: rawDest)
                        onOpenWikilink(ref)
                        return .handled
                    }
                }
                if url.scheme == nil, !url.path.isEmpty {
                    let ref = Self.makeFileLinkReference(from: url.absoluteString)
                    onOpenWikilink(ref)
                    return .handled
                }
                if url.scheme == "textra-footnote",
                   let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                       .queryItems?
                       .first(where: { $0.name == "id" })?
                       .value,
                   !id.isEmpty
                {
                    onJumpToFootnote?(id)
                    return .handled
                }
                if url.scheme == "textra-wikilink" {
                    let queryRaw = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?
                        .first(where: { $0.name == "raw" })?
                        .value
                    let fallbackPath = (url.host ?? "") + url.path
                    let raw = (queryRaw ?? fallbackPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
                    if !raw.isEmpty {
                        let ref = MarkdownParser.parseWikilinkInner(raw, raw: "[[\(raw)]]", isEmbed: false, lineNumber: 1)
                        onOpenWikilink(ref)
                        return .handled
                    }
                }
                parentOpenURL(url)
                return .handled
            })
    }

    private static func makeLinkURL(from rawDestination: String) -> URL? {
        let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("#") {
            var comps = URLComponents()
            comps.scheme = "textra-anchor"
            comps.host = "jump"
            comps.queryItems = [URLQueryItem(name: "target", value: String(trimmed.dropFirst()))]
            return comps.url
        }
        if let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty {
            return url
        }
        var comps = URLComponents()
        comps.scheme = "textra-file-link"
        comps.host = "open"
        comps.queryItems = [URLQueryItem(name: "raw", value: trimmed)]
        return comps.url
    }

    private static func makeFileLinkReference(from rawDestination: String) -> WikilinkReference {
        let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
        let pathPart: String
        let fragmentPart: String?
        if let hashIndex = trimmed.firstIndex(of: "#") {
            pathPart = String(trimmed[..<hashIndex])
            let frag = String(trimmed[trimmed.index(after: hashIndex)...])
            fragmentPart = frag.isEmpty ? nil : frag
        } else {
            pathPart = trimmed
            fragmentPart = nil
        }
        let decodedPath = pathPart.removingPercentEncoding ?? pathPart
        return WikilinkReference(
            raw: "[[\(trimmed)]]",
            target: decodedPath,
            heading: fragmentPart,
            alias: nil,
            isEmbed: false,
            lineNumber: 1
        )
    }

    private static func shouldRenderSingleLineScrollable(_ nodes: [MarkdownInline]) -> Bool {
        let stripped = BlockEmbedResolver.strippingTrailingBlockID(from: nodes)
        let meaningful = stripped.filter { node in
            if case .text(let s) = node {
                return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return true
        }
        guard !meaningful.isEmpty else { return false }

        if meaningful.allSatisfy({
            if case .styledHTML(let tag, _, _) = $0 { return tag == "nobr" }
            return false
        }) {
            return true
        }

        let hasSoftBreak = meaningful.contains {
            if case .softBreak = $0 { return true }
            return false
        }
        if !hasSoftBreak {
            return containsLongNobr(meaningful)
        }
        return false
    }

    private static func containsLongNobr(_ nodes: [MarkdownInline]) -> Bool {
        for node in nodes {
            switch node {
            case .styledHTML(let tag, _, let children):
                if tag == "nobr", MarkdownInline.plainText(from: children).count >= 28 {
                    return true
                }
                if containsLongNobr(children) { return true }
            case .bold(let inner), .italic(let inner), .underline(let inner), .strikethrough(let inner),
                 .highlight(_, let inner), .superscript(let inner), .subscriptText(let inner):
                if containsLongNobr(inner) { return true }
            default:
                continue
            }
        }
        return false
    }

    private static func inlinesContainBlink(_ nodes: [MarkdownInline]) -> Bool {
        for node in nodes {
            switch node {
            case .styledHTML(let tag, _, let children):
                if tag == "blink" || inlinesContainBlink(children) { return true }
            case .bold(let inner), .italic(let inner), .underline(let inner), .strikethrough(let inner),
                 .highlight(_, let inner), .superscript(let inner), .subscriptText(let inner):
                if inlinesContainBlink(inner) { return true }
            default:
                continue
            }
        }
        return false
    }

    private func buildAttributedString(blinkVisible: Bool) -> AttributedString {
        let displayInlines = BlockEmbedResolver.strippingTrailingBlockID(from: inlines)
        return renderInlines(displayInlines, bold: false, italic: false, strike: strikethroughOverride, underline: false, blinkVisible: blinkVisible)
    }

    private func renderInlines(_ nodes: [MarkdownInline], bold: Bool, italic: Bool, strike: Bool, underline: Bool = false, blinkVisible: Bool = true) -> AttributedString {
        var output = AttributedString()
        for node in nodes {
            switch node {
            case .text(let s):
                var part = AttributedString(HTMLDocumentParser.decodeEntities(s))
                if bold { part.inlinePresentationIntent = .stronglyEmphasized }
                if italic {
                    part.inlinePresentationIntent = bold ? [.stronglyEmphasized, .emphasized] : .emphasized
                }
                if strike { part.strikethroughStyle = .single }
                if underline { part.underlineStyle = .single }
                output.append(part)

            case .bold(let inner):
                output.append(renderInlines(inner, bold: true, italic: italic, strike: strike, underline: underline, blinkVisible: blinkVisible))

            case .italic(let inner):
                output.append(renderInlines(inner, bold: bold, italic: true, strike: strike, underline: underline, blinkVisible: blinkVisible))

            case .underline(let inner):
                output.append(renderInlines(inner, bold: bold, italic: italic, strike: strike, underline: true, blinkVisible: blinkVisible))

            case .strikethrough(let inner):
                output.append(renderInlines(inner, bold: bold, italic: italic, strike: true, underline: underline, blinkVisible: blinkVisible))

            case .inlineCode(let code):
                var part = AttributedString(" \(code) ")
                part.font = .system(.body, design: .monospaced)
                part.backgroundColor = palette.cardBackground
                part.foregroundColor = palette.accent
                output.append(part)

            case .highlight(let colorName, let inner):
                var part = renderInlines(inner, bold: bold, italic: italic, strike: strike, underline: underline, blinkVisible: blinkVisible)
                part.backgroundColor = TextraThemePalette.semanticColor(named: colorName).opacity(0.32)
                output.append(part)

            case .superscript(let inner):
                var part = renderInlines(inner, bold: bold, italic: italic, strike: strike, underline: underline, blinkVisible: blinkVisible)
                part.baselineOffset = 5
                part.font = .caption
                output.append(part)

            case .subscriptText(let inner):
                var part = renderInlines(inner, bold: bold, italic: italic, strike: strike, underline: underline, blinkVisible: blinkVisible)
                part.baselineOffset = -4
                part.font = .caption
                output.append(part)

            case .keyboard(let key):
                var part = AttributedString(" \(key) ")
                part.font = .system(.caption, design: .monospaced).weight(.semibold)
                part.backgroundColor = palette.border
                output.append(part)

            case .badge(let colorName, let label):
                var part = AttributedString(" \(label) ")
                part.font = .caption.weight(.semibold)
                let color = TextraThemePalette.semanticColor(named: colorName)
                part.backgroundColor = color.opacity(0.22)
                part.foregroundColor = color
                output.append(part)

            case .wikilink(let ref):
                var part = AttributedString(ref.displayText)
                part.foregroundColor = palette.wikilink
                part.underlineStyle = .single
                let innerPayload = ref.raw
                    .replacingOccurrences(of: "![[", with: "")
                    .replacingOccurrences(of: "[[", with: "")
                    .replacingOccurrences(of: "]]", with: "")
                var comps = URLComponents()
                comps.scheme = "textra-wikilink"
                comps.host = "open"
                comps.queryItems = [URLQueryItem(name: "raw", value: innerPayload)]
                if let url = comps.url {
                    part.link = url
                }
                output.append(part)

            case .markdownLink(let label, let destination):
                let trimmedDest = destination.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedURL = Self.makeLinkURL(from: trimmedDest)
                var part = AttributedString(label)
                part.foregroundColor = palette.wikilink
                part.underlineStyle = .single
                if let resolvedURL {
                    part.link = resolvedURL
                }
                output.append(part)

                let lowerDest = trimmedDest.lowercased()
                if lowerDest.hasPrefix("http://") || lowerDest.hasPrefix("https://") || lowerDest.hasPrefix("mailto:") {
                    var badge = AttributedString(" ↗")
                    badge.font = .caption.weight(.semibold)
                    badge.foregroundColor = palette.wikilink.opacity(0.85)
                    if let resolvedURL {
                        badge.link = resolvedURL
                    }
                    output.append(badge)
                }

            case .footnoteRef(let id):
                var part = AttributedString("[\(id)]")
                part.baselineOffset = 5
                part.font = .caption2.weight(.semibold)
                part.foregroundColor = palette.accent
                var comps = URLComponents()
                comps.scheme = "textra-footnote"
                comps.host = "def"
                comps.queryItems = [URLQueryItem(name: "id", value: id)]
                if let url = comps.url {
                    part.link = url
                }
                output.append(part)

            case .inlineMath(let latex):
                var part = AttributedString(" \(LaTeXParser.plainUnicodePreview(latex)) ")
                part.font = .system(.body, design: .serif).italic()
                part.foregroundColor = palette.primaryText
                part.backgroundColor = palette.cardBackground
                output.append(part)

            case .tag(let tag):
                var part = AttributedString(" #\(tag) ")
                part.font = .caption.weight(.medium)
                part.foregroundColor = palette.accent
                part.backgroundColor = palette.accent.opacity(0.14)
                output.append(part)

            case .styledHTML(let tag, let attributes, let children):
                output.append(renderStyledHTMLInline(tag: tag, attributes: attributes, children: children, bold: bold, italic: italic, strike: strike, underline: underline, blinkVisible: blinkVisible))

            case .inlineHTMLVoid(let tag, let attributes):
                if tag == "!--" {
                    continue
                } else if tag == "wbr" {
                    output.append(AttributedString("\u{200B}"))
                } else if tag == "img" {
                    let alt = attributes["alt"] ?? attributes["src"] ?? "image"
                    var badge = AttributedString(" [🖼 \(alt)] ")
                    badge.font = .caption.weight(.medium)
                    badge.foregroundColor = palette.accent
                    badge.backgroundColor = palette.cardBackground
                    output.append(badge)
                } else if tag == "input" {
                    let type = (attributes["type"] ?? "text").lowercased()
                    if type == "hidden" { continue }
                    let symbol = type == "checkbox"
                        ? (attributes["checked"] != nil ? "☑" : "☐")
                        : (type == "radio" ? (attributes["checked"] != nil ? "◉" : "○") : "[\(attributes["value"] ?? attributes["placeholder"] ?? type)]")
                    var part = AttributedString(" \(symbol) ")
                    part.foregroundColor = palette.accent
                    output.append(part)
                }

            case .softBreak:
                output.append(AttributedString("\n"))
            }
        }
        return output
    }

    private func renderStyledHTMLInline(
        tag: String,
        attributes: [String: String],
        children: [MarkdownInline],
        bold: Bool,
        italic: Bool,
        strike: Bool,
        underline: Bool,
        blinkVisible: Bool = true
    ) -> AttributedString {
        if HTMLTagCatalog.invisibleTags.contains(tag) || tag == "rp" {
            return AttributedString()
        }

        let probeNode = HTMLTagNode(tag: tag, attributes: attributes)
        let resolvedCSS = styleSheet.resolvedStyle(for: probeNode)
        if resolvedCSS.isHidden {
            return AttributedString()
        }

        var nextBold = resolvedCSS.isBold ?? bold
        var nextItalic = resolvedCSS.isItalic ?? italic
        var nextStrike = resolvedCSS.isStrikethrough ?? strike
        var nextUnderline = resolvedCSS.isUnderline ?? underline

        switch tag {
        case "b", "strong": nextBold = true
        case "i", "em", "cite", "dfn", "var": nextItalic = true
        case "s", "del", "strike": nextStrike = true
        case "u", "ins": nextUnderline = true
        default: break
        }

        var part = renderInlines(children, bold: nextBold, italic: nextItalic, strike: nextStrike, underline: nextUnderline, blinkVisible: blinkVisible)

        switch tag {
        case "q":
            part = AttributedString("“") + part + AttributedString("”")
        case "rt":
            part = AttributedString(" (") + part + AttributedString(")")
            part.font = .caption2
            part.baselineOffset = 4
            part.foregroundColor = palette.secondaryText
        case "small", "sub":
            part.font = .caption
            if tag == "sub" { part.baselineOffset = -4 }
        case "sup":
            part.font = .caption
            part.baselineOffset = 5
        case "big":
            part.font = .title3
        case "code", "tt", "samp":
            part.font = .system(.body, design: .monospaced)
            part.backgroundColor = palette.cardBackground
            part.foregroundColor = palette.accent
        case "kbd":
            part.font = .system(.caption, design: .monospaced).weight(.semibold)
            part.backgroundColor = palette.border
        case "mark":
            part.backgroundColor = TextraThemePalette.semanticColor(named: nil).opacity(0.32)
        case "abbr", "acronym":
            part.underlineStyle = Text.LineStyle(pattern: .dot, color: palette.accent)
            if let title = attributes["title"], !title.isEmpty {
                var hint = AttributedString(" (\(title))")
                hint.font = .caption
                hint.foregroundColor = palette.secondaryText
                part += hint
            }
        case "bdo":
            if let dir = attributes["dir"]?.lowercased() {
                if dir == "rtl" {
                    part = AttributedString("\u{202E}") + part + AttributedString("\u{202C}")
                } else if dir == "ltr" {
                    part = AttributedString("\u{202D}") + part + AttributedString("\u{202C}")
                }
            }
        case "nobr":
            var nonBreaking = AttributedString()
            for run in part.runs {
                let rawSegment = String(part[run.range].characters)
                    .replacingOccurrences(of: " ", with: "\u{00A0}")
                    .replacingOccurrences(of: "-", with: "\u{2011}")
                    .replacingOccurrences(of: "\u{2010}", with: "\u{2011}")
                var segment = AttributedString(rawSegment)
                segment.setAttributes(run.attributes)
                nonBreaking.append(segment)
            }
            part = nonBreaking
        case "blink":
            part.foregroundColor = palette.accent.opacity(blinkVisible ? 1.0 : 0.12)
            part.inlinePresentationIntent = .emphasized
        case "time", "data":
            part.foregroundColor = palette.secondaryText
        case "button":
            part.font = .caption.weight(.semibold)
            part.backgroundColor = palette.accent.opacity(0.16)
            part.foregroundColor = palette.accent
        case "progress", "meter":
            let v = attributes["value"] ?? "0"
            let m = attributes["max"] ?? "1"
            var badge = AttributedString(" [\(v)/\(m)] ")
            badge.font = .caption.monospacedDigit()
            badge.foregroundColor = palette.accent
            badge.backgroundColor = palette.cardBackground
            return badge
        case "a":
            part.foregroundColor = palette.wikilink
            part.underlineStyle = .single
            if let href = attributes["href"]?.trimmingCharacters(in: .whitespacesAndNewlines), !href.isEmpty,
               let url = Self.makeLinkURL(from: href) {
                part.link = url
            }
        default:
            break
        }

        // Apply CSS & legacy colors/fonts last so explicit inline styling overrides defaults
        if let fg = HTMLColorResolver.color(from: resolvedCSS.textColor) {
            part.foregroundColor = fg
        }
        if let bg = HTMLColorResolver.color(from: resolvedCSS.backgroundColor) {
            part.backgroundColor = bg
        }
        if let pt = resolvedCSS.fontSizePt {
            var font: Font = .system(size: pt)
            if resolvedCSS.fontFamily?.lowercased().contains("mono") == true {
                font = .system(size: pt, design: .monospaced)
            } else if resolvedCSS.fontFamily?.lowercased().contains("serif") == true {
                font = .system(size: pt, design: .serif)
            }
            part.font = font
        }
        return part
    }
}

private struct FootnotesSectionView: View {
    let footnotes: [MarkdownFootnote]
    let palette: TextraThemePalette
    let fontSize: Double
    let highlightedFootnoteID: String?
    let onOpenWikilink: (WikilinkReference) -> Void
    var onJumpToAnchor: ((String) -> Void)? = nil
    let onJumpBackToReference: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
                .padding(.top, 8)
            Text("reading.footnotes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.secondaryText)

            ForEach(footnotes) { footnote in
                let isHighlighted = highlightedFootnoteID == footnote.id
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Button {
                        onJumpBackToReference(footnote.id)
                    } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: "[\(footnote.id)]")
                                .font(.caption.monospaced().weight(.semibold))
                            Image(systemName: "arrow.uturn.up")
                                .font(.caption2)
                        }
                        .foregroundStyle(palette.accent)
                    }
                    .buttonStyle(.plain)
                    .help("reading.jumpBackToReference")

                    InlineRichTextView(
                        inlines: footnote.inlines,
                        palette: palette,
                        baseFont: .system(size: max(12, fontSize - 2)),
                        onOpenWikilink: onOpenWikilink,
                        onJumpToAnchor: onJumpToAnchor
                    )
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    isHighlighted ? palette.accent.opacity(0.20) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7)
                )
                .animation(.easeInOut(duration: 0.25), value: isHighlighted)
                .id("footnote-def-\(footnote.id)")
            }
        }
        .padding(.top, 6)
    }
}

// MARK: - Inline Flashcards & Deck Preview

private struct ParsedInlineFlashcard: Equatable {
    let question: [MarkdownInline]
    let answer: [MarkdownInline]
    let isBidirectional: Bool

    static func parse(from inlines: [MarkdownInline]) -> ParsedInlineFlashcard? {
        if let match = splitBySeparator(":::", bidirectional: true, inlines: inlines) {
            return match
        }
        if let match = splitBySeparator("::", bidirectional: false, inlines: inlines) {
            return match
        }
        if let match = splitByQuestionLine(inlines: inlines) {
            return match
        }
        return nil
    }

    private static func splitBySeparator(
        _ separator: String,
        bidirectional: Bool,
        inlines: [MarkdownInline]
    ) -> ParsedInlineFlashcard? {
        let padded = " " + separator + " "
        let trailingPadded = " " + separator

        for (index, token) in inlines.enumerated() {
            guard case .text(let rawText) = token else { continue }
            let nextIsBreak: Bool = {
                guard index + 1 < inlines.count else { return false }
                switch inlines[index + 1] {
                case .softBreak: return true
                default: return false
                }
            }()

            var splitRange: Range<String.Index>?
            if let range = rawText.range(of: padded) {
                splitRange = range
            } else if nextIsBreak,
                      rawText.hasSuffix(trailingPadded),
                      let range = rawText.range(of: trailingPadded, options: .backwards) {
                splitRange = range
            }

            guard let range = splitRange else { continue }

            var questionInlines = Array(inlines[..<index])
            let leftText = String(rawText[..<range.lowerBound])
            if !leftText.isEmpty {
                questionInlines.append(.text(leftText))
            }

            var answerInlines: [MarkdownInline] = []
            let rightText = String(rawText[range.upperBound...])
            if !rightText.isEmpty {
                answerInlines.append(.text(rightText))
            }
            if index + 1 < inlines.count {
                answerInlines.append(contentsOf: inlines[(index + 1)...])
            }

            let trimmedQ = trimmingEdgeWhitespace(questionInlines)
            let trimmedA = trimmingEdgeWhitespace(answerInlines)
            guard !trimmedQ.isEmpty, !trimmedA.isEmpty else { return nil }
            return ParsedInlineFlashcard(question: trimmedQ, answer: trimmedA, isBidirectional: bidirectional)
        }
        return nil
    }

    private static func splitByQuestionLine(inlines: [MarkdownInline]) -> ParsedInlineFlashcard? {
        guard inlines.count >= 5 else { return nil }
        for index in 1..<(inlines.count - 1) {
            guard case .text(let marker) = inlines[index],
                  marker.trimmingCharacters(in: .whitespaces) == "?" else { continue }
            let prevIsBreak: Bool
            switch inlines[index - 1] {
            case .softBreak: prevIsBreak = true
            default: prevIsBreak = false
            }
            let nextIsBreak: Bool
            switch inlines[index + 1] {
            case .softBreak: nextIsBreak = true
            default: nextIsBreak = false
            }
            guard prevIsBreak, nextIsBreak else { continue }

            let trimmedQ = trimmingEdgeWhitespace(Array(inlines[..<(index - 1)]))
            let trimmedA = trimmingEdgeWhitespace(Array(inlines[(index + 2)...]))
            guard !trimmedQ.isEmpty, !trimmedA.isEmpty else { return nil }
            return ParsedInlineFlashcard(question: trimmedQ, answer: trimmedA, isBidirectional: false)
        }
        return nil
    }

    private static func trimmingEdgeWhitespace(_ inlines: [MarkdownInline]) -> [MarkdownInline] {
        var result = inlines
        while let first = result.first {
            switch first {
            case .softBreak:
                result.removeFirst()
            case .text(let t):
                let trimmed = String(t.drop(while: { $0.isWhitespace }))
                if trimmed.isEmpty {
                    result.removeFirst()
                } else {
                    result[0] = .text(trimmed)
                    return trimTrailing(result)
                }
            default:
                return trimTrailing(result)
            }
        }
        return trimTrailing(result)
    }

    private static func trimTrailing(_ inlines: [MarkdownInline]) -> [MarkdownInline] {
        var result = inlines
        while let last = result.last {
            switch last {
            case .softBreak:
                result.removeLast()
            case .text(let t):
                var s = t
                while let ch = s.last, ch.isWhitespace { s.removeLast() }
                if s.isEmpty {
                    result.removeLast()
                } else {
                    result[result.count - 1] = .text(s)
                    return result
                }
            default:
                return result
            }
        }
        return result
    }
}

private struct InlineFlashcardBlockView: View {
    let flashcard: ParsedInlineFlashcard
    let palette: TextraThemePalette
    let fontSize: Double
    var styleSheet: HTMLStyleSheet = HTMLStyleSheet()
    let onOpenWikilink: (WikilinkReference) -> Void
    var onJumpToFootnote: ((String) -> Void)? = nil
    var onJumpToAnchor: ((String) -> Void)? = nil

    @State private var isAnswerVisible: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: flashcard.isBidirectional ? "arrow.left.arrow.right" : "arrow.right")
                    .font(.system(size: max(11, fontSize * 0.72), weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.top, 4)

                InlineRichTextView(
                    inlines: flashcard.question,
                    palette: palette,
                    baseFont: .system(size: fontSize, weight: .semibold),
                    styleSheet: styleSheet,
                    onOpenWikilink: onOpenWikilink,
                    onJumpToFootnote: onJumpToFootnote,
                    onJumpToAnchor: onJumpToAnchor
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    withAnimation(.snappy(duration: 0.16)) {
                        isAnswerVisible.toggle()
                    }
                } label: {
                    Image(systemName: isAnswerVisible ? "eye" : "eye.slash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(palette.border.opacity(0.45), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if isAnswerVisible {
                Divider()
                    .overlay(palette.border.opacity(0.75))

                InlineRichTextView(
                    inlines: flashcard.answer,
                    palette: palette,
                    baseFont: .system(size: fontSize),
                    styleSheet: styleSheet,
                    onOpenWikilink: onOpenWikilink,
                    onJumpToFootnote: onJumpToFootnote,
                    onJumpToAnchor: onJumpToAnchor
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Button {
                    withAnimation(.snappy(duration: 0.16)) {
                        isAnswerVisible = true
                    }
                } label: {
                    Text(L10n.tr("reading.clickToReveal"))
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.accent.opacity(0.24), lineWidth: 1)
        )
    }
}

private struct FlashcardsDeckPreviewList: View {
    let cards: [FlashcardItem]
    @Binding var revealedIDs: Set<String>
    let palette: TextraThemePalette
    let fontSize: Double
    var syntax: SyntaxExtensionSettings = .allEnabled
    var onOpenWikilink: (WikilinkReference) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, card in
                let isRevealed = revealedIDs.contains(card.id)
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        if isRevealed {
                            revealedIDs.remove(card.id)
                        } else {
                            revealedIDs.insert(card.id)
                        }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text(L10n.fmt("reading.card", "\(idx + 1)"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.secondaryText)
                            if card.isBidirectional {
                                Text("reading.bidirectional")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(palette.accent.opacity(0.16), in: Capsule())
                                    .foregroundStyle(palette.accent)
                            }
                            Spacer()
                            Text(isRevealed ? L10n.tr("reading.clickToHide") : L10n.tr("reading.clickToReveal"))
                                .font(.caption2)
                                .foregroundStyle(palette.secondaryText)
                        }

                        InlineRichTextView(
                            inlines: MarkdownParser.parseInlines(card.question, syntax: syntax),
                            palette: palette,
                            baseFont: .system(size: fontSize, weight: .semibold),
                            onOpenWikilink: onOpenWikilink
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if isRevealed {
                            Divider()
                            InlineRichTextView(
                                inlines: MarkdownParser.parseInlines(card.answer, syntax: syntax),
                                palette: palette,
                                baseFont: .system(size: fontSize),
                                onOpenWikilink: onOpenWikilink
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(isRevealed ? palette.accent.opacity(0.45) : palette.border, lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
