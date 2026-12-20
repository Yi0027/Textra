//
//  NoteHTMLExporter.swift
//  Textra
//
//  100% offline HTML5 exporter converting Markdown AST, YAML properties, W3C MathML,
//  inline vector Mermaid SVG diagrams, and base64-embedded local vault images.
//

import Foundation

/// Color scheme option for note export and printing.
public nonisolated enum ExportThemeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case lightPrint
    case matchAppTheme

    public var id: String { rawValue }
}

/// Paper dimensions for PDF export and print CSS layout.
public nonisolated enum ExportPageSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case a4
    case letter

    public var id: String { rawValue }

    public var cssPageSize: String {
        switch self {
        case .a4: return "A4"
        case .letter: return "Letter"
        }
    }

    public var pointSize: (width: Double, height: Double) {
        switch self {
        case .a4: return (595.28, 841.89)
        case .letter: return (612.0, 792.0)
        }
    }
}

/// User-configurable options for exporting a Markdown note to HTML/PDF or printing.
public nonisolated struct NoteExportOptions: Codable, Equatable, Sendable {
    public var themeMode: ExportThemeMode
    public var pageSize: ExportPageSize
    public var includeTitle: Bool
    public var includeFrontmatter: Bool
    public var includeTableOfContents: Bool
    public var includePageNumbers: Bool
    public var inlineLocalImages: Bool

    public init(
        themeMode: ExportThemeMode = .lightPrint,
        pageSize: ExportPageSize = .a4,
        includeTitle: Bool = true,
        includeFrontmatter: Bool = false,
        includeTableOfContents: Bool = false,
        includePageNumbers: Bool = true,
        inlineLocalImages: Bool = true
    ) {
        self.themeMode = themeMode
        self.pageSize = pageSize
        self.includeTitle = includeTitle
        self.includeFrontmatter = includeFrontmatter
        self.includeTableOfContents = includeTableOfContents
        self.includePageNumbers = includePageNumbers
        self.inlineLocalImages = inlineLocalImages
    }
}

/// Platform-independent CSS color strings resolved from Textra's active palette or light print defaults.
public nonisolated struct ExportPaletteColors: Equatable, Sendable {
    public let background: String
    public let cardBackground: String
    public let text: String
    public let secondaryText: String
    public let accent: String
    public let border: String
    public let codeBackground: String

    public init(
        background: String,
        cardBackground: String,
        text: String,
        secondaryText: String,
        accent: String,
        border: String,
        codeBackground: String
    ) {
        self.background = background
        self.cardBackground = cardBackground
        self.text = text
        self.secondaryText = secondaryText
        self.accent = accent
        self.border = border
        self.codeBackground = codeBackground
    }

    public static let lightPrint = ExportPaletteColors(
        background: "#ffffff",
        cardBackground: "#f7f8fa",
        text: "#18181b",
        secondaryText: "#52525b",
        accent: "#4f46e5",
        border: "#e4e4e7",
        codeBackground: "#f4f4f5"
    )
}

/// Pure-Swift offline HTML5 / MathML / Mermaid SVG document generator.
public nonisolated enum NoteHTMLExporter {
    /// Exports a Markdown note into a self-contained HTML5 document ready for saving, WebKit PDF rendering, or printing.
    public static func exportHTML(
        title: String,
        rawMarkdown: String,
        relativePath: String,
        options: NoteExportOptions = NoteExportOptions(),
        appPalette: ExportPaletteColors = .lightPrint,
        syntaxSettings: SyntaxExtensionSettings = .allEnabled,
        vaultRootURL: URL? = nil,
        allVaultFiles: [String] = []
    ) -> String {
        let palette = options.themeMode == .lightPrint ? .lightPrint : appPalette
        let parsed = MarkdownParser.parse(rawMarkdown, syntax: syntaxSettings)

        var bodyParts: [String] = []

        if options.includeTitle {
            bodyParts.append("<header class=\"doc-header\"><h1 class=\"doc-title\">\(escapeHTML(title))</h1></header>")
        }

        if options.includeFrontmatter, !parsed.frontmatter.isEmpty {
            bodyParts.append(renderFrontmatter(parsed.frontmatter))
        }

        if options.includeTableOfContents, !parsed.headings.isEmpty {
            bodyParts.append(renderTableOfContents(parsed.headings))
        }

        var headingSlugCounts: [String: Int] = [:]
        for block in parsed.blocks {
            bodyParts.append(
                renderBlock(
                    block,
                    palette: palette,
                    noteRelativePath: relativePath,
                    vaultRootURL: vaultRootURL,
                    allVaultFiles: allVaultFiles,
                    options: options,
                    headingSlugCounts: &headingSlugCounts
                )
            )
        }

        if !parsed.footnotes.isEmpty {
            bodyParts.append(renderFootnotes(parsed.footnotes))
        }

        let pageNumberCSS = options.includePageNumbers
            ? """
            @bottom-center {
                content: counter(page) " / " counter(pages);
                font-size: 9pt;
                color: \(palette.secondaryText);
                font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
            }
            """
            : ""

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escapeHTML(title))</title>
        <style>
        @page {
            size: \(options.pageSize.cssPageSize);
            margin: 18mm 16mm;
            \(pageNumberCSS)
        }
        * { box-sizing: border-box; }
        html, body {
            margin: 0;
            padding: 0;
            background: \(palette.background);
            color: \(palette.text);
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", Arial, sans-serif;
            font-size: 11pt;
            line-height: 1.62;
            -webkit-print-color-adjust: exact;
            print-color-adjust: exact;
        }
        main.document {
            max-width: 780px;
            margin: 0 auto;
            padding: 28px 24px 40px;
        }
        @media print {
            main.document {
                max-width: none;
                padding: 0;
            }
        }
        .doc-header {
            margin-bottom: 18px;
            padding-bottom: 10px;
            border-bottom: 1.5px solid \(palette.border);
        }
        .doc-title {
            margin: 0;
            font-size: 22pt;
            line-height: 1.25;
            letter-spacing: -0.02em;
        }
        h1, h2, h3, h4, h5, h6 {
            margin: 1.3em 0 0.45em;
            line-height: 1.28;
            break-after: avoid;
            page-break-after: avoid;
        }
        h1 { font-size: 18pt; }
        h2 { font-size: 15pt; border-bottom: 1px solid \(palette.border); padding-bottom: 4px; }
        h3 { font-size: 13pt; }
        h4, h5, h6 { font-size: 11.5pt; }
        p { margin: 0.55em 0; }
        a { color: \(palette.accent); text-decoration: none; }
        a:hover { text-decoration: underline; }
        .wikilink {
            color: \(palette.accent);
            font-weight: 500;
            border-bottom: 1px dashed \(palette.accent);
        }
        .tag {
            display: inline-block;
            padding: 1px 7px;
            border-radius: 999px;
            font-size: 0.85em;
            background: \(palette.cardBackground);
            border: 1px solid \(palette.border);
            color: \(palette.accent);
        }
        .badge {
            display: inline-block;
            padding: 1px 8px;
            border-radius: 6px;
            font-size: 0.82em;
            font-weight: 600;
            background: \(palette.cardBackground);
            border: 1px solid \(palette.border);
        }
        kbd {
            font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
            font-size: 0.85em;
            padding: 1px 5px;
            border-radius: 4px;
            border: 1px solid \(palette.border);
            background: \(palette.codeBackground);
        }
        code {
            font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
            font-size: 0.9em;
            background: \(palette.codeBackground);
            padding: 1px 5px;
            border-radius: 4px;
        }
        pre {
            background: \(palette.codeBackground);
            border: 1px solid \(palette.border);
            border-radius: 8px;
            padding: 12px 14px;
            overflow-x: auto;
            break-inside: avoid;
        }
        pre code {
            background: transparent;
            padding: 0;
            font-size: 0.88em;
        }
        blockquote {
            margin: 0.8em 0;
            padding: 4px 14px;
            border-left: 3.5px solid \(palette.accent);
            color: \(palette.secondaryText);
        }
        .callout {
            margin: 0.9em 0;
            border-radius: 8px;
            border: 1px solid \(palette.border);
            border-left-width: 4px;
            border-left-color: var(--callout-color, \(palette.accent));
            background: \(palette.cardBackground);
            padding: 10px 14px;
            break-inside: avoid;
        }
        .callout-title {
            font-weight: 600;
            margin-bottom: 4px;
            color: var(--callout-color, \(palette.accent));
        }
        .frontmatter-card, .toc-card {
            margin: 12px 0 18px;
            padding: 12px 14px;
            border-radius: 8px;
            border: 1px solid \(palette.border);
            background: \(palette.cardBackground);
            break-inside: avoid;
        }
        .toc-title, .frontmatter-title {
            font-size: 0.85em;
            text-transform: uppercase;
            letter-spacing: 0.06em;
            color: \(palette.secondaryText);
            font-weight: 600;
            margin-bottom: 6px;
        }
        .toc-list { list-style: none; margin: 0; padding: 0; }
        .toc-list li { margin: 2px 0; }
        table {
            width: 100%;
            border-collapse: collapse;
            margin: 0.9em 0;
            font-size: 0.95em;
            break-inside: avoid;
        }
        th, td {
            border: 1px solid \(palette.border);
            padding: 6px 10px;
        }
        th {
            background: \(palette.cardBackground);
            font-weight: 600;
        }
        ul.task-list {
            list-style: none;
            padding-left: 0.4em;
        }
        li.task-item {
            margin: 3px 0;
        }
        li.task-item .box {
            display: inline-block;
            width: 1.2em;
            font-weight: 600;
            color: \(palette.accent);
        }
        .task-checked {
            text-decoration: line-through;
            color: \(palette.secondaryText);
        }
        details.markdown-details {
            margin: 0.8em 0;
            padding: 8px 12px;
            border-radius: 8px;
            border: 1px solid \(palette.border);
            background: \(palette.cardBackground);
        }
        details.markdown-details summary {
            font-weight: 600;
            cursor: pointer;
        }
        .columns-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(180px, 1fr));
            gap: 14px;
            margin: 0.9em 0;
        }
        .column-pane, .tab-section, .embed-card {
            border: 1px solid \(palette.border);
            border-radius: 8px;
            padding: 10px 12px;
            background: \(palette.cardBackground);
            margin: 0.6em 0;
            break-inside: avoid;
        }
        .tab-section-title {
            font-weight: 600;
            color: \(palette.accent);
            margin-bottom: 6px;
        }
        .progress-wrapper {
            margin: 0.7em 0;
            break-inside: avoid;
        }
        .progress-label {
            font-size: 0.9em;
            color: \(palette.secondaryText);
            margin-bottom: 4px;
        }
        .progress-track {
            width: 100%;
            height: 9px;
            border-radius: 999px;
            background: \(palette.codeBackground);
            border: 1px solid \(palette.border);
            overflow: hidden;
        }
        .progress-fill {
            height: 100%;
            background: \(palette.accent);
        }
        .math-block, .mermaid-diagram {
            margin: 0.9em 0;
            padding: 12px;
            border-radius: 8px;
            border: 1px solid \(palette.border);
            background: \(palette.cardBackground);
            text-align: center;
            overflow-x: auto;
            break-inside: avoid;
        }
        figure.embed-image {
            margin: 1em 0;
            text-align: center;
            break-inside: avoid;
        }
        figure.embed-image img {
            max-width: 100%;
            height: auto;
            border-radius: 6px;
            border: 1px solid \(palette.border);
        }
        figure.embed-image figcaption {
            margin-top: 4px;
            font-size: 0.85em;
            color: \(palette.secondaryText);
        }
        hr {
            border: none;
            border-top: 1px solid \(palette.border);
            margin: 1.4em 0;
        }
        .footnotes {
            margin-top: 2em;
            padding-top: 0.8em;
            border-top: 1px solid \(palette.border);
            font-size: 0.9em;
            color: \(palette.secondaryText);
        }
        </style>
        </head>
        <body>
        <main class="document">
        \(bodyParts.joined(separator: "\n"))
        </main>
        </body>
        </html>
        """
    }

    // MARK: - Block Rendering

    private static func renderFrontmatter(_ properties: [YAMLProperty]) -> String {
        let rows = properties.map { prop in
            "<tr><th>\(escapeHTML(prop.key))</th><td>\(escapeHTML(prop.value))</td></tr>"
        }.joined(separator: "\n")
        return """
        <section class="frontmatter-card">
            <div class="frontmatter-title">Properties</div>
            <table><tbody>\(rows)</tbody></table>
        </section>
        """
    }

    private static func renderTableOfContents(_ headings: [HeadingItem]) -> String {
        var counts: [String: Int] = [:]
        let items = headings.map { h in
            let slug = uniqueSlug(for: h.title, counts: &counts)
            let indent = max(0, h.level - 1) * 14
            return "<li style=\"padding-left:\(indent)px\"><a href=\"#\(slug)\">\(escapeHTML(h.title))</a></li>"
        }.joined(separator: "\n")
        return """
        <nav class="toc-card">
            <div class="toc-title">Contents</div>
            <ul class="toc-list">\(items)</ul>
        </nav>
        """
    }

    private static func renderBlock(
        _ block: MarkdownBlock,
        palette: ExportPaletteColors,
        noteRelativePath: String,
        vaultRootURL: URL?,
        allVaultFiles: [String],
        options: NoteExportOptions,
        headingSlugCounts: inout [String: Int]
    ) -> String {
        switch block {
        case .heading(_, let level, let inlines, _):
            let clamped = min(max(level, 1), 6)
            let (displayInlines, blockID) = BlockEmbedResolver.extractTrailingBlockID(from: inlines)
            let plain = MarkdownInline.plainText(from: displayInlines)
            let slug = uniqueSlug(for: plain, counts: &headingSlugCounts)
            let blockAnchor = blockID.map { "<span id=\"\(escapeHTML($0))\"></span>" } ?? ""
            return "<h\(clamped) id=\"\(slug)\">\(blockAnchor)\(renderInlines(displayInlines, palette: palette))</h\(clamped)>"

        case .paragraph(_, let inlines, _):
            if let standaloneID = BlockEmbedResolver.standaloneBlockID(from: inlines) {
                return "<span id=\"\(escapeHTML(standaloneID))\"></span>"
            }
            let (displayInlines, blockID) = BlockEmbedResolver.extractTrailingBlockID(from: inlines)
            let idAttr = blockID.map { " id=\"\(escapeHTML($0))\"" } ?? ""
            return "<p\(idAttr)>\(renderInlines(displayInlines, palette: palette))</p>"

        case .bulletList(_, let items, _):
            return "<ul>\(renderListItems(items, palette: palette, noteRelativePath: noteRelativePath, vaultRootURL: vaultRootURL, allVaultFiles: allVaultFiles, options: options, headingSlugCounts: &headingSlugCounts))</ul>"

        case .orderedList(_, let start, let items, _):
            return "<ol start=\"\(start)\">\(renderListItems(items, palette: palette, noteRelativePath: noteRelativePath, vaultRootURL: vaultRootURL, allVaultFiles: allVaultFiles, options: options, headingSlugCounts: &headingSlugCounts))</ol>"

        case .taskList(_, let items, _, _):
            let lis = items.map { item in
                let box = item.isChecked ? "&#9745;" : "&#9744;"
                let textClass = item.isChecked ? " class=\"task-checked\"" : ""
                let (displayInlines, blockID) = BlockEmbedResolver.extractTrailingBlockID(from: item.inlines)
                let idAttr = blockID.map { " id=\"\(escapeHTML($0))\"" } ?? ""
                return "<li class=\"task-item\"\(idAttr)><span class=\"box\">\(box)</span><span\(textClass)>\(renderInlines(displayInlines, palette: palette))</span></li>"
            }.joined(separator: "\n")
            return "<ul class=\"task-list\">\(lis)</ul>"

        case .blockquote(_, let nested, _):
            let inner = nested.map {
                renderBlock($0, palette: palette, noteRelativePath: noteRelativePath, vaultRootURL: vaultRootURL, allVaultFiles: allVaultFiles, options: options, headingSlugCounts: &headingSlugCounts)
            }.joined(separator: "\n")
            return "<blockquote>\(inner)</blockquote>"

        case .callout(_, let type, let title, _, _, let nested, _):
            let color = calloutHexColor(for: type, fallbackAccent: palette.accent)
            let inner = nested.map {
                renderBlock($0, palette: palette, noteRelativePath: noteRelativePath, vaultRootURL: vaultRootURL, allVaultFiles: allVaultFiles, options: options, headingSlugCounts: &headingSlugCounts)
            }.joined(separator: "\n")
            let displayTitle = title.isEmpty ? type.capitalized : title
            return """
            <aside class="callout" style="--callout-color:\(color)">
                <div class="callout-title">\(escapeHTML(displayTitle))</div>
                \(inner)
            </aside>
            """

        case .codeBlock(_, let language, let code, _):
            if let language, language.lowercased() == "mermaid" {
                let diagram = MermaidParser.parse(code)
                if case .unsupported = diagram {
                    return "<pre><code class=\"language-mermaid\">\(escapeHTML(code))</code></pre>"
                }
                return "<figure class=\"mermaid-diagram\">\(renderMermaidSVG(diagram, palette: palette))</figure>"
            }
            let langClass = language.map { " class=\"language-\(escapeHTML($0))\"" } ?? ""
            return "<pre><code\(langClass)>\(escapeHTML(code))</code></pre>"

        case .table(_, let headers, let alignments, let rows, _):
            let headCells = headers.enumerated().map { idx, cell in
                let align = alignmentAttribute(idx < alignments.count ? alignments[idx] : .none)
                return "<th\(align)>\(renderInlines(cell, palette: palette))</th>"
            }.joined()
            let bodyRows = rows.map { row in
                let tds = row.enumerated().map { idx, cell in
                    let align = alignmentAttribute(idx < alignments.count ? alignments[idx] : .none)
                    return "<td\(align)>\(renderInlines(cell, palette: palette))</td>"
                }.joined()
                return "<tr>\(tds)</tr>"
            }.joined(separator: "\n")
            return "<table><thead><tr>\(headCells)</tr></thead><tbody>\(bodyRows)</tbody></table>"

        case .horizontalRule:
            return "<hr>"

        case .details(_, let summary, let isOpen, let nested, _):
            let openAttr = isOpen ? " open" : ""
            let summaryHTML = renderInlines(MarkdownParser.parseInlines(summary, syntax: .allEnabled), palette: palette)
            let inner = nested.map {
                renderBlock($0, palette: palette, noteRelativePath: noteRelativePath, vaultRootURL: vaultRootURL, allVaultFiles: allVaultFiles, options: options, headingSlugCounts: &headingSlugCounts)
            }.joined(separator: "\n")
            return "<details class=\"markdown-details\"\(openAttr)><summary>\(summaryHTML)</summary>\(inner)</details>"

        case .htmlBlock(_, let rawHTML, _):
            return HTMLDocumentParser.sanitizeForExport(rawHTML)

        case .columns(_, let cols, _):
            let panes = cols.map { colBlocks in
                let inner = colBlocks.map {
                    renderBlock($0, palette: palette, noteRelativePath: noteRelativePath, vaultRootURL: vaultRootURL, allVaultFiles: allVaultFiles, options: options, headingSlugCounts: &headingSlugCounts)
                }.joined(separator: "\n")
                return "<div class=\"column-pane\">\(inner)</div>"
            }.joined(separator: "\n")
            return "<div class=\"columns-grid\">\(panes)</div>"

        case .tabs(_, let sections, _):
            return sections.map { section in
                let inner = section.blocks.map {
                    renderBlock($0, palette: palette, noteRelativePath: noteRelativePath, vaultRootURL: vaultRootURL, allVaultFiles: allVaultFiles, options: options, headingSlugCounts: &headingSlugCounts)
                }.joined(separator: "\n")
                return "<section class=\"tab-section\"><div class=\"tab-section-title\">\(escapeHTML(section.title))</div>\(inner)</section>"
            }.joined(separator: "\n")

        case .progressBar(_, let label, let percentage, _):
            let clamped = min(max(percentage, 0), 100)
            let labelHTML = label.map { "<div class=\"progress-label\">\(escapeHTML($0)) (\(Int(clamped.rounded()))%)</div>" } ?? ""
            return """
            <div class="progress-wrapper">
                \(labelHTML)
                <div class="progress-track"><div class="progress-fill" style="width:\(String(format: "%.1f", clamped))%"></div></div>
            </div>
            """

        case .mathBlock(_, let latex, _):
            let nodes = LaTeXParser.parse(latex)
            return "<div class=\"math-block\">\(renderMathML(nodes, display: true))</div>"

        case .embed(_, let ref, _):
            return renderEmbed(
                ref,
                noteRelativePath: noteRelativePath,
                vaultRootURL: vaultRootURL,
                allVaultFiles: allVaultFiles,
                options: options
            )
        }
    }

    private static func renderListItems(
        _ items: [MarkdownListItem],
        palette: ExportPaletteColors,
        noteRelativePath: String,
        vaultRootURL: URL?,
        allVaultFiles: [String],
        options: NoteExportOptions,
        headingSlugCounts: inout [String: Int]
    ) -> String {
        items.map { item in
            let (displayInlines, blockID) = BlockEmbedResolver.extractTrailingBlockID(from: item.inlines)
            let idAttr = blockID.map { " id=\"\(escapeHTML($0))\"" } ?? ""
            let text = renderInlines(displayInlines, palette: palette)
            let childHTML = item.children.map {
                renderBlock($0, palette: palette, noteRelativePath: noteRelativePath, vaultRootURL: vaultRootURL, allVaultFiles: allVaultFiles, options: options, headingSlugCounts: &headingSlugCounts)
            }.joined(separator: "\n")
            return "<li\(idAttr)>\(text)\(childHTML)</li>"
        }.joined(separator: "\n")
    }

    private static func renderEmbed(
        _ ref: WikilinkReference,
        noteRelativePath: String,
        vaultRootURL: URL?,
        allVaultFiles: [String],
        options: NoteExportOptions
    ) -> String {
        let resolvedRel = VaultAssetResolver.resolveAssetRelativePath(
            ref.target,
            fromNotePath: noteRelativePath,
            allVaultFiles: allVaultFiles,
            vaultRootURL: vaultRootURL
        )

        if VaultAssetResolver.isImagePath(ref.target) || (resolvedRel.map(VaultAssetResolver.isImagePath) ?? false) {
            let dims = VaultAssetResolver.parseImageDimensions(from: ref.alias)
            var styleAttr = ""
            if let w = dims.width {
                styleAttr += "width:\(Int(w))px;"
            }
            if let h = dims.height {
                styleAttr += "height:\(Int(h))px;object-fit:contain;"
            }
            if options.inlineLocalImages,
               let vaultRootURL,
               let resolvedRel,
               let data = try? Data(contentsOf: vaultRootURL.appendingPathComponent(resolvedRel)) {
                let mime = mimeType(forPath: resolvedRel)
                let b64 = data.base64EncodedString()
                let caption = ref.alias ?? (resolvedRel as NSString).lastPathComponent
                return """
                <figure class="embed-image">
                    <img src="data:\(mime);base64,\(b64)" alt="\(escapeHTML(caption))" style="\(styleAttr)">
                    <figcaption>\(escapeHTML(caption))</figcaption>
                </figure>
                """
            }
            return "<div class=\"embed-card\">Embedded image: <strong>\(escapeHTML(ref.target))</strong></div>"
        }

        if VaultAssetResolver.isAudioPath(ref.target) || (resolvedRel.map(VaultAssetResolver.isAudioPath) ?? false) {
            let displayName = (resolvedRel as NSString?)?.lastPathComponent ?? ref.displayText
            return "<div class=\"embed-card\">Audio recording: <strong>\(escapeHTML(displayName))</strong></div>"
        }

        return "<div class=\"embed-card\">Embedded reference: <span class=\"wikilink\">\(escapeHTML(ref.displayText))</span></div>"
    }

    private static func renderFootnotes(_ footnotes: [MarkdownFootnote]) -> String {
        let lis = footnotes.map { fn in
            "<li id=\"fn-\(escapeHTML(fn.id))\">\(renderInlines(fn.inlines, palette: .lightPrint))</li>"
        }.joined(separator: "\n")
        return "<section class=\"footnotes\"><ol>\(lis)</ol></section>"
    }

    // MARK: - Inline Rendering

    private static func renderInlines(_ inlines: [MarkdownInline], palette: ExportPaletteColors) -> String {
        inlines.map { node in
            switch node {
            case .text(let s):
                return escapeHTML(s)
            case .bold(let inner):
                return "<strong>\(renderInlines(inner, palette: palette))</strong>"
            case .italic(let inner):
                return "<em>\(renderInlines(inner, palette: palette))</em>"
            case .underline(let inner):
                return "<u>\(renderInlines(inner, palette: palette))</u>"
            case .strikethrough(let inner):
                return "<del>\(renderInlines(inner, palette: palette))</del>"
            case .inlineCode(let code):
                return "<code>\(escapeHTML(code))</code>"
            case .highlight(let color, let inner):
                let bg = highlightCSSColor(for: color)
                return "<mark style=\"background:\(bg);padding:0 3px;border-radius:3px\">\(renderInlines(inner, palette: palette))</mark>"
            case .superscript(let inner):
                return "<sup>\(renderInlines(inner, palette: palette))</sup>"
            case .subscriptText(let inner):
                return "<sub>\(renderInlines(inner, palette: palette))</sub>"
            case .keyboard(let key):
                return "<kbd>\(escapeHTML(key))</kbd>"
            case .badge(_, let label):
                return "<span class=\"badge\">\(escapeHTML(label))</span>"
            case .wikilink(let ref):
                return "<span class=\"wikilink\">\(escapeHTML(ref.displayText))</span>"
            case .markdownLink(let label, let destination):
                let safeDest = safeHref(destination)
                return "<a href=\"\(escapeHTML(safeDest))\">\(escapeHTML(label))</a>"
            case .footnoteRef(let id):
                return "<sup><a href=\"#fn-\(escapeHTML(id))\">[\(escapeHTML(id))]</a></sup>"
            case .inlineMath(let latex):
                return renderMathML(LaTeXParser.parse(latex), display: false)
            case .tag(let tag):
                return "<span class=\"tag\">#\(escapeHTML(tag))</span>"
            case .styledHTML(let tag, let attributes, let children):
                if tag == "script" { return "" }
                let safeAttrs = attributes.filter { key, val in
                    let lowerKey = key.lowercased()
                    if lowerKey.hasPrefix("on") { return false }
                    if (lowerKey == "href" || lowerKey == "src"),
                       val.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("javascript:") {
                        return false
                    }
                    return true
                }
                let attrStr = HTMLDocumentParser.serializeAttributes(safeAttrs)
                return "<\(tag)\(attrStr)>\(renderInlines(children, palette: palette))</\(tag)>"
            case .inlineHTMLVoid(let tag, let attributes):
                if tag == "!--" {
                    return "<!--\(attributes["text"] ?? "")-->"
                }
                let safeAttrs = attributes.filter { key, val in
                    let lowerKey = key.lowercased()
                    if lowerKey.hasPrefix("on") { return false }
                    if lowerKey == "src",
                       val.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("javascript:") {
                        return false
                    }
                    return true
                }
                let attrStr = HTMLDocumentParser.serializeAttributes(safeAttrs)
                return "<\(tag)\(attrStr)>"
            case .softBreak:
                return " "
            }
        }.joined()
    }

    // MARK: - W3C MathML Rendering

    /// Converts parsed LaTeX `MathNode` trees into native W3C MathML.
    public static func renderMathML(_ nodes: [MathNode], display: Bool) -> String {
        let displayAttr = display ? "display=\"block\"" : "display=\"inline\""
        let inner = renderMathSequence(nodes)
        return "<math xmlns=\"http://www.w3.org/1998/Math/MathML\" \(displayAttr)>\(inner)</math>"
    }

    private static func renderMathSequence(_ nodes: [MathNode]) -> String {
        nodes.map(renderMathNode).joined()
    }

    private static func renderMathNode(_ node: MathNode) -> String {
        switch node {
        case .text(let s):
            if s.allSatisfy({ $0.isNumber || $0 == "." }) {
                return "<mn>\(escapeHTML(s))</mn>"
            }
            if s.count == 1, s.first?.isLetter == true {
                return "<mi>\(escapeHTML(s))</mi>"
            }
            return "<mtext>\(escapeHTML(s))</mtext>"

        case .symbol(let s):
            return "<mi>\(escapeHTML(s))</mi>"

        case .operatorSymbol(let op):
            return "<mo>\(escapeHTML(op))</mo>"

        case .group(let children):
            return "<mrow>\(renderMathSequence(children))</mrow>"

        case .fraction(let num, let den):
            return "<mfrac><mrow>\(renderMathSequence(num))</mrow><mrow>\(renderMathSequence(den))</mrow></mfrac>"

        case .sqrt(let index, let radicand):
            if let index, !index.isEmpty {
                return "<mroot><mrow>\(renderMathSequence(radicand))</mrow><mrow>\(renderMathSequence(index))</mrow></mroot>"
            }
            return "<msqrt>\(renderMathSequence(radicand))</msqrt>"

        case .script(let base, let sup, let sub):
            let baseXML = base.count == 1 ? renderMathSequence(base) : "<mrow>\(renderMathSequence(base))</mrow>"
            switch (sub, sup) {
            case (let s?, let p?):
                return "<msubsup>\(baseXML)<mrow>\(renderMathSequence(s))</mrow><mrow>\(renderMathSequence(p))</mrow></msubsup>"
            case (let s?, nil):
                return "<msub>\(baseXML)<mrow>\(renderMathSequence(s))</mrow></msub>"
            case (nil, let p?):
                return "<msup>\(baseXML)<mrow>\(renderMathSequence(p))</mrow></msup>"
            case (nil, nil):
                return baseXML
            }

        case .matrix(let kind, let rows):
            let tableRows = rows.map { row in
                let cells = row.map { cell in
                    "<mtd>\(renderMathSequence(cell))</mtd>"
                }.joined()
                return "<mtr>\(cells)</mtr>"
            }.joined()
            let (leftFence, rightFence) = matrixDelimiters(for: kind)
            if leftFence.isEmpty {
                return "<mtable>\(tableRows)</mtable>"
            }
            return "<mrow><mo>\(escapeHTML(leftFence))</mo><mtable>\(tableRows)</mtable><mo>\(escapeHTML(rightFence))</mo></mrow>"

        case .accent(let kind, let content):
            let accentChar: String
            switch kind {
            case "bar", "overline": accentChar = "¯"
            case "vec": accentChar = "→"
            case "hat": accentChar = "^"
            case "tilde": accentChar = "~"
            case "dot": accentChar = "˙"
            default: accentChar = "¯"
            }
            return "<mover accent=\"true\"><mrow>\(renderMathSequence(content))</mrow><mo>\(accentChar)</mo></mover>"

        case .styled(let style, let content):
            let variant: String
            switch style {
            case "mathbf": variant = "bold"
            case "mathbb": variant = "double-struck"
            case "mathcal": variant = "script"
            case "mathrm", "text": variant = "normal"
            default: variant = "normal"
            }
            return "<mstyle mathvariant=\"\(variant)\">\(renderMathSequence(content))</mstyle>"

        case .space(let width):
            return "<mspace width=\"\(String(format: "%.2f", width))em\"/>"
        }
    }

    private static func matrixDelimiters(for kind: MathMatrixKind) -> (String, String) {
        switch kind {
        case .plain: return ("", "")
        case .paren: return ("(", ")")
        case .bracket: return ("[", "]")
        case .bars: return ("|", "|")
        case .braces: return ("{", "}")
        }
    }

    // MARK: - Inline Vector SVG for Mermaid Diagrams

    /// Renders a parsed `MermaidDiagram` into scalable inline `<svg>` with zero external JS dependencies.
    public static func renderMermaidSVG(_ diagram: MermaidDiagram, palette: ExportPaletteColors = .lightPrint) -> String {
        switch diagram {
        case .flowchart(let direction, let nodes, let edges):
            return renderFlowchartSVG(direction: direction, nodes: nodes, edges: edges, palette: palette)
        case .sequence(let participants, let messages):
            return renderSequenceSVG(participants: participants, messages: messages, palette: palette)
        case .state(let states, let transitions):
            return renderStateSVG(states: states, transitions: transitions, palette: palette)
        case .pie(let title, let slices):
            return renderPieSVG(title: title, slices: slices, palette: palette)
        case .mindmap(let root):
            return renderMindmapSVG(root: root, palette: palette)
        case .gantt(let title, let sections):
            return renderGanttSVG(title: title, sections: sections, palette: palette)
        case .unsupported(let raw):
            return "<pre><code>\(escapeHTML(raw))</code></pre>"
        }
    }

    private static func svgHeader(width: Int, height: Int, palette: ExportPaletteColors, defs: String = "") -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(width) \(height)" style="max-width:100%;height:auto;font-family:-apple-system,BlinkMacSystemFont,sans-serif">
        <defs>
            <marker id="textra-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
                <path d="M 0 1 L 10 5 L 0 9 z" fill="\(palette.accent)"/>
            </marker>
            \(defs)
        </defs>
        """
    }

    private static func renderFlowchartSVG(
        direction: FlowchartDirection,
        nodes: [MermaidFlowNode],
        edges: [MermaidFlowEdge],
        palette: ExportPaletteColors
    ) -> String {
        guard !nodes.isEmpty else {
            return svgHeader(width: 240, height: 60, palette: palette) + "<text x=\"120\" y=\"35\" text-anchor=\"middle\" fill=\"\(palette.secondaryText)\" font-size=\"12\">Empty Flowchart</text></svg>"
        }

        let horizontal = (direction == .leftRight || direction == .rightLeft)
        let reversed = (direction == .rightLeft || direction == .bottomTop)
        let ordered = reversed ? Array(nodes.reversed()) : nodes

        let boxW = 148
        let boxH = 44
        let gap = 46
        let pad = 28

        var positions: [String: (cx: Int, cy: Int)] = [:]
        for (idx, node) in ordered.enumerated() {
            let cx = horizontal ? pad + idx * (boxW + gap) + boxW / 2 : pad + boxW / 2 + (idx % 2 == 1 ? 30 : 0)
            let cy = horizontal ? pad + boxH / 2 + (idx % 2 == 1 ? 24 : 0) : pad + idx * (boxH + gap) + boxH / 2
            positions[node.id] = (cx, cy)
        }

        let maxX = (positions.values.map { $0.cx }.max() ?? 160) + boxW / 2 + pad
        let maxY = (positions.values.map { $0.cy }.max() ?? 80) + boxH / 2 + pad

        var svg = svgHeader(width: max(280, maxX), height: max(100, maxY), palette: palette)

        for edge in edges {
            guard let from = positions[edge.from], let to = positions[edge.to] else { continue }
            let dash = edge.style == .dottedArrow ? " stroke-dasharray=\"5,4\"" : ""
            let width = edge.style == .thickArrow ? "2.8" : "1.8"
            let marker = edge.style == .line ? "" : " marker-end=\"url(#textra-arrow)\""
            svg += "<line x1=\"\(from.cx)\" y1=\"\(from.cy)\" x2=\"\(to.cx)\" y2=\"\(to.cy)\" stroke=\"\(palette.accent)\" stroke-width=\"\(width)\"\(dash)\(marker)/>"
            if let label = edge.label, !label.isEmpty {
                let mx = (from.cx + to.cx) / 2
                let my = (from.cy + to.cy) / 2 - 5
                svg += "<text x=\"\(mx)\" y=\"\(my)\" text-anchor=\"middle\" fill=\"\(palette.secondaryText)\" font-size=\"11\">\(escapeHTML(label))</text>"
            }
        }

        for node in ordered {
            guard let pos = positions[node.id] else { continue }
            let x = pos.cx - boxW / 2
            let y = pos.cy - boxH / 2
            switch node.shape {
            case .diamond:
                let pts = "\(pos.cx),\(y - 4) \(x + boxW),\(pos.cy) \(pos.cx),\(y + boxH + 4) \(x),\(pos.cy)"
                svg += "<polygon points=\"\(pts)\" fill=\"\(palette.background)\" stroke=\"\(palette.accent)\" stroke-width=\"1.6\"/>"
            case .circle:
                svg += "<ellipse cx=\"\(pos.cx)\" cy=\"\(pos.cy)\" rx=\"\(boxW / 2)\" ry=\"\(boxH / 2 + 4)\" fill=\"\(palette.background)\" stroke=\"\(palette.accent)\" stroke-width=\"1.6\"/>"
            case .rounded, .stadium:
                let r = node.shape == .stadium ? boxH / 2 : 9
                svg += "<rect x=\"\(x)\" y=\"\(y)\" width=\"\(boxW)\" height=\"\(boxH)\" rx=\"\(r)\" fill=\"\(palette.background)\" stroke=\"\(palette.accent)\" stroke-width=\"1.6\"/>"
            case .rectangle:
                svg += "<rect x=\"\(x)\" y=\"\(y)\" width=\"\(boxW)\" height=\"\(boxH)\" rx=\"3\" fill=\"\(palette.background)\" stroke=\"\(palette.accent)\" stroke-width=\"1.6\"/>"
            }
            svg += "<text x=\"\(pos.cx)\" y=\"\(pos.cy + 4)\" text-anchor=\"middle\" fill=\"\(palette.text)\" font-size=\"12\" font-weight=\"500\">\(escapeHTML(node.label))</text>"
        }

        svg += "</svg>"
        return svg
    }

    private static func renderSequenceSVG(
        participants: [String],
        messages: [MermaidSequenceMessage],
        palette: ExportPaletteColors
    ) -> String {
        let cols = max(1, participants.count)
        let colSpacing = 150
        let pad = 32
        let width = max(320, pad * 2 + (cols - 1) * colSpacing + 120)
        let topY = 56
        let stepY = 44
        let height = max(140, topY + 24 + messages.count * stepY + 34)

        var xMap: [String: Int] = [:]
        var svg = svgHeader(width: width, height: height, palette: palette)

        for (idx, p) in participants.enumerated() {
            let cx = pad + 60 + idx * colSpacing
            xMap[p] = cx
            svg += "<rect x=\"\(cx - 56)\" y=\"14\" width=\"112\" height=\"32\" rx=\"6\" fill=\"\(palette.background)\" stroke=\"\(palette.accent)\" stroke-width=\"1.5\"/>"
            svg += "<text x=\"\(cx)\" y=\"34\" text-anchor=\"middle\" fill=\"\(palette.text)\" font-size=\"12\" font-weight=\"600\">\(escapeHTML(p))</text>"
            svg += "<line x1=\"\(cx)\" y1=\"46\" x2=\"\(cx)\" y2=\"\(height - 18)\" stroke=\"\(palette.border)\" stroke-width=\"1.3\" stroke-dasharray=\"4,4\"/>"
        }

        for (idx, msg) in messages.enumerated() {
            guard let x1 = xMap[msg.from], let x2 = xMap[msg.to] else { continue }
            let y = topY + 24 + idx * stepY
            let dash = msg.isDashed ? " stroke-dasharray=\"5,4\"" : ""
            svg += "<line x1=\"\(x1)\" y1=\"\(y)\" x2=\"\(x2)\" y2=\"\(y)\" stroke=\"\(palette.accent)\" stroke-width=\"1.6\"\(dash) marker-end=\"url(#textra-arrow)\"/>"
            let mx = (x1 + x2) / 2
            svg += "<text x=\"\(mx)\" y=\"\(y - 6)\" text-anchor=\"middle\" fill=\"\(palette.text)\" font-size=\"11\">\(escapeHTML(msg.text))</text>"
        }

        svg += "</svg>"
        return svg
    }

    private static func renderStateSVG(
        states: [String],
        transitions: [MermaidStateTransition],
        palette: ExportPaletteColors
    ) -> String {
        let flowNodes = states.map { s in
            MermaidFlowNode(id: s, label: s, shape: s == "[*]" ? .circle : .rounded)
        }
        let flowEdges = transitions.map { t in
            MermaidFlowEdge(from: t.from, to: t.to, label: t.label, style: .solidArrow)
        }
        return renderFlowchartSVG(direction: .leftRight, nodes: flowNodes, edges: flowEdges, palette: palette)
    }

    private static func renderPieSVG(
        title: String?,
        slices: [MermaidPieSlice],
        palette: ExportPaletteColors
    ) -> String {
        let total = max(0.0001, slices.reduce(0.0) { $0 + max(0.0, $1.value) })
        let sliceColors = ["#6366f1", "#10b981", "#f59e0b", "#ef4444", "#0ea5e9", "#ec4899", "#8b5cf6"]
        let cx = 115
        let cy = (title != nil ? 125 : 105)
        let r = 74.0
        let width = 460
        let height = max(215, (title != nil ? 45 : 20) + max(180, slices.count * 24 + 30))

        var svg = svgHeader(width: width, height: height, palette: palette)
        if let title, !title.isEmpty {
            svg += "<text x=\"\(width / 2)\" y=\"24\" text-anchor=\"middle\" fill=\"\(palette.text)\" font-size=\"13\" font-weight=\"600\">\(escapeHTML(title))</text>"
        }

        var angle = -Double.pi / 2.0
        for (idx, slice) in slices.enumerated() {
            let fraction = max(0.0, slice.value) / total
            let nextAngle = angle + fraction * 2.0 * Double.pi
            let x1 = Double(cx) + r * cos(angle)
            let y1 = Double(cy) + r * sin(angle)
            let x2 = Double(cx) + r * cos(nextAngle)
            let y2 = Double(cy) + r * sin(nextAngle)
            let largeArc = fraction > 0.5 ? 1 : 0
            let color = sliceColors[idx % sliceColors.count]
            let path = String(format: "M %d %d L %.2f %.2f A %.1f %.1f 0 %d 1 %.2f %.2f Z", cx, cy, x1, y1, r, r, largeArc, x2, y2)
            svg += "<path d=\"\(path)\" fill=\"\(color)\" stroke=\"\(palette.background)\" stroke-width=\"1.5\"/>"

            let ly = (title != nil ? 58 : 38) + idx * 24
            svg += "<rect x=\"226\" y=\"\(ly - 10)\" width=\"12\" height=\"12\" rx=\"3\" fill=\"\(color)\"/>"
            svg += "<text x=\"246\" y=\"\(ly)\" fill=\"\(palette.text)\" font-size=\"12\">\(escapeHTML(slice.label)) (\(Int((fraction * 100).rounded()))%)</text>"

            angle = nextAngle
        }

        svg += "</svg>"
        return svg
    }

    private static func renderMindmapSVG(
        root: MermaidMindmapNode,
        palette: ExportPaletteColors
    ) -> String {
        var lines: [(depth: Int, title: String)] = []
        func flatten(_ node: MermaidMindmapNode, depth: Int) {
            lines.append((depth, node.title))
            for child in node.children {
                flatten(child, depth: depth + 1)
            }
        }
        flatten(root, depth: 0)

        let rowH = 34
        let height = max(100, 32 + lines.count * rowH)
        let maxDepth = lines.map(\.depth).max() ?? 0
        let width = max(360, 260 + maxDepth * 42)
        var svg = svgHeader(width: width, height: height, palette: palette)

        for (idx, item) in lines.enumerated() {
            let x = 24 + item.depth * 34
            let y = 26 + idx * rowH
            if item.depth > 0 {
                svg += "<line x1=\"\(x - 18)\" y1=\"\(y + 10)\" x2=\"\(x)\" y2=\"\(y + 10)\" stroke=\"\(palette.accent)\" stroke-width=\"1.5\"/>"
            }
            svg += "<rect x=\"\(x)\" y=\"\(y - 4)\" width=\"200\" height=\"26\" rx=\"6\" fill=\"\(palette.background)\" stroke=\"\(item.depth == 0 ? palette.accent : palette.border)\" stroke-width=\"1.5\"/>"
            svg += "<text x=\"\(x + 12)\" y=\"\(y + 13)\" fill=\"\(palette.text)\" font-size=\"12\" font-weight=\"\(item.depth == 0 ? "600" : "400")\">\(escapeHTML(item.title))</text>"
        }

        svg += "</svg>"
        return svg
    }

    private static func renderGanttSVG(
        title: String?,
        sections: [MermaidGanttSection],
        palette: ExportPaletteColors
    ) -> String {
        let allTasks = sections.flatMap(\.tasks)
        let rowH = 30
        let headerOffset = title != nil ? 44 : 20
        let totalRows = sections.count + allTasks.count
        let height = max(120, headerOffset + totalRows * rowH + 24)
        let width = 560

        var svg = svgHeader(width: width, height: height, palette: palette)
        if let title, !title.isEmpty {
            svg += "<text x=\"20\" y=\"24\" fill=\"\(palette.text)\" font-size=\"13\" font-weight=\"600\">\(escapeHTML(title))</text>"
        }

        let maxUnits = max(10, allTasks.map { $0.startIndex + $0.durationUnits }.max() ?? 10)
        let trackX = 200
        let trackW = width - trackX - 24
        var y = headerOffset

        for section in sections {
            svg += "<text x=\"20\" y=\"\(y + 18)\" fill=\"\(palette.accent)\" font-size=\"12\" font-weight=\"600\">\(escapeHTML(section.title))</text>"
            y += rowH
            for task in section.tasks {
                svg += "<text x=\"28\" y=\"\(y + 18)\" fill=\"\(palette.text)\" font-size=\"11\">\(escapeHTML(task.title))</text>"
                let barX = trackX + Int(Double(task.startIndex) / Double(maxUnits) * Double(trackW))
                let barW = max(18, Int(Double(task.durationUnits) / Double(maxUnits) * Double(trackW)))
                let barColor = task.isDone ? "#10b981" : (task.isActive ? "#f59e0b" : palette.accent)
                svg += "<rect x=\"\(barX)\" y=\"\(y + 5)\" width=\"\(barW)\" height=\"18\" rx=\"4\" fill=\"\(barColor)\"/>"
                let textCenterX = barX + barW / 2
                svg += "<text x=\"\(textCenterX)\" y=\"\(y + 18)\" text-anchor=\"middle\" fill=\"#ffffff\" font-size=\"10\" font-weight=\"600\">\(escapeHTML(task.durationLabel))</text>"
                y += rowH
            }
        }

        svg += "</svg>"
        return svg
    }

    // MARK: - Formatting Utilities

    private static func alignmentAttribute(_ align: TableColumnAlignment) -> String {
        switch align {
        case .left: return " style=\"text-align:left\""
        case .center: return " style=\"text-align:center\""
        case .right: return " style=\"text-align:right\""
        case .none: return ""
        }
    }

    private static func calloutHexColor(for type: String, fallbackAccent: String) -> String {
        switch type.lowercased() {
        case "note", "info", "todo": return "#3b82f6"
        case "tip", "hint", "important": return "#14b8a6"
        case "success", "check", "done": return "#10b981"
        case "warning", "caution", "attention": return "#f59e0b"
        case "danger", "error", "bug", "failure": return "#ef4444"
        case "question", "help", "faq": return "#8b5cf6"
        default: return fallbackAccent
        }
    }

    private static func highlightCSSColor(for name: String?) -> String {
        switch name?.lowercased() {
        case "red": return "rgba(239,68,68,0.25)"
        case "green": return "rgba(16,185,129,0.25)"
        case "blue": return "rgba(59,130,246,0.25)"
        case "purple": return "rgba(139,92,246,0.25)"
        default: return "rgba(250,204,21,0.45)"
        }
    }

    private static func uniqueSlug(for heading: String, counts: inout [String: Int]) -> String {
        let baseRaw = heading.lowercased()
            .replacingOccurrences(of: "[^a-z0-9\\s-]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression)
        let base = baseRaw.isEmpty ? "section" : baseRaw
        let seen = counts[base, default: 0]
        counts[base] = seen + 1
        return seen == 0 ? base : "\(base)-\(seen)"
    }

    private static func safeHref(_ destination: String) -> String {
        let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") || lower.hasPrefix("#") {
            return trimmed
        }
        return "#"
    }

    private static func mimeType(forPath path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "heic": return "image/heic"
        case "tif", "tiff": return "image/tiff"
        case "bmp": return "image/bmp"
        default: return "application/octet-stream"
        }
    }

    public static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
