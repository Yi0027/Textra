//
//  HTMLMarkdownConverterEngine.swift
//  Textra
//
//  Pure-Swift bidirectional converter between overlapping HTML tags and Markdown syntax.
//  Supports Safe Mode attribute preservation, Textra extensions, and protected regions.
//

import Foundation

/// Conversion direction for the HTML ↔ Markdown Converter plugin.
public nonisolated enum HTMLConversionDirection: String, Codable, CaseIterable, Identifiable, Sendable {
    case htmlToMarkdown
    case markdownToHTML

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .htmlToMarkdown: return "HTML → Markdown"
        case .markdownToHTML: return "Markdown → HTML"
        }
    }
}

/// Summary and output produced by `HTMLMarkdownConverterEngine.convert`.
public nonisolated struct HTMLConversionResult: Equatable, Sendable {
    public let convertedText: String
    public let didChange: Bool
    public let replacementCount: Int
    public let categoryCounts: [String: Int]
    public let skippedDueToAttributesCount: Int

    public init(
        convertedText: String,
        didChange: Bool,
        replacementCount: Int,
        categoryCounts: [String: Int],
        skippedDueToAttributesCount: Int
    ) {
        self.convertedText = convertedText
        self.didChange = didChange
        self.replacementCount = replacementCount
        self.categoryCounts = categoryCounts
        self.skippedDueToAttributesCount = skippedDueToAttributesCount
    }
}

/// Deterministic, non-destructive bidirectional HTML ↔ Markdown converter.
public nonisolated enum HTMLMarkdownConverterEngine {

    private struct ConversionStats {
        var counts: [String: Int] = [:]
        var skippedDueToAttributes: Int = 0

        var totalReplacements: Int {
            counts.values.reduce(0, +)
        }

        mutating func record(_ category: String) {
            counts[category, default: 0] += 1
        }
    }

    public static func convert(
        _ input: String,
        direction: HTMLConversionDirection,
        settings: HTMLConverterSettings = HTMLConverterSettings()
    ) -> HTMLConversionResult {
        let normalized = input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard !normalized.isEmpty else {
            return HTMLConversionResult(
                convertedText: input,
                didChange: false,
                replacementCount: 0,
                categoryCounts: [:],
                skippedDueToAttributesCount: 0
            )
        }

        var lines = normalized.components(separatedBy: "\n")
        var frontmatterBlock: String? = nil

        // Always protect leading YAML frontmatter untouched.
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---" {
            for idx in 1..<lines.count {
                let t = lines[idx].trimmingCharacters(in: .whitespaces)
                if t == "---" || t == "..." {
                    frontmatterBlock = lines[0...idx].joined(separator: "\n")
                    lines = Array(lines[(idx + 1)...])
                    break
                }
            }
        }

        let bodyInput = lines.joined(separator: "\n")
        var stats = ConversionStats()
        let convertedBody: String
        switch direction {
        case .htmlToMarkdown:
            convertedBody = convertHTMLToMarkdown(bodyInput, settings: settings, stats: &stats)
        case .markdownToHTML:
            convertedBody = convertMarkdownToHTML(bodyInput, settings: settings, stats: &stats)
        }

        let finalOutput: String
        if let frontmatterBlock {
            if convertedBody.isEmpty {
                finalOutput = frontmatterBlock
            } else {
                finalOutput = frontmatterBlock + "\n" + convertedBody
            }
        } else {
            finalOutput = convertedBody
        }

        return HTMLConversionResult(
            convertedText: finalOutput,
            didChange: finalOutput != input,
            replacementCount: stats.totalReplacements,
            categoryCounts: stats.counts,
            skippedDueToAttributesCount: stats.skippedDueToAttributes
        )
    }

    // MARK: - HTML → Markdown

    private static func convertHTMLToMarkdown(
        _ body: String,
        settings: HTMLConverterSettings,
        stats: inout ConversionStats
    ) -> String {
        // Split body around fenced code blocks and display math blocks so code/LaTeX examples are never converted.
        let lines = body.components(separatedBy: "\n")
        var segments: [(isProtected: Bool, text: String)] = []
        var buffer: [String] = []
        var inFence = false
        var fenceChar: Character = "`"
        var fenceCount = 3
        var inMathBlock = false

        func flushBuffer(isProtected: Bool) {
            guard !buffer.isEmpty else { return }
            segments.append((isProtected, buffer.joined(separator: "\n")))
            buffer.removeAll(keepingCapacity: true)
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if inFence {
                buffer.append(line)
                if trimmed.allSatisfy({ $0 == fenceChar || $0.isWhitespace }) {
                    let count = trimmed.prefix(while: { $0 == fenceChar }).count
                    if count >= fenceCount {
                        flushBuffer(isProtected: true)
                        inFence = false
                    }
                }
                continue
            }
            if inMathBlock {
                buffer.append(line)
                if trimmed.hasSuffix("$$") {
                    flushBuffer(isProtected: true)
                    inMathBlock = false
                }
                continue
            }

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushBuffer(isProtected: false)
                fenceChar = trimmed.first ?? "`"
                fenceCount = max(3, trimmed.prefix(while: { $0 == fenceChar }).count)
                inFence = true
                buffer.append(line)
                continue
            }
            if trimmed.hasPrefix("$$") {
                let singleLineDisplay = trimmed.count > 4 && trimmed.hasSuffix("$$")
                flushBuffer(isProtected: false)
                buffer.append(line)
                if singleLineDisplay {
                    flushBuffer(isProtected: true)
                } else {
                    inMathBlock = true
                }
                continue
            }
            buffer.append(line)
        }
        flushBuffer(isProtected: inFence || inMathBlock)

        return segments.map { seg in
            guard !seg.isProtected else { return seg.text }
            return convertHTMLSegmentWithInlineGuards(seg.text, settings: settings, stats: &stats)
        }.joined(separator: "\n")
    }

    private static func convertHTMLSegmentWithInlineGuards(
        _ segment: String,
        settings: HTMLConverterSettings,
        stats: inout ConversionStats
    ) -> String {
        // Guard inline code spans (`...`), inline math ($...$), and wikilinks ([[...]] / ![[...]]) using placeholders.
        var placeholders: [String: String] = [:]
        var masked = maskInlineProtectedSpans(in: segment, placeholders: &placeholders)

        // Check whether there are any HTML tags at all before paying DOM pass cost.
        if masked.contains("<") {
            // Line-by-line vs DOM: if there is a multi-line HTML structure or single-line tags, parse fragment carefully while preserving Markdown newlines.
            masked = convertHTMLTextPreservingMarkdownLines(masked, settings: settings, stats: &stats)
        }

        // Restore protected placeholders.
        for (token, original) in placeholders {
            masked = masked.replacingOccurrences(of: token, with: original)
        }
        return masked
    }

    private static func convertHTMLTextPreservingMarkdownLines(
        _ input: String,
        settings: HTMLConverterSettings,
        stats: inout ConversionStats
    ) -> String {
        // Parse as DOM fragment when HTML tags exist, then render nodes back cleanly.
        let nodes = HTMLDocumentParser.parseFragment(input)
        // Important: if no `.element` nodes exist (only text & comments), return untouched!
        let hasElement = nodes.contains {
            if case .element = $0 { return true }
            return false
        }
        guard hasElement else { return input }

        return renderHTMLNodesToMarkdown(nodes, settings: settings, stats: &stats)
    }

    private static func renderHTMLNodesToMarkdown(
        _ nodes: [HTMLNode],
        settings: HTMLConverterSettings,
        stats: inout ConversionStats,
        listDepth: Int = 0
    ) -> String {
        nodes.map { renderHTMLNodeToMarkdown($0, settings: settings, stats: &stats, listDepth: listDepth) }.joined()
    }

    private static func renderHTMLNodeToMarkdown(
        _ node: HTMLNode,
        settings: HTMLConverterSettings,
        stats: inout ConversionStats,
        listDepth: Int = 0
    ) -> String {
        switch node {
        case .text(let s):
            return s
        case .comment(let c):
            return "<!--\(c)-->"
        case .element(let el):
            return renderHTMLElementToMarkdown(el, settings: settings, stats: &stats, listDepth: listDepth)
        }
    }

    private static func renderHTMLElementToMarkdown(
        _ el: HTMLTagNode,
        settings: HTMLConverterSettings,
        stats: inout ConversionStats,
        listDepth: Int
    ) -> String {
        let tag = el.tag

        // Helpers for Safe Mode checking
        func hasForbiddenAttributes(allowing allowedKeys: Set<String> = []) -> Bool {
            guard settings.preserveNonEquivalents else { return false }
            return el.attributes.keys.contains { !allowedKeys.contains($0) }
        }

        func reconstructRaw(convertingChildren: Bool = false) -> String {
            let attrs = HTMLDocumentParser.serializeAttributes(el.attributes)
            if HTMLTagCatalog.voidTags.contains(tag) {
                return "<\(tag)\(attrs)>"
            }
            let inner = convertingChildren
                ? renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats, listDepth: listDepth)
                : el.children.map(rawHTMLString).joined()
            return "<\(tag)\(attrs)>\(inner)</\(tag)>"
        }

        switch tag {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            guard settings.convertHeadings else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let level = Int(String(tag.dropFirst())) ?? 1
            let hashes = String(repeating: "#", count: min(max(level, 1), 6))
            let inner = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            stats.record("headings")
            return "\(hashes) \(inner)"

        case "p":
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let inner = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return inner

        case "b", "strong":
            guard settings.convertEmphasis else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let inner = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
            stats.record("emphasis")
            return "**\(inner)**"

        case "i", "em":
            guard settings.convertEmphasis else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let inner = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
            stats.record("emphasis")
            return "*\(inner)*"

        case "s", "del", "strike":
            guard settings.convertEmphasis else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let inner = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
            stats.record("emphasis")
            return "~~\(inner)~~"

        case "code", "tt":
            guard settings.convertCodeBlocks else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let code = el.plainText
            stats.record("code")
            if code.contains("`") {
                return "`` \(code) ``"
            }
            return "`\(code)`"

        case "pre":
            guard settings.convertCodeBlocks else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            var lang = ""
            var rawCode = el.plainText
            let codeChildren = el.children.compactMap { child -> HTMLTagNode? in
                if case .element(let cel) = child, cel.tag == "code" { return cel }
                return nil
            }
            if el.children.count == 1, let codeNode = codeChildren.first {
                if settings.preserveNonEquivalents {
                    let invalidCodeAttr = codeNode.attributes.keys.contains { key in
                        if key == "class" {
                            let cls = codeNode.attributes["class"] ?? ""
                            return !cls.hasPrefix("language-") && !cls.hasPrefix("lang-")
                        }
                        return true
                    }
                    if invalidCodeAttr {
                        stats.skippedDueToAttributes += 1
                        return reconstructRaw()
                    }
                }
                if let cls = codeNode.attribute("class") {
                    if cls.hasPrefix("language-") {
                        lang = String(cls.dropFirst(9)).split(separator: " ").first.map(String.init) ?? ""
                    } else if cls.hasPrefix("lang-") {
                        lang = String(cls.dropFirst(5)).split(separator: " ").first.map(String.init) ?? ""
                    }
                }
                rawCode = codeNode.plainText
            }
            let trimmedCode = rawCode.trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
            stats.record("code")
            return "```\(lang)\n\(trimmedCode)\n```"

        case "a":
            guard settings.convertLinksAndImages else { return reconstructRaw() }
            guard let href = el.attribute("href") else {
                if settings.preserveNonEquivalents && !el.attributes.isEmpty {
                    stats.skippedDueToAttributes += 1
                }
                return reconstructRaw()
            }
            if hasForbiddenAttributes(allowing: ["href", "title"]) {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let label = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
            let titlePart = el.attribute("title").flatMap { $0.isEmpty ? nil : " \"\($0)\"" } ?? ""
            stats.record("links")
            return "[\(label)](\(href)\(titlePart))"

        case "img":
            guard settings.convertLinksAndImages else { return reconstructRaw() }
            guard let src = el.attribute("src") else { return reconstructRaw() }
            if hasForbiddenAttributes(allowing: ["src", "alt", "title"]) {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let alt = el.attribute("alt") ?? ""
            let titlePart = el.attribute("title").flatMap { $0.isEmpty ? nil : " \"\($0)\"" } ?? ""
            stats.record("images")
            return "![\(alt)](\(src)\(titlePart))"

        case "ul", "ol":
            guard settings.convertLists else { return reconstructRaw() }
            if hasForbiddenAttributes(allowing: tag == "ol" ? ["start"] : []) {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let liNodes = el.children.compactMap { node -> HTMLTagNode? in
                if case .element(let cel) = node, cel.tag == "li" { return cel }
                return nil
            }
            guard !liNodes.isEmpty else { return reconstructRaw() }
            if settings.preserveNonEquivalents && liNodes.contains(where: { !$0.attributes.isEmpty }) {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let indent = String(repeating: "  ", count: listDepth)
            var startNum = Int(el.attribute("start") ?? "1") ?? 1
            var lines: [String] = []
            for li in liNodes {
                let marker = tag == "ol" ? "\(startNum)." : "-"
                if tag == "ol" { startNum += 1 }
                let nestedLists = li.children.compactMap { child -> HTMLTagNode? in
                    if case .element(let cel) = child, cel.tag == "ul" || cel.tag == "ol" { return cel }
                    return nil
                }
                let inlineNodes = li.children.filter { child in
                    if case .element(let cel) = child, cel.tag == "ul" || cel.tag == "ol" { return false }
                    return true
                }
                let itemText = renderHTMLNodesToMarkdown(inlineNodes, settings: settings, stats: &stats, listDepth: listDepth)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                lines.append("\(indent)\(marker) \(itemText)")
                for nested in nestedLists {
                    lines.append(renderHTMLElementToMarkdown(nested, settings: settings, stats: &stats, listDepth: listDepth + 1))
                }
            }
            stats.record("lists")
            return lines.joined(separator: "\n")

        case "blockquote":
            guard settings.convertBlockquotesAndHR else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let inner = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let quoted = inner.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator: "\n")
            stats.record("blockquotes")
            return quoted

        case "hr":
            guard settings.convertBlockquotesAndHR else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            stats.record("hr")
            return "---"

        case "br":
            guard settings.convertLineBreaks else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            stats.record("lineBreaks")
            return "  \n"

        case "table":
            guard settings.convertTables else { return reconstructRaw() }
            if let gfm = convertHTMLTableToGFM(el, settings: settings, stats: &stats) {
                stats.record("tables")
                return gfm
            }
            return reconstructRaw()

        case "mark":
            guard settings.convertTextraExtensions else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let inner = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
            stats.record("textra")
            return "==\(inner)=="

        case "sup":
            guard settings.convertTextraExtensions else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let inner = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
            stats.record("textra")
            return "^\(inner)^"

        case "sub":
            guard settings.convertTextraExtensions else { return reconstructRaw() }
            if hasForbiddenAttributes() {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            let inner = renderHTMLNodesToMarkdown(el.children, settings: settings, stats: &stats)
            stats.record("textra")
            return "~\(inner)~"

        case "progress":
            guard settings.convertTextraExtensions else { return reconstructRaw() }
            if hasForbiddenAttributes(allowing: ["value", "max"]) {
                stats.skippedDueToAttributes += 1
                return reconstructRaw()
            }
            guard let valStr = el.attribute("value"), let val = Double(valStr) else {
                return reconstructRaw()
            }
            let maxV = max(0.001, Double(el.attribute("max") ?? "100") ?? 100.0)
            let pct = Int(((val / maxV) * 100.0).rounded())
            let label = el.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            stats.record("textra")
            if !label.isEmpty && !label.hasSuffix("%") {
                return "[progress: \(label) | \(pct)%]"
            }
            return "[progress: \(pct)%]"

        default:
            // Preserve non-equivalent tags (<details>, <kbd>, <u>, <ins>, <svg>, <form>, <dialog>, <abbr>, <ruby>, <span>, <div>, etc.) intact!
            return reconstructRaw(convertingChildren: false)
        }
    }

    private static func convertHTMLTableToGFM(
        _ tableEl: HTMLTagNode,
        settings: HTMLConverterSettings,
        stats: inout ConversionStats
    ) -> String? {
        if settings.preserveNonEquivalents && !tableEl.attributes.isEmpty {
            stats.skippedDueToAttributes += 1
            return nil
        }
        // Preserve complex structural features (caption, tfoot, colgroup) in Safe Mode.
        let hasComplexSection = tableEl.children.contains { child in
            if case .element(let cel) = child {
                return cel.tag == "caption" || cel.tag == "tfoot" || cel.tag == "colgroup" || cel.tag == "col"
            }
            return false
        }
        if settings.preserveNonEquivalents && hasComplexSection {
            stats.skippedDueToAttributes += 1
            return nil
        }

        var rows: [HTMLTagNode] = []
        for child in tableEl.children {
            guard case .element(let el) = child else { continue }
            if el.tag == "tr" {
                rows.append(el)
            } else if el.tag == "thead" || el.tag == "tbody" {
                if settings.preserveNonEquivalents && !el.attributes.isEmpty {
                    stats.skippedDueToAttributes += 1
                    return nil
                }
                for sub in el.children {
                    if case .element(let tr) = sub, tr.tag == "tr" {
                        rows.append(tr)
                    }
                }
            }
        }
        guard !rows.isEmpty else { return nil }

        var stringGrid: [[String]] = []
        var alignments: [String] = []
        var colCount = 0

        for (rIdx, row) in rows.enumerated() {
            if settings.preserveNonEquivalents && !row.attributes.isEmpty {
                stats.skippedDueToAttributes += 1
                return nil
            }
            let cells = row.children.compactMap { child -> HTMLTagNode? in
                if case .element(let cel) = child, cel.tag == "th" || cel.tag == "td" { return cel }
                return nil
            }
            guard !cells.isEmpty else { continue }
            if settings.preserveNonEquivalents {
                for cell in cells {
                    let bad = cell.attributes.keys.contains { $0 != "align" }
                    if bad {
                        stats.skippedDueToAttributes += 1
                        return nil
                    }
                }
            }
            var rowText: [String] = []
            for (cIdx, cell) in cells.enumerated() {
                if rIdx == 0 {
                    switch cell.attribute("align")?.lowercased() {
                    case "center": alignments.append(":---:")
                    case "right": alignments.append("---:")
                    case "left": alignments.append(":---")
                    default: alignments.append("---")
                    }
                }
                let text = renderHTMLNodesToMarkdown(cell.children, settings: settings, stats: &stats)
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "|", with: "\\|")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                rowText.append(text)
                if rIdx == 0 { colCount = max(colCount, cIdx + 1) }
            }
            colCount = max(colCount, rowText.count)
            stringGrid.append(rowText)
        }

        guard colCount > 0, !stringGrid.isEmpty else { return nil }
        while alignments.count < colCount { alignments.append("---") }

        var mdLines: [String] = []
        for (idx, row) in stringGrid.enumerated() {
            var padded = row
            while padded.count < colCount { padded.append("") }
            mdLines.append("| " + padded.joined(separator: " | ") + " |")
            if idx == 0 {
                mdLines.append("| " + alignments.prefix(colCount).joined(separator: " | ") + " |")
            }
        }
        return mdLines.joined(separator: "\n")
    }

    private static func rawHTMLString(_ node: HTMLNode) -> String {
        switch node {
        case .text(let s):
            return HTMLDocumentParser.escapeHTML(s)
        case .comment(let c):
            return "<!--\(c)-->"
        case .element(let el):
            let attrs = HTMLDocumentParser.serializeAttributes(el.attributes)
            if HTMLTagCatalog.voidTags.contains(el.tag) {
                return "<\(el.tag)\(attrs)>"
            }
            let inner: String = HTMLTagCatalog.rawTextTags.contains(el.tag)
                ? el.children.map(\.plainText).joined()
                : el.children.map(rawHTMLString).joined()
            return "<\(el.tag)\(attrs)>\(inner)</\(el.tag)>"
        }
    }

    // MARK: - Markdown → HTML

    private static func convertMarkdownToHTML(
        _ body: String,
        settings: HTMLConverterSettings,
        stats: inout ConversionStats
    ) -> String {
        let lines = body.components(separatedBy: "\n")
        var outputChunks: [String] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // 1. Fenced Code Block
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fenceChar = trimmed.first ?? "`"
                let fenceLen = max(3, trimmed.prefix(while: { $0 == fenceChar }).count)
                let lang = String(trimmed.dropFirst(fenceLen)).trimmingCharacters(in: .whitespaces)
                var j = i + 1
                var codeLines: [String] = []
                var closed = false
                while j < lines.count {
                    let closeTrimmed = lines[j].trimmingCharacters(in: .whitespaces)
                    if closeTrimmed.allSatisfy({ $0 == fenceChar || $0.isWhitespace }),
                       closeTrimmed.prefix(while: { $0 == fenceChar }).count >= fenceLen {
                        closed = true
                        j += 1
                        break
                    }
                    codeLines.append(lines[j])
                    j += 1
                }
                if closed {
                    if settings.convertCodeBlocks {
                        let escaped = HTMLDocumentParser.escapeHTML(codeLines.joined(separator: "\n"))
                        let clsAttr = lang.isEmpty ? "" : " class=\"language-\(HTMLDocumentParser.escapeHTMLAttribute(lang))\""
                        stats.record("code")
                        outputChunks.append("<pre><code\(clsAttr)>\(escaped)</code></pre>")
                    } else {
                        outputChunks.append(lines[i..<j].joined(separator: "\n"))
                    }
                    i = j
                    continue
                }
            }

            // 2. Display Math Block ($$ ... $$) — always preserved untouched
            if trimmed.hasPrefix("$$") {
                if trimmed.count > 4 && trimmed.hasSuffix("$$") {
                    outputChunks.append(line)
                    i += 1
                    continue
                }
                var j = i + 1
                while j < lines.count {
                    if lines[j].trimmingCharacters(in: .whitespaces).hasSuffix("$$") {
                        j += 1
                        break
                    }
                    j += 1
                }
                outputChunks.append(lines[i..<j].joined(separator: "\n"))
                i = j
                continue
            }

            // Preserve standalone Block ID lines (^block-id) untouched
            if BlockEmbedResolver.parseStandaloneBlockID(trimmed) != nil {
                outputChunks.append(line)
                i += 1
                continue
            }

            // 3. Preserve existing raw HTML blocks / comments untouched during MD -> HTML
            if trimmed.hasPrefix("<!--") || (trimmed.hasPrefix("<") && !trimmed.hasPrefix("<http")) {
                outputChunks.append(line)
                i += 1
                continue
            }

            // 4. ATX Heading
            if settings.convertHeadings,
               let (level, headingBody) = parseATXHeading(trimmed) {
                let (cleanHeading, trailingID) = splitTrailingBlockID(from: headingBody)
                let htmlInlines = convertMarkdownInlinesToHTML(cleanHeading, settings: settings, stats: &stats)
                stats.record("headings")
                let suffix = trailingID.map { " \($0)" } ?? ""
                outputChunks.append("<h\(level)>\(htmlInlines)</h\(level)>\(suffix)")
                i += 1
                continue
            }

            // 5. Horizontal Rule (---, ***, ___)
            if settings.convertBlockquotesAndHR, isMarkdownHorizontalRule(trimmed) {
                stats.record("hr")
                outputChunks.append("<hr>")
                i += 1
                continue
            }

            // 6. Progress Bar ([progress: ...])
            if settings.convertTextraExtensions,
               let (label, pct) = parseProgressBar(trimmed) {
                stats.record("textra")
                if let label, !label.isEmpty {
                    outputChunks.append("<progress value=\"\(pct)\" max=\"100\">\(HTMLDocumentParser.escapeHTML(label))</progress>")
                } else {
                    outputChunks.append("<progress value=\"\(pct)\" max=\"100\">\(pct)%</progress>")
                }
                i += 1
                continue
            }

            // 7. Blockquote (> ...) — skip Obsidian Callouts (> [!NOTE])
            if settings.convertBlockquotesAndHR,
               trimmed.hasPrefix(">"),
               !trimmed.dropFirst().trimmingCharacters(in: .whitespaces).hasPrefix("[!") {
                var quoteLines: [String] = []
                var j = i
                while j < lines.count {
                    let qt = lines[j].trimmingCharacters(in: .whitespaces)
                    guard qt.hasPrefix(">") else { break }
                    var stripped = String(qt.dropFirst())
                    if stripped.hasPrefix(" ") { stripped = String(stripped.dropFirst()) }
                    if stripped.trimmingCharacters(in: .whitespaces).hasPrefix("[!") { break }
                    quoteLines.append(stripped)
                    j += 1
                }
                let innerHTML = quoteLines
                    .filter { !$0.isEmpty }
                    .map { "<p>\(convertMarkdownInlinesToHTML($0, settings: settings, stats: &stats))</p>" }
                    .joined(separator: "\n")
                stats.record("blockquotes")
                outputChunks.append("<blockquote>\n\(innerHTML)\n</blockquote>")
                i = j
                continue
            }

            // 8. GFM Table
            if settings.convertTables,
               trimmed.contains("|"),
               i + 1 < lines.count,
               let alignments = parseGFMTableDelimiter(lines[i + 1]) {
                let headers = splitGFMTableCells(trimmed)
                var rowLines: [[String]] = []
                var j = i + 2
                while j < lines.count {
                    let rowTrimmed = lines[j].trimmingCharacters(in: .whitespaces)
                    guard !rowTrimmed.isEmpty && rowTrimmed.contains("|") else { break }
                    rowLines.append(splitGFMTableCells(rowTrimmed))
                    j += 1
                }
                var html = "<table>\n<thead>\n<tr>"
                for (cIdx, h) in headers.enumerated() {
                    let alignAttr = tableAlignAttr(cIdx < alignments.count ? alignments[cIdx] : .none)
                    html += "<th\(alignAttr)>\(convertMarkdownInlinesToHTML(h, settings: settings, stats: &stats))</th>"
                }
                html += "</tr>\n</thead>\n<tbody>\n"
                for row in rowLines {
                    html += "<tr>"
                    for cIdx in 0..<headers.count {
                        let cell = cIdx < row.count ? row[cIdx] : ""
                        let alignAttr = tableAlignAttr(cIdx < alignments.count ? alignments[cIdx] : .none)
                        html += "<td\(alignAttr)>\(convertMarkdownInlinesToHTML(cell, settings: settings, stats: &stats))</td>"
                    }
                    html += "</tr>\n"
                }
                html += "</tbody>\n</table>"
                stats.record("tables")
                outputChunks.append(html)
                i = j
                continue
            }

            // 9. Bullet / Ordered List (preserving Task Lists `- [ ]` untouched)
            if settings.convertLists,
               let firstItem = parseListLine(line),
               !firstItem.isTask {
                let tag = firstItem.ordered ? "ol" : "ul"
                var itemsHTML: [String] = []
                var j = i
                while j < lines.count {
                    guard let parsed = parseListLine(lines[j]), !parsed.isTask else { break }
                    if parsed.ordered != firstItem.ordered { break }
                    let (cleanItem, trailingID) = splitTrailingBlockID(from: parsed.text)
                    let rendered = convertMarkdownInlinesToHTML(cleanItem, settings: settings, stats: &stats)
                    let idSuffix = trailingID.map { " \($0)" } ?? ""
                    itemsHTML.append("  <li>\(rendered)\(idSuffix)</li>")
                    j += 1
                }
                stats.record("lists")
                outputChunks.append("<\(tag)>\n\(itemsHTML.joined(separator: "\n"))\n</\(tag)>")
                i = j
                continue
            }

            // 10. Regular line — convert inline Markdown constructs + trailing two-space <br>
            var workingLine = line
            var hadTwoSpaceBreak = false
            if settings.convertLineBreaks && workingLine.hasSuffix("  ") && !workingLine.trimmingCharacters(in: .whitespaces).isEmpty {
                workingLine = String(workingLine.dropLast(2))
                hadTwoSpaceBreak = true
            }
            let (cleanLine, trailingID) = splitTrailingBlockID(from: workingLine)
            var convertedLine = convertMarkdownInlinesToHTML(cleanLine, settings: settings, stats: &stats)
            if let trailingID {
                convertedLine += " \(trailingID)"
            }
            if hadTwoSpaceBreak {
                convertedLine += "<br>"
                stats.record("lineBreaks")
            }
            outputChunks.append(convertedLine)
            i += 1
        }

        return outputChunks.joined(separator: "\n")
    }

    private static func convertMarkdownInlinesToHTML(
        _ line: String,
        settings: HTMLConverterSettings,
        stats: inout ConversionStats
    ) -> String {
        guard !line.isEmpty else { return line }

        // Protect wikilinks, inline math, and existing HTML tags before converting inline Markdown.
        var placeholders: [String: String] = [:]
        var working = maskInlineProtectedSpans(in: line, placeholders: &placeholders, protectCode: false, protectHTMLTags: true)

        // 1. Inline code (`...`) -> <code>...</code>
        if settings.convertCodeBlocks {
            working = replaceRegex(#"`([^`\n]+)`"#, in: working) { _, groups in
                stats.record("code")
                let inner = groups[0]
                let token = makePlaceholderToken(index: placeholders.count)
                placeholders[token] = "<code>\(HTMLDocumentParser.escapeHTML(inner))</code>"
                return token
            }
        } else {
            working = replaceRegex(#"`([^`\n]+)`"#, in: working) { full, _ in
                let token = makePlaceholderToken(index: placeholders.count)
                placeholders[token] = full
                return token
            }
        }

        // 2. Images ![alt](url) -> <img src="url" alt="alt">
        if settings.convertLinksAndImages {
            working = replaceRegex(#"!\[([^\]]*)\]\(([^)\n]+)\)"#, in: working) { _, groups in
                stats.record("images")
                let alt = HTMLDocumentParser.escapeHTMLAttribute(groups[0])
                let src = HTMLDocumentParser.escapeHTMLAttribute(groups[1].trimmingCharacters(in: .whitespaces))
                return "<img src=\"\(src)\" alt=\"\(alt)\">"
            }
            // 3. Links [label](url) -> <a href="url">label</a>
            working = replaceRegex(#"(?<!\!)\[([^\]]+)\]\(([^)\n]+)\)"#, in: working) { _, groups in
                stats.record("links")
                let label = groups[0]
                let dest = HTMLDocumentParser.escapeHTMLAttribute(groups[1].trimmingCharacters(in: .whitespaces))
                return "<a href=\"\(dest)\">\(label)</a>"
            }
        }

        // 4. Textra extensions: ==highlight==, ^sup^, ~sub~
        if settings.convertTextraExtensions {
            working = replaceRegex(#"==([^=\n]+?)=="#, in: working) { _, groups in
                stats.record("textra")
                return "<mark>\(groups[0])</mark>"
            }
            working = replaceRegex(#"(?<!\^)\^([^\^\s\n][^\^\n]*?)\^(?!\^)"#, in: working) { _, groups in
                stats.record("textra")
                return "<sup>\(groups[0])</sup>"
            }
            working = replaceRegex(#"(?<!~)~([^~\s\n][^~\n]*?)~(?!~)"#, in: working) { _, groups in
                stats.record("textra")
                return "<sub>\(groups[0])</sub>"
            }
        }

        // 5. Bold (**...** or __...__), Strikethrough (~~...~~), Italic (*...* or _..._)
        if settings.convertEmphasis {
            working = replaceRegex(#"\*\*(.+?)\*\*|__(.+?)__"#, in: working) { _, groups in
                stats.record("emphasis")
                let inner = groups[0].isEmpty ? groups[1] : groups[0]
                return "<strong>\(inner)</strong>"
            }
            working = replaceRegex(#"~~(.+?)~~"#, in: working) { _, groups in
                stats.record("emphasis")
                return "<del>\(groups[0])</del>"
            }
            working = replaceRegex(#"(?<!\*)\*(?!\*)([^*\n]+?)(?<!\*)\*(?!\*)|(?<!_)_(?!_)([^_\n]+?)(?<!_)_(?!_)"#, in: working) { _, groups in
                stats.record("emphasis")
                let inner = groups[0].isEmpty ? groups[1] : groups[0]
                return "<em>\(inner)</em>"
            }
        }

        for (token, original) in placeholders {
            working = working.replacingOccurrences(of: token, with: original)
        }
        return working
    }

    // MARK: - Protected Spans & Line Parsers

    private static func makePlaceholderToken(index: Int) -> String {
        "\u{FFFC}TXPROT_\(index)\u{FFFC}"
    }

    private static func maskInlineProtectedSpans(
        in text: String,
        placeholders: inout [String: String],
        protectCode: Bool = true,
        protectHTMLTags: Bool = false
    ) -> String {
        var result = text
        // 1. Wikilinks and embeds ([[...]], ![[...]])
        result = replaceRegex(#"!?\[\[[^\]]+\]\]"#, in: result) { full, _ in
            let token = makePlaceholderToken(index: placeholders.count)
            placeholders[token] = full
            return token
        }
        // 2. Inline code (`...`)
        if protectCode {
            result = replaceRegex(#"`[^`\n]+`"#, in: result) { full, _ in
                let token = makePlaceholderToken(index: placeholders.count)
                placeholders[token] = full
                return token
            }
        }
        // 3. Inline math ($...$)
        result = replaceRegex(#"(?<!\$)\$(?!\$)[^\$\n]+?\$(?!\$)"#, in: result) { full, _ in
            let token = makePlaceholderToken(index: placeholders.count)
            placeholders[token] = full
            return token
        }
        // 4. Existing HTML tags (used during MD -> HTML inline pass so URL/style attributes aren't parsed as emphasis)
        if protectHTMLTags {
            result = replaceRegex(#"<[^>]+>"#, in: result) { full, _ in
                let token = makePlaceholderToken(index: placeholders.count)
                placeholders[token] = full
                return token
            }
        }
        return result
    }

    private static func replaceRegex(
        _ pattern: String,
        in source: String,
        handler: (String, [String]) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let nsSource = source as NSString
        let matches = regex.matches(in: source, range: NSRange(location: 0, length: nsSource.length))
        guard !matches.isEmpty else { return source }

        var mutable = source
        for match in matches.reversed() {
            guard let fullRange = Range(match.range, in: mutable) else { continue }
            let fullMatch = String(mutable[fullRange])
            var groups: [String] = []
            for idx in 1..<match.numberOfRanges {
                let gr = match.range(at: idx)
                if gr.location != NSNotFound, let r = Range(gr, in: source) {
                    groups.append(String(source[r]))
                } else {
                    groups.append("")
                }
            }
            let replacement = handler(fullMatch, groups)
            mutable.replaceSubrange(fullRange, with: replacement)
        }
        return mutable
    }

    private static func splitTrailingBlockID(from text: String) -> (content: String, blockIDToken: String?) {
        guard let id = BlockEmbedResolver.extractInlineTrailingBlockID(from: text),
              let caret = text.range(of: "^\(id)", options: .backwards) else {
            return (text, nil)
        }
        let head = String(text[..<caret.lowerBound]).trimmingCharacters(in: .whitespaces)
        return (head, "^\(id)")
    }

    private static func parseATXHeading(_ trimmed: String) -> (Int, String)? {
        guard trimmed.hasPrefix("#") else { return nil }
        let level = trimmed.prefix(while: { $0 == "#" }).count
        guard level >= 1 && level <= 6 else { return nil }
        let rest = trimmed.dropFirst(level)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        return (level, String(rest).trimmingCharacters(in: .whitespaces))
    }

    private static func isMarkdownHorizontalRule(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        return compact.allSatisfy({ $0 == "-" }) || compact.allSatisfy({ $0 == "*" }) || compact.allSatisfy({ $0 == "_" })
    }

    private static func parseProgressBar(_ trimmed: String) -> (label: String?, percentage: Int)? {
        let lower = trimmed.lowercased()
        guard lower.hasPrefix("[progress:"), trimmed.hasSuffix("]") else { return nil }
        let inner = String(trimmed.dropFirst(10).dropLast()).trimmingCharacters(in: .whitespaces)
        let parts = inner.split(separator: "|", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, let pct = Int(parts[1].replacingOccurrences(of: "%", with: "")) {
            return (parts[0], pct)
        }
        if let pct = Int(parts[0].replacingOccurrences(of: "%", with: "")) {
            return (nil, pct)
        }
        return nil
    }

    private static func parseGFMTableDelimiter(_ line: String) -> [TableColumnAlignment]? {
        let cells = splitGFMTableCells(line)
        guard !cells.isEmpty else { return nil }
        var alignments: [TableColumnAlignment] = []
        for cell in cells {
            let t = cell.trimmingCharacters(in: .whitespaces)
            let left = t.hasPrefix(":")
            let right = t.hasSuffix(":")
            let dashes = t.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            if left && right { alignments.append(.center) }
            else if left { alignments.append(.left) }
            else if right { alignments.append(.right) }
            else { alignments.append(.none) }
        }
        return alignments
    }

    private static func splitGFMTableCells(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func tableAlignAttr(_ alignment: TableColumnAlignment) -> String {
        switch alignment {
        case .left: return " align=\"left\""
        case .center: return " align=\"center\""
        case .right: return " align=\"right\""
        case .none: return ""
        }
    }

    private static func parseListLine(_ line: String) -> (ordered: Bool, isTask: Bool, text: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") {
            return (false, true, String(trimmed.dropFirst(6)))
        }
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            return (false, false, String(trimmed.dropFirst(2)))
        }
        if let dotIdx = trimmed.firstIndex(of: "."),
           dotIdx > trimmed.startIndex,
           Int(String(trimmed[..<dotIdx])) != nil,
           trimmed[trimmed.index(after: dotIdx)...].hasPrefix(" ") {
            let textStart = trimmed.index(dotIdx, offsetBy: 2)
            return (true, false, String(trimmed[textStart...]))
        }
        return nil
    }
}
