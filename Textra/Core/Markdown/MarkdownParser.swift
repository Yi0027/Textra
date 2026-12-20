//
//  MarkdownParser.swift
//  Textra
//
//  Pure-Swift Markdown parser supporting CommonMark, GFM, Obsidian extensions,
//  <details><summary> blocks, and toggleable Textra extended syntax.
//

import Foundation

private nonisolated final class CachedMarkdownDocumentBox: NSObject {
    let document: MarkdownDocument

    init(_ document: MarkdownDocument) {
        self.document = document
    }
}

private nonisolated final class MarkdownASTCache: @unchecked Sendable {
    static let shared = MarkdownASTCache()

    private let lock = NSLock()
    private let cache: NSCache<NSString, CachedMarkdownDocumentBox> = {
        let c = NSCache<NSString, CachedMarkdownDocumentBox>()
        c.countLimit = 24
        return c
    }()

    func document(for key: NSString) -> MarkdownDocument? {
        lock.lock()
        defer { lock.unlock() }
        return cache.object(forKey: key)?.document
    }

    func store(_ document: MarkdownDocument, for key: NSString) {
        lock.lock()
        defer { lock.unlock() }
        cache.setObject(CachedMarkdownDocumentBox(document), forKey: key)
    }
}

public nonisolated enum MarkdownParser {

    /// Returns a bounded-cache parsed `MarkdownDocument` keyed by syntax flags and exact source text.
    public static func parseCached(
        _ rawText: String,
        syntax: SyntaxExtensionSettings = .allEnabled
    ) -> MarkdownDocument {
        let syntaxMask = (syntax.isEnabled ? 1 : 0)
            | (syntax.coloredHighlights ? 2 : 0)
            | (syntax.superSubScript ? 4 : 0)
            | (syntax.keyboardTags ? 8 : 0)
            | (syntax.detailsBlocks ? 16 : 0)
            | (syntax.multiColumnBlocks ? 32 : 0)
            | (syntax.interactiveWidgets ? 64 : 0)
            | (syntax.htmlTagsPluginEnabled ? 128 : 0)
            | (syntax.underlineTags ? 256 : 0)
            | (syntax.htmlInlineSemantics ? 512 : 0)
            | (syntax.htmlBlockStructure ? 1024 : 0)
            | (syntax.htmlInteractiveElements ? 2048 : 0)
            | (syntax.htmlMediaAndGraphics ? 4096 : 0)
            | (syntax.htmlFormsAndControls ? 8192 : 0)
            | (syntax.htmlDeprecatedTags ? 16384 : 0)
        let key = "\(syntaxMask):\(rawText)" as NSString
        if let cached = MarkdownASTCache.shared.document(for: key) {
            return cached
        }
        let parsed = parse(rawText, syntax: syntax)
        MarkdownASTCache.shared.store(parsed, for: key)
        return parsed
    }

    /// Parses raw Markdown text into a structured `MarkdownDocument`.
    public static func parse(
        _ rawText: String,
        syntax: SyntaxExtensionSettings = .allEnabled
    ) -> MarkdownDocument {
        let normalized = rawText.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var index = 0
        var frontmatter: [YAMLProperty] = []

        if lines.first?.trimmingCharacters(in: .whitespaces) == "---" {
            let (parsedProps, nextIndex) = parseFrontmatter(lines: lines)
            frontmatter = parsedProps
            index = nextIndex
        }

        var context = ParseContext(syntax: syntax)
        let blocks = parseBlocks(lines: lines, startIndex: index, stopCondition: nil, context: &context)

        // Include frontmatter tags if present.
        if let tagsProp = frontmatter.first(where: { $0.key.lowercased() == "tags" || $0.key.lowercased() == "tag" }) {
            let fmTags = tagsProp.value
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#")) }
                .filter { !$0.isEmpty }
            for tag in fmTags where !context.tags.contains(tag) {
                context.tags.append(tag)
            }
        }

        return MarkdownDocument(
            frontmatter: frontmatter,
            blocks: blocks,
            wikilinks: context.wikilinks,
            tags: context.tags,
            headings: context.headings,
            footnotes: context.footnotes
        )
    }

    // MARK: - Internal Parse State

    private struct ParseContext {
        let syntax: SyntaxExtensionSettings
        var wikilinks: [WikilinkReference] = []
        var tags: [String] = []
        var headings: [HeadingItem] = []
        var footnotes: [MarkdownFootnote] = []

        mutating func recordTag(_ tag: String) {
            if !tags.contains(tag) {
                tags.append(tag)
            }
        }
    }

    // MARK: - Frontmatter

    private static func parseFrontmatter(lines: [String]) -> ([YAMLProperty], Int) {
        guard lines.count >= 2 else { return ([], 0) }
        var props: [YAMLProperty] = []
        var i = 1
        var currentListKey: String?
        var currentListItems: [String] = []

        func flushPendingList() {
            if let key = currentListKey {
                props.append(YAMLProperty(key: key, value: currentListItems.joined(separator: ", "), kind: .list))
                currentListKey = nil
                currentListItems = []
            }
        }

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                flushPendingList()
                return (props, i + 1)
            }

            if trimmed.hasPrefix("- ") && currentListKey != nil {
                let item = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !item.isEmpty {
                    currentListItems.append(item)
                }
                i += 1
                continue
            }

            flushPendingList()

            if let colonIdx = trimmed.firstIndex(of: ":"), !trimmed.hasPrefix("#") {
                let key = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
                var rawValue = String(trimmed[trimmed.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)

                if rawValue.isEmpty {
                    currentListKey = key
                    currentListItems = []
                } else if rawValue.hasPrefix("[") && rawValue.hasSuffix("]") {
                    let inner = String(rawValue.dropFirst().dropLast())
                    let cleaned = inner
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
                        .joined(separator: ", ")
                    props.append(YAMLProperty(key: key, value: cleaned, kind: .list))
                } else {
                    rawValue = rawValue.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    let kind = inferPropertyKind(value: rawValue)
                    props.append(YAMLProperty(key: key, value: rawValue, kind: kind))
                }
            }
            i += 1
        }

        // Unclosed frontmatter — rewind so document still parses as Markdown.
        return ([], 0)
    }

    private static func inferPropertyKind(value: String) -> PropertyValueKind {
        let lower = value.lowercased()
        if lower == "true" || lower == "false" {
            return .checkbox
        }
        if Double(value) != nil {
            return .number
        }
        if value.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil {
            return .date
        }
        return .text
    }

    // MARK: - Block Parsing

    private static func parseBlocks(
        lines: [String],
        startIndex: Int,
        stopCondition: ((String) -> Bool)?,
        context: inout ParseContext
    ) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var i = startIndex

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if let stopCondition, stopCondition(trimmed) {
                break
            }

            if trimmed.isEmpty {
                i += 1
                continue
            }

            let lineNumber = i + 1

            // 1. Fenced Code Block
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fenceChar = trimmed.hasPrefix("```") ? "```" : "~~~"
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    if lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fenceChar) {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.codeBlock(
                    language: lang.isEmpty ? nil : lang,
                    code: codeLines.joined(separator: "\n"),
                    lineNumber: lineNumber
                ))
                continue
            }

            // 1b. Display Math Block ($$ ... $$)
            if trimmed.hasPrefix("$$") {
                if trimmed.count > 4 && trimmed.hasSuffix("$$") {
                    let latex = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                    blocks.append(.mathBlock(latex: latex, lineNumber: lineNumber))
                    i += 1
                    continue
                }
                var mathLines: [String] = []
                let remainder = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !remainder.isEmpty { mathLines.append(remainder) }
                var j = i + 1
                var foundEnd = false
                while j < lines.count {
                    let candidate = lines[j].trimmingCharacters(in: .whitespaces)
                    if candidate.hasSuffix("$$") {
                        let prefix = String(candidate.dropLast(2)).trimmingCharacters(in: .whitespaces)
                        if !prefix.isEmpty { mathLines.append(prefix) }
                        foundEnd = true
                        j += 1
                        break
                    }
                    mathLines.append(lines[j])
                    j += 1
                }
                if foundEnd {
                    blocks.append(.mathBlock(latex: mathLines.joined(separator: "\n"), lineNumber: lineNumber))
                    i = j
                    continue
                }
            }

            // 2. Collapsible <details> Block
            if context.syntax.allowsDetailsBlocks,
               let detailsResult = tryParseDetails(lines: lines, startIndex: i, context: &context) {
                blocks.append(detailsResult.block)
                i = detailsResult.nextIndex
                continue
            }

            // 2b. Standalone simple <img src="..."> vault/web embed (without custom CSS styles or image maps)
            if let htmlImageRef = parseHTMLImageBlock(trimmed, lineNumber: lineNumber) {
                context.wikilinks.append(htmlImageRef)
                blocks.append(.embed(reference: htmlImageRef, lineNumber: lineNumber))
                i += 1
                continue
            }

            // 2c. Extended HTML5 & Legacy Block Elements (tables, sections, forms, media, svg, math, style, comments)
            if context.syntax.htmlTagsPluginEnabled,
               let htmlBlockResult = tryParseHTMLBlock(lines: lines, startIndex: i, syntax: context.syntax) {
                if case .htmlBlock(_, let rawHTML, let lineNum) = htmlBlockResult.block {
                    indexHTMLBlockMetadata(rawHTML: rawHTML, startLineNumber: lineNum, context: &context)
                }
                blocks.append(htmlBlockResult.block)
                i = htmlBlockResult.nextIndex
                continue
            }

            // 3. Multi-column container (:::columns)
            if context.syntax.allowsMultiColumnBlocks, trimmed == ":::columns" {
                let (columnsBlock, nextIdx) = parseColumnsBlock(lines: lines, startIndex: i, context: &context)
                blocks.append(columnsBlock)
                i = nextIdx
                continue
            }

            // 4. Tabbed container (:::tabs)
            if context.syntax.allowsInteractiveWidgets, trimmed == ":::tabs" {
                let (tabsBlock, nextIdx) = parseTabsBlock(lines: lines, startIndex: i, context: &context)
                blocks.append(tabsBlock)
                i = nextIdx
                continue
            }

            // 5. Standalone Progress Bar widget ([progress: ...])
            if context.syntax.allowsInteractiveWidgets,
               let progress = tryParseProgressBar(line: trimmed, lineNumber: lineNumber) {
                blocks.append(progress)
                i += 1
                continue
            }

            // 6. ATX Heading (# ... ######)
            if let heading = tryParseHeading(line: trimmed, lineNumber: lineNumber, context: &context) {
                blocks.append(heading)
                i += 1
                continue
            }

            // 7. Horizontal Rule
            if isHorizontalRule(trimmed) {
                blocks.append(.horizontalRule(lineNumber: lineNumber))
                i += 1
                continue
            }

            // 8. Standalone Embed (![[...]], ![alt](target), or <img src="...">)
            if trimmed.hasPrefix("![[") && trimmed.hasSuffix("]]") && trimmed.count > 5 {
                let inner = String(trimmed.dropFirst(3).dropLast(2))
                let ref = parseWikilinkInner(inner, raw: trimmed, isEmbed: true, lineNumber: lineNumber)
                context.wikilinks.append(ref)
                blocks.append(.embed(reference: ref, lineNumber: lineNumber))
                i += 1
                continue
            }
            if let mdImageRef = parseMarkdownImageBlock(trimmed, lineNumber: lineNumber) {
                context.wikilinks.append(mdImageRef)
                blocks.append(.embed(reference: mdImageRef, lineNumber: lineNumber))
                i += 1
                continue
            }

            // 9. Callout or Blockquote (> ...)
            if trimmed.hasPrefix(">") {
                let (quoteBlock, nextIdx) = parseQuoteOrCallout(lines: lines, startIndex: i, context: &context)
                blocks.append(quoteBlock)
                i = nextIdx
                continue
            }

            // 10. GFM Table
            if trimmed.contains("|"),
               i + 1 < lines.count,
               let alignments = parseTableDelimiterRow(lines[i + 1]) {
                let (tableBlock, nextIdx) = parseTable(lines: lines, startIndex: i, alignments: alignments, context: &context)
                blocks.append(tableBlock)
                i = nextIdx
                continue
            }

            // 11. Task List (- [ ] or - [x])
            if isTaskLine(trimmed) {
                let (taskBlock, nextIdx) = parseTaskList(lines: lines, startIndex: i, context: &context)
                blocks.append(taskBlock)
                i = nextIdx
                continue
            }

            // 12. Bullet List
            if isBulletLine(trimmed) {
                let (listBlock, nextIdx) = parseBulletList(lines: lines, startIndex: i, context: &context)
                blocks.append(listBlock)
                i = nextIdx
                continue
            }

            // 13. Ordered List
            if let startNum = orderedListPrefixNumber(trimmed) {
                let (listBlock, nextIdx) = parseOrderedList(lines: lines, startIndex: i, startNumber: startNum, context: &context)
                blocks.append(listBlock)
                i = nextIdx
                continue
            }

            // 13b. Footnote Definition ([^id]: content)
            if let nextIdx = tryParseFootnoteDefinition(lines: lines, startIndex: i, context: &context) {
                i = nextIdx
                continue
            }

            // 14. Paragraph (accumulate contiguous non-block lines)
            var paraLines: [String] = []
            while i < lines.count {
                let current = lines[i].trimmingCharacters(in: .whitespaces)
                if current.isEmpty { break }
                if let stopCondition, stopCondition(current) { break }
                if !paraLines.isEmpty && startsNewBlock(current, nextLine: i + 1 < lines.count ? lines[i + 1] : nil, syntax: context.syntax) {
                    break
                }
                paraLines.append(current)
                i += 1
            }

            var combinedInlines: [MarkdownInline] = []
            for (idx, pLine) in paraLines.enumerated() {
                if idx > 0 { combinedInlines.append(.softBreak) }
                combinedInlines.append(contentsOf: parseInlines(pLine, lineNumber: lineNumber + idx, context: &context))
            }
            blocks.append(.paragraph(inlines: combinedInlines, lineNumber: lineNumber))
        }

        return blocks
    }

    private static func startsNewBlock(_ trimmed: String, nextLine: String?, syntax: SyntaxExtensionSettings) -> Bool {
        if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { return true }
        if trimmed.hasPrefix("$$") { return true }
        if trimmed.hasPrefix("#") && tryParseHeadingPrefix(trimmed) != nil { return true }
        if trimmed.hasPrefix(">") { return true }
        if isHorizontalRule(trimmed) { return true }
        if isTaskLine(trimmed) || isBulletLine(trimmed) || orderedListPrefixNumber(trimmed) != nil { return true }
        if syntax.allowsDetailsBlocks && trimmed.lowercased().hasPrefix("<details") { return true }
        if syntax.htmlTagsPluginEnabled && startsHTMLBlock(trimmed, syntax: syntax) { return true }
        if syntax.allowsMultiColumnBlocks && trimmed == ":::columns" { return true }
        if syntax.allowsInteractiveWidgets && (trimmed == ":::tabs" || trimmed.lowercased().hasPrefix("[progress:")) { return true }
        if trimmed.hasPrefix("![[") && trimmed.hasSuffix("]]") { return true }
        if parseMarkdownImageBlock(trimmed, lineNumber: 1) != nil { return true }
        if parseHTMLImageBlock(trimmed, lineNumber: 1) != nil { return true }
        if isFootnoteDefinitionLine(trimmed) != nil { return true }
        if BlockEmbedResolver.parseStandaloneBlockID(trimmed) != nil { return true }
        if trimmed.contains("|"), let nextLine, parseTableDelimiterRow(nextLine) != nil { return true }
        return false
    }

    public static func findHeadingLine(matchingAnchor rawAnchor: String, in headings: [HeadingItem]) -> Int? {
        let stripped = rawAnchor.trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutHash = stripped.hasPrefix("#") ? String(stripped.dropFirst()) : stripped
        let decoded = (withoutHash.removingPercentEncoding ?? withoutHash).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decoded.isEmpty else { return nil }

        // Assign GitHub-style disambiguated anchors (-1, -2, ...) for duplicate heading slugs.
        var seenCounts: [String: Int] = [:]
        var disambiguatedAnchors: [String] = []
        disambiguatedAnchors.reserveCapacity(headings.count)
        for heading in headings {
            let base = heading.anchor
            let count = seenCounts[base, default: 0]
            seenCounts[base] = count + 1
            disambiguatedAnchors.append(count == 0 ? base : "\(base)-\(count)")
        }

        // 1. Exact anchor match (disambiguated first, then raw anchor).
        if let idx = disambiguatedAnchors.firstIndex(where: { $0.caseInsensitiveCompare(decoded) == .orderedSame }) {
            return headings[idx].lineNumber
        }
        if let match = headings.first(where: { $0.anchor.caseInsensitiveCompare(decoded) == .orderedSame }) {
            return match.lineNumber
        }

        // 2. Exact heading title match.
        if let match = headings.first(where: { $0.title.caseInsensitiveCompare(decoded) == .orderedSame }) {
            return match.lineNumber
        }

        // 3. Normalized loose slug match (e.g. "features" <-> "-features", collapsed hyphens).
        let looseQuery = normalizeLooseAnchor(decoded)
        guard !looseQuery.isEmpty else { return nil }
        for (idx, heading) in headings.enumerated() {
            if normalizeLooseAnchor(disambiguatedAnchors[idx]) == looseQuery
                || normalizeLooseAnchor(heading.anchor) == looseQuery
                || normalizeLooseAnchor(heading.title) == looseQuery {
                return heading.lineNumber
            }
        }
        return nil
    }

    private static func normalizeLooseAnchor(_ raw: String) -> String {
        let slug = raw.lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        var collapsed = ""
        var prevHyphen = false
        for ch in slug {
            if ch == "-" {
                if !prevHyphen && !collapsed.isEmpty {
                    collapsed.append(ch)
                    prevHyphen = true
                }
            } else {
                collapsed.append(ch)
                prevHyphen = false
            }
        }
        while collapsed.hasSuffix("-") { collapsed.removeLast() }
        return collapsed
    }

    // MARK: - Headings

    private static func tryParseHeadingPrefix(_ trimmed: String) -> (Int, String)? {
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level) else { return nil }
        let rest = String(trimmed.dropFirst(level))
        guard rest.isEmpty || rest.hasPrefix(" ") || rest.hasPrefix("\t") else { return nil }
        let title = rest.trimmingCharacters(in: .whitespaces)
        return (level, title)
    }

    /// Extracts optional Pandoc/Obsidian-style trailing `{#custom-anchor}` from a heading string.
    public static func extractHeadingCustomAnchor(from titleText: String) -> (cleanTitle: String, customAnchor: String?) {
        let trimmed = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix("}"),
              let openBrace = trimmed.range(of: "{#", options: .backwards),
              openBrace.upperBound < trimmed.index(before: trimmed.endIndex) else {
            return (titleText, nil)
        }
        let anchorPart = String(trimmed[openBrace.upperBound..<trimmed.index(before: trimmed.endIndex)])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !anchorPart.isEmpty,
              !anchorPart.contains(" "),
              !anchorPart.contains("{"),
              !anchorPart.contains("}") else {
            return (titleText, nil)
        }
        let clean = String(trimmed[..<openBrace.lowerBound]).trimmingCharacters(in: .whitespaces)
        return (clean, anchorPart)
    }

    /// Strips a trailing `{#custom-anchor}` token from parsed heading inlines for display rendering.
    public static func strippingHeadingCustomAnchor(from inlines: [MarkdownInline]) -> [MarkdownInline] {
        guard !inlines.isEmpty else { return inlines }
        let lastIdx = inlines.count - 1
        guard case .text(let tail) = inlines[lastIdx] else { return inlines }
        let extracted = extractHeadingCustomAnchor(from: tail)
        guard extracted.customAnchor != nil else { return inlines }
        var updated = inlines
        if extracted.cleanTitle.isEmpty {
            updated.removeLast()
        } else {
            updated[lastIdx] = .text(extracted.cleanTitle)
        }
        return updated
    }

    private static func tryParseHeading(line: String, lineNumber: Int, context: inout ParseContext) -> MarkdownBlock? {
        guard let (level, titleText) = tryParseHeadingPrefix(line) else { return nil }
        let inlines = parseInlines(titleText, lineNumber: lineNumber, context: &context)
        let withoutBlockID = BlockEmbedResolver.strippingTrailingBlockID(from: inlines)
        let displayInlines = strippingHeadingCustomAnchor(from: withoutBlockID)
        let plain = HTMLDocumentParser.decodeEntities(MarkdownInline.plainText(from: displayInlines))
        let (_, customAnchor) = extractHeadingCustomAnchor(from: titleText)
        let anchor = customAnchor ?? plain.lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        context.headings.append(HeadingItem(level: level, title: plain, anchor: anchor, lineNumber: lineNumber))
        return .heading(level: level, inlines: inlines, lineNumber: lineNumber)
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let noSpaces = trimmed.replacingOccurrences(of: " ", with: "")
        guard noSpaces.count >= 3 else { return false }
        return noSpaces.allSatisfy { $0 == "-" }
            || noSpaces.allSatisfy { $0 == "*" }
            || noSpaces.allSatisfy { $0 == "_" }
    }

    // MARK: - Quotes & Obsidian Callouts

    private static func parseQuoteOrCallout(
        lines: [String],
        startIndex: Int,
        context: inout ParseContext
    ) -> (MarkdownBlock, Int) {
        let lineNumber = startIndex + 1
        var innerLines: [String] = []
        var i = startIndex

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(">") else { break }
            var content = String(trimmed.dropFirst())
            if content.hasPrefix(" ") { content = String(content.dropFirst()) }
            innerLines.append(content)
            i += 1
        }

        if let first = innerLines.first,
           let calloutHeader = parseCalloutHeader(first) {
            let bodyLines = Array(innerLines.dropFirst())
            let bodyBlocks = parseBlocks(lines: bodyLines, startIndex: 0, stopCondition: nil, context: &context)
            return (
                .callout(
                    type: calloutHeader.type,
                    title: calloutHeader.title,
                    foldable: calloutHeader.foldable,
                    defaultCollapsed: calloutHeader.defaultCollapsed,
                    blocks: bodyBlocks,
                    lineNumber: lineNumber
                ),
                i
            )
        }

        let innerBlocks = parseBlocks(lines: innerLines, startIndex: 0, stopCondition: nil, context: &context)
        return (.blockquote(blocks: innerBlocks, lineNumber: lineNumber), i)
    }

    private static func parseCalloutHeader(_ line: String) -> (type: String, title: String, foldable: Bool, defaultCollapsed: Bool)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("[!"),
              let closeBracket = trimmed.firstIndex(of: "]") else {
            return nil
        }
        let typeStart = trimmed.index(trimmed.startIndex, offsetBy: 2)
        let rawType = String(trimmed[typeStart..<closeBracket]).trimmingCharacters(in: .whitespaces).lowercased()
        guard !rawType.isEmpty else { return nil }

        var after = String(trimmed[trimmed.index(after: closeBracket)...])
        var foldable = false
        var defaultCollapsed = false

        if after.hasPrefix("+") {
            foldable = true
            defaultCollapsed = false
            after = String(after.dropFirst())
        } else if after.hasPrefix("-") {
            foldable = true
            defaultCollapsed = true
            after = String(after.dropFirst())
        }

        let customTitle = after.trimmingCharacters(in: .whitespaces)
        let title = customTitle.isEmpty ? rawType.capitalized : customTitle
        return (rawType, title, foldable, defaultCollapsed)
    }

    // MARK: - Lists & Tasks

    private static func isTaskLine(_ trimmed: String) -> Bool {
        trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ")
            || trimmed.hasPrefix("* [ ] ") || trimmed.hasPrefix("* [x] ") || trimmed.hasPrefix("* [X] ")
            || trimmed == "- [ ]" || trimmed == "- [x]" || trimmed == "- [X]"
    }

    private static func isBulletLine(_ trimmed: String) -> Bool {
        guard !isTaskLine(trimmed) else { return false }
        return trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ")
    }

    private static func orderedListPrefixNumber(_ trimmed: String) -> Int? {
        guard let dotIndex = trimmed.firstIndex(of: ".") else { return nil }
        let digits = String(trimmed[..<dotIndex])
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber), let num = Int(digits) else { return nil }
        let afterDot = trimmed[trimmed.index(after: dotIndex)...]
        guard afterDot.hasPrefix(" ") || afterDot.isEmpty else { return nil }
        return num
    }

    private static func parseTaskList(lines: [String], startIndex: Int, context: inout ParseContext) -> (MarkdownBlock, Int) {
        let startLineNumber = startIndex + 1
        var items: [MarkdownTaskItem] = []
        var i = startIndex

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            guard isTaskLine(trimmed) else { break }
            let isChecked = trimmed.dropFirst(3).first?.lowercased() == "x"
            let content = trimmed.count > 6 ? String(trimmed.dropFirst(6)) : ""
            let inlines = parseInlines(content, lineNumber: i + 1, context: &context)
            items.append(MarkdownTaskItem(isChecked: isChecked, inlines: inlines, lineNumber: i + 1))
            i += 1
        }

        return (
            .taskList(
                items: items,
                showProgress: context.syntax.allowsInteractiveWidgets,
                lineNumber: startLineNumber
            ),
            i
        )
    }

    private static func leadingIndentWidth(_ line: String) -> Int {
        var width = 0
        for ch in line {
            if ch == " " {
                width += 1
            } else if ch == "\t" {
                width += 4
            } else {
                break
            }
        }
        return width
    }

    private static func parseBulletList(lines: [String], startIndex: Int, context: inout ParseContext) -> (MarkdownBlock, Int) {
        let startLineNumber = startIndex + 1
        let baseIndent = leadingIndentWidth(lines[startIndex])
        var items: [MarkdownListItem] = []
        var i = startIndex

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = leadingIndentWidth(line)

            if indent > baseIndent, !items.isEmpty {
                if isTaskLine(trimmed) {
                    let (childBlock, nextIdx) = parseTaskList(lines: lines, startIndex: i, context: &context)
                    items[items.count - 1].children.append(childBlock)
                    i = nextIdx
                    continue
                } else if isBulletLine(trimmed) {
                    let (childBlock, nextIdx) = parseBulletList(lines: lines, startIndex: i, context: &context)
                    items[items.count - 1].children.append(childBlock)
                    i = nextIdx
                    continue
                } else if let nestedStart = orderedListPrefixNumber(trimmed) {
                    let (childBlock, nextIdx) = parseOrderedList(lines: lines, startIndex: i, startNumber: nestedStart, context: &context)
                    items[items.count - 1].children.append(childBlock)
                    i = nextIdx
                    continue
                } else {
                    break
                }
            }

            if indent < baseIndent { break }
            guard isBulletLine(trimmed) else { break }
            let content = String(trimmed.dropFirst(2))
            let inlines = parseInlines(content, lineNumber: i + 1, context: &context)
            items.append(MarkdownListItem(inlines: inlines))
            i += 1
        }

        return (.bulletList(items: items, lineNumber: startLineNumber), i)
    }

    private static func parseOrderedList(lines: [String], startIndex: Int, startNumber: Int, context: inout ParseContext) -> (MarkdownBlock, Int) {
        let startLineNumber = startIndex + 1
        let baseIndent = leadingIndentWidth(lines[startIndex])
        var items: [MarkdownListItem] = []
        var i = startIndex

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = leadingIndentWidth(line)

            if indent > baseIndent, !items.isEmpty {
                if isTaskLine(trimmed) {
                    let (childBlock, nextIdx) = parseTaskList(lines: lines, startIndex: i, context: &context)
                    items[items.count - 1].children.append(childBlock)
                    i = nextIdx
                    continue
                } else if isBulletLine(trimmed) {
                    let (childBlock, nextIdx) = parseBulletList(lines: lines, startIndex: i, context: &context)
                    items[items.count - 1].children.append(childBlock)
                    i = nextIdx
                    continue
                } else if let nestedStart = orderedListPrefixNumber(trimmed) {
                    let (childBlock, nextIdx) = parseOrderedList(lines: lines, startIndex: i, startNumber: nestedStart, context: &context)
                    items[items.count - 1].children.append(childBlock)
                    i = nextIdx
                    continue
                } else {
                    break
                }
            }

            if indent < baseIndent { break }
            guard orderedListPrefixNumber(trimmed) != nil,
                  let dotIdx = trimmed.firstIndex(of: ".") else { break }
            let content = String(trimmed[trimmed.index(after: dotIdx)...]).trimmingCharacters(in: .whitespaces)
            let inlines = parseInlines(content, lineNumber: i + 1, context: &context)
            items.append(MarkdownListItem(inlines: inlines))
            i += 1
        }

        return (.orderedList(start: startNumber, items: items, lineNumber: startLineNumber), i)
    }

    // MARK: - GFM Tables

    private static func splitTableCells(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func parseTableDelimiterRow(_ line: String) -> [TableColumnAlignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") || trimmed.contains("-") else { return nil }
        let cells = splitTableCells(trimmed)
        guard !cells.isEmpty else { return nil }

        var alignments: [TableColumnAlignment] = []
        for cell in cells {
            guard !cell.isEmpty else { return nil }
            let leftColon = cell.hasPrefix(":")
            let rightColon = cell.hasSuffix(":")
            let core = cell.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !core.isEmpty, core.allSatisfy({ $0 == "-" }) else { return nil }
            if leftColon && rightColon {
                alignments.append(.center)
            } else if leftColon {
                alignments.append(.left)
            } else if rightColon {
                alignments.append(.right)
            } else {
                alignments.append(.none)
            }
        }
        return alignments
    }

    private static func parseTable(
        lines: [String],
        startIndex: Int,
        alignments: [TableColumnAlignment],
        context: inout ParseContext
    ) -> (MarkdownBlock, Int) {
        let lineNumber = startIndex + 1
        let headerCells = splitTableCells(lines[startIndex])
        let headers = headerCells.map { parseInlines($0, lineNumber: lineNumber, context: &context) }

        var rows: [[[MarkdownInline]]] = []
        var i = startIndex + 2

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed.contains("|") else { break }
            let rowCells = splitTableCells(trimmed)
            let parsedRow = (0..<max(headers.count, rowCells.count)).map { colIdx -> [MarkdownInline] in
                let text = colIdx < rowCells.count ? rowCells[colIdx] : ""
                return parseInlines(text, lineNumber: i + 1, context: &context)
            }
            rows.append(parsedRow)
            i += 1
        }

        return (.table(headers: headers, alignments: alignments, rows: rows, lineNumber: lineNumber), i)
    }

    // MARK: - <details> & Textra Extended Blocks

    private static func tryParseDetails(
        lines: [String],
        startIndex: Int,
        context: inout ParseContext
    ) -> (block: MarkdownBlock, nextIndex: Int)? {
        let firstTrimmed = lines[startIndex].trimmingCharacters(in: .whitespaces)
        guard let (openTagName, openAttrs, _, _) = HTMLDocumentParser.parseOpeningTag(in: firstTrimmed, at: firstTrimmed.startIndex),
              openTagName == "details" else {
            return nil
        }

        let lineNumber = startIndex + 1
        let isOpen = openAttrs["open"] != nil

        // Support single-line <details><summary>Title</summary>Body</details>.
        if strippingInlineBacktickSpans(from: firstTrimmed).lowercased().contains("</details>") {
            let summary = extractSummary(from: firstTrimmed) ?? "Details"
            var body = firstTrimmed
            if let sumEnd = body.range(of: "</summary>", options: .caseInsensitive) {
                body = String(body[sumEnd.upperBound...])
            } else if let detStart = body.range(of: ">") {
                body = String(body[detStart.upperBound...])
            }
            if let detEnd = body.range(of: "</details>", options: [.caseInsensitive, .backwards]) {
                body = String(body[..<detEnd.lowerBound])
            }
            let innerBlocks = parseBlocks(
                lines: [body.trimmingCharacters(in: .whitespaces)],
                startIndex: 0,
                stopCondition: nil,
                context: &context
            )
            return (.details(summary: summary, isOpen: isOpen, blocks: innerBlocks, lineNumber: lineNumber), startIndex + 1)
        }

        var summary = "Details"
        var hasSummary = false
        var bodyLines: [String] = []

        if let extractedFirst = extractSummary(from: firstTrimmed) {
            summary = extractedFirst
            hasSummary = true
            if let sumEnd = firstTrimmed.range(of: "</summary>", options: .caseInsensitive) {
                let trailing = String(firstTrimmed[sumEnd.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !trailing.isEmpty { bodyLines.append(trailing) }
            }
        } else if let openTagEnd = firstTrimmed.range(of: ">") {
            let trailing = String(firstTrimmed[openTagEnd.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !trailing.isEmpty { bodyLines.append(trailing) }
        }

        var depth = 1
        var activeFence: (char: Character, count: Int)? = nil
        var i = startIndex + 1
        var foundEnd = false

        while i < lines.count {
            let rawLine = lines[i]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if let fence = activeFence {
                if isClosingFence(trimmed, for: fence) {
                    activeFence = nil
                }
                bodyLines.append(rawLine)
                i += 1
                continue
            }

            if let openedFence = fenceOpening(in: trimmed) {
                activeFence = openedFence
                bodyLines.append(rawLine)
                i += 1
                continue
            }

            let delta = htmlTagNetDelta(tagName: "details", in: rawLine)
            if depth + delta <= 0 {
                if let closeRange = rawLine.range(of: "</details>", options: [.caseInsensitive, .backwards]) {
                    let prefix = String(rawLine[..<closeRange.lowerBound])
                    if !hasSummary, let extracted = extractSummary(from: prefix) {
                        summary = extracted
                        hasSummary = true
                        if let sumEnd = prefix.range(of: "</summary>", options: .caseInsensitive) {
                            let trailing = String(prefix[sumEnd.upperBound...]).trimmingCharacters(in: .whitespaces)
                            if !trailing.isEmpty { bodyLines.append(trailing) }
                        }
                    } else if !prefix.trimmingCharacters(in: .whitespaces).isEmpty {
                        bodyLines.append(prefix)
                    }
                }
                foundEnd = true
                i += 1
                break
            } else if delta != 0 {
                depth += delta
                bodyLines.append(rawLine)
                i += 1
                continue
            }

            if depth == 1 && !hasSummary, let extracted = extractSummary(from: trimmed) {
                summary = extracted
                hasSummary = true
                if let sumEnd = trimmed.range(of: "</summary>", options: .caseInsensitive) {
                    let trailing = String(trimmed[sumEnd.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !trailing.isEmpty { bodyLines.append(trailing) }
                }
                i += 1
                continue
            }

            bodyLines.append(rawLine)
            i += 1
        }

        guard foundEnd else { return nil }
        let innerBlocks = parseBlocks(lines: bodyLines, startIndex: 0, stopCondition: nil, context: &context)
        return (.details(summary: summary, isOpen: isOpen, blocks: innerBlocks, lineNumber: lineNumber), i)
    }

    // MARK: - Extended HTML5 & Legacy Blocks

    private static func startsHTMLBlock(_ trimmed: String, syntax: SyntaxExtensionSettings) -> Bool {
        if trimmed.hasPrefix("<!--") && syntax.allowsHTMLBlockStructure {
            return true
        }
        guard trimmed.hasPrefix("<"),
              let (tagName, _, _, afterTagIdx) = HTMLDocumentParser.parseOpeningTag(in: trimmed, at: trimmed.startIndex),
              HTMLTagCatalog.blockLevelTags.contains(tagName),
              HTMLTagCatalog.isAllowed(tagName, syntax: syntax) else {
            return false
        }
        if tagName == "details" && syntax.allowsDetailsBlocks {
            return true
        }
        // Only break paragraph for block-capable inline tags (input/progress/meter/spacer) when standalone on the line.
        if HTMLTagCatalog.inlineTagNames.contains(tagName) {
            let remainder = trimmed[afterTagIdx...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !remainder.isEmpty && !remainder.hasPrefix("<") {
                return false
            }
        }
        return true
    }

    private static func isExternalOrAnchorURL(_ urlString: String) -> Bool {
        let lower = urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.isEmpty
            || lower.hasPrefix("#")
            || lower.hasPrefix("http://")
            || lower.hasPrefix("https://")
            || lower.hasPrefix("mailto:")
            || lower.hasPrefix("tel:")
            || lower.hasPrefix("javascript:")
            || lower.hasPrefix("data:")
    }

    private static func indexHTMLBlockMetadata(rawHTML: String, startLineNumber: Int, context: inout ParseContext) {
        let trimmed = rawHTML.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("<!--") else { return }
        let nodes = HTMLDocumentParser.parseFragment(rawHTML)
        let rawLines = rawHTML.components(separatedBy: "\n")

        let wikilinkRegex = try? NSRegularExpression(pattern: #"(!?)\[\[([^\]]+)\]\]"#)
        let tagRegex = try? NSRegularExpression(pattern: #"(?:^|\s)#([A-Za-z][A-Za-z0-9_/-]*)"#)

        func findLineNumber(matching needle: String) -> Int {
            guard !needle.isEmpty else { return startLineNumber }
            if let offset = rawLines.firstIndex(where: { $0.localizedCaseInsensitiveContains(needle) }) {
                return startLineNumber + offset
            }
            return startLineNumber
        }

        func walk(_ list: [HTMLNode]) {
            for node in list {
                switch node {
                case .comment:
                    continue
                case .text(let s):
                    if let wikilinkRegex, s.contains("[[") {
                        let nsRange = NSRange(s.startIndex..<s.endIndex, in: s)
                        for match in wikilinkRegex.matches(in: s, range: nsRange) {
                            guard match.numberOfRanges >= 3,
                                  let fullRange = Range(match.range(at: 0), in: s),
                                  let exclRange = Range(match.range(at: 1), in: s),
                                  let innerRange = Range(match.range(at: 2), in: s) else { continue }
                            let isEmbed = !s[exclRange].isEmpty
                            let raw = String(s[fullRange])
                            let inner = String(s[innerRange])
                            let lineNum = findLineNumber(matching: raw)
                            context.wikilinks.append(parseWikilinkInner(inner, raw: raw, isEmbed: isEmbed, lineNumber: lineNum))
                        }
                    }
                    if let tagRegex, s.contains("#") {
                        let nsRange = NSRange(s.startIndex..<s.endIndex, in: s)
                        for match in tagRegex.matches(in: s, range: nsRange) {
                            guard match.numberOfRanges >= 2, let r = Range(match.range(at: 1), in: s) else { continue }
                            context.recordTag(String(s[r]))
                        }
                    }
                case .element(let el):
                    if ["style", "script", "pre", "code", "svg", "math", "textarea", "xmp", "listing", "plaintext"].contains(el.tag) {
                        continue
                    }
                    if el.tag.hasPrefix("h"), el.tag.count == 2, let level = Int(String(el.tag.dropFirst())), (1...6).contains(level) {
                        let title = HTMLDocumentParser.decodeEntities(el.plainText)
                            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !title.isEmpty {
                            let customAnchor = el.attribute("id")?.trimmingCharacters(in: .whitespacesAndNewlines)
                            let anchor = customAnchor.flatMap { $0.isEmpty ? nil : $0 } ?? title.lowercased()
                                .replacingOccurrences(of: " ", with: "-")
                                .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
                            let lineNum = findLineNumber(matching: "<\(el.tag)")
                            context.headings.append(HeadingItem(level: level, title: title, anchor: anchor, lineNumber: lineNum))
                        }
                    } else if el.tag == "a", let href = el.attribute("href")?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !href.isEmpty,
                              !isExternalOrAnchorURL(href) {
                        let decodedHref = href.removingPercentEncoding ?? href
                        let parsedTarget = VaultAssetResolver.parseTargetFragment(decodedHref)
                        if !parsedTarget.cleanPath.isEmpty {
                            let label = HTMLDocumentParser.decodeEntities(el.plainText)
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            let lineNum = findLineNumber(matching: href)
                            context.wikilinks.append(
                                WikilinkReference(
                                    raw: "<a href=\"\(href)\">\(label)</a>",
                                    target: parsedTarget.cleanPath,
                                    heading: parsedTarget.fragment,
                                    blockID: nil,
                                    alias: label.isEmpty ? nil : label,
                                    isEmbed: false,
                                    lineNumber: lineNum
                                )
                            )
                        }
                    }
                    walk(el.children)
                }
            }
        }

        walk(nodes)
    }

    private static func tryParseHTMLBlock(
        lines: [String],
        startIndex: Int,
        syntax: SyntaxExtensionSettings
    ) -> (block: MarkdownBlock, nextIndex: Int)? {
        let firstTrimmed = lines[startIndex].trimmingCharacters(in: .whitespaces)
        let lineNumber = startIndex + 1

        // HTML comment <!-- ... -->
        if firstTrimmed.hasPrefix("<!--") {
            guard syntax.allowsHTMLBlockStructure else { return nil }
            if let closeRange = firstTrimmed.range(of: "-->", range: firstTrimmed.index(firstTrimmed.startIndex, offsetBy: 4)..<firstTrimmed.endIndex) {
                let trailing = firstTrimmed[closeRange.upperBound...].trimmingCharacters(in: .whitespaces)
                if trailing.isEmpty {
                    return (.htmlBlock(rawHTML: lines[startIndex], lineNumber: lineNumber), startIndex + 1)
                }
                return nil
            }
            var i = startIndex + 1
            var collected = [lines[startIndex]]
            while i < lines.count {
                collected.append(lines[i])
                if lines[i].contains("-->") {
                    return (.htmlBlock(rawHTML: collected.joined(separator: "\n"), lineNumber: lineNumber), i + 1)
                }
                i += 1
            }
            return (.htmlBlock(rawHTML: collected.joined(separator: "\n"), lineNumber: lineNumber), lines.count)
        }

        guard firstTrimmed.hasPrefix("<"),
              let (tagName, _, isSelfClosing, afterTagIdx) = HTMLDocumentParser.parseOpeningTag(in: firstTrimmed, at: firstTrimmed.startIndex),
              HTMLTagCatalog.blockLevelTags.contains(tagName),
              HTMLTagCatalog.isAllowed(tagName, syntax: syntax) else {
            return nil
        }

        // If <details> fell through here (for instance an unclosed details), do not force-capture.
        if tagName == "details" && syntax.allowsDetailsBlocks {
            return nil
        }

        let trailingAfterOpen = firstTrimmed[afterTagIdx...].trimmingCharacters(in: .whitespacesAndNewlines)

        // If an element can also be inline (e.g. <progress>, <meter>, <input>, <spacer>, <iframe>) and has plain text prose after it on the same line, let inline parser handle the paragraph.
        if HTMLTagCatalog.inlineTagNames.contains(tagName) && !trailingAfterOpen.isEmpty && !trailingAfterOpen.hasPrefix("<") {
            let lowerClose = "</\(tagName)>"
            if let closeRange = firstTrimmed.range(of: lowerClose, options: .caseInsensitive) {
                let afterClose = firstTrimmed[closeRange.upperBound...].trimmingCharacters(in: .whitespaces)
                if !afterClose.isEmpty && !afterClose.hasPrefix("<") {
                    return nil
                }
            } else {
                return nil
            }
        }

        // Void or explicitly self-closing standalone HTML tags (<hr>, <meta>, <link>, <base>, <input>, <embed>, <spacer>, <isindex>, <frame>, etc.)
        if isSelfClosing || HTMLTagCatalog.voidTags.contains(tagName) {
            if trailingAfterOpen.isEmpty || trailingAfterOpen.hasPrefix("<!--") {
                return (.htmlBlock(rawHTML: lines[startIndex], lineNumber: lineNumber), startIndex + 1)
            }
            // Also allow multiple void tags (e.g. <meta ...><link ...>) on one line.
            if trailingAfterOpen.hasPrefix("<") {
                return (.htmlBlock(rawHTML: lines[startIndex], lineNumber: lineNumber), startIndex + 1)
            }
            return nil
        }

        // <plaintext> runs to end of document in HTML5.
        if tagName == "plaintext" {
            let raw = lines[startIndex...].joined(separator: "\n")
            return (.htmlBlock(rawHTML: raw, lineNumber: lineNumber), lines.count)
        }

        // Raw-text blocks (<style>, <script>, <xmp>, <listing>, <textarea>, <title>)
        if HTMLTagCatalog.rawTextTags.contains(tagName) {
            let closeToken = "</\(tagName)>"
            if firstTrimmed.range(of: closeToken, options: .caseInsensitive, range: afterTagIdx..<firstTrimmed.endIndex) != nil {
                return (.htmlBlock(rawHTML: lines[startIndex], lineNumber: lineNumber), startIndex + 1)
            }
            var i = startIndex + 1
            var collected = [lines[startIndex]]
            while i < lines.count {
                collected.append(lines[i])
                if lines[i].range(of: closeToken, options: .caseInsensitive) != nil {
                    return (.htmlBlock(rawHTML: collected.joined(separator: "\n"), lineNumber: lineNumber), i + 1)
                }
                i += 1
            }
            return nil
        }

        // Balanced container block with depth counting across single or multiple lines.
        var depth = 0
        var activeFence: (char: Character, count: Int)? = nil
        var i = startIndex
        var collected: [String] = []
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            collected.append(line)

            if let fence = activeFence {
                if isClosingFence(trimmed, for: fence) {
                    activeFence = nil
                }
                i += 1
                continue
            }
            if i > startIndex, let openedFence = fenceOpening(in: trimmed) {
                activeFence = openedFence
                i += 1
                continue
            }

            depth += htmlTagNetDelta(tagName: tagName, in: line)
            if depth <= 0 {
                return (.htmlBlock(rawHTML: collected.joined(separator: "\n"), lineNumber: lineNumber), i + 1)
            }
            i += 1
        }
        return nil
    }

    /// Replaces inline backtick code spans (e.g. `` `<details>` ``) with a space so HTML tag
    /// depth counting ignores literal tags shown in code examples.
    private static func strippingInlineBacktickSpans(from line: String) -> String {
        guard line.contains("`") else { return line }
        var output = ""
        output.reserveCapacity(line.count)
        var idx = line.startIndex

        while idx < line.endIndex {
            if line[idx] == "`" {
                var openEnd = idx
                var tickCount = 0
                while openEnd < line.endIndex && line[openEnd] == "`" {
                    tickCount += 1
                    openEnd = line.index(after: openEnd)
                }

                // Look for a closing run of exactly `tickCount` backticks.
                var scan = openEnd
                var matchedCloseEnd: String.Index? = nil
                while scan < line.endIndex {
                    if line[scan] == "`" {
                        var closeEnd = scan
                        var closeCount = 0
                        while closeEnd < line.endIndex && line[closeEnd] == "`" {
                            closeCount += 1
                            closeEnd = line.index(after: closeEnd)
                        }
                        if closeCount == tickCount {
                            matchedCloseEnd = closeEnd
                            break
                        }
                        scan = closeEnd
                    } else {
                        scan = line.index(after: scan)
                    }
                }

                if let closeEnd = matchedCloseEnd {
                    output.append(" ")
                    idx = closeEnd
                } else {
                    output.append(contentsOf: line[idx..<openEnd])
                    idx = openEnd
                }
            } else {
                output.append(line[idx])
                idx = line.index(after: idx)
            }
        }

        return output
    }

    private static func fenceOpening(in trimmedLine: String) -> (char: Character, count: Int)? {
        guard let first = trimmedLine.first, first == "`" || first == "~" else { return nil }
        var count = 0
        for ch in trimmedLine {
            if ch == first {
                count += 1
            } else {
                break
            }
        }
        return count >= 3 ? (first, count) : nil
    }

    private static func isClosingFence(_ trimmedLine: String, for fence: (char: Character, count: Int)) -> Bool {
        var count = 0
        var idx = trimmedLine.startIndex
        while idx < trimmedLine.endIndex && trimmedLine[idx] == fence.char {
            count += 1
            idx = trimmedLine.index(after: idx)
        }
        guard count >= fence.count else { return false }
        return trimmedLine[idx...].trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func htmlTagNetDelta(tagName: String, in line: String) -> Int {
        var delta = 0
        let lowerLine = strippingInlineBacktickSpans(from: line).lowercased()
        var scan = lowerLine.startIndex
        let openPrefix = "<\(tagName)"
        let closeTag = "</\(tagName)"

        while scan < lowerLine.endIndex {
            guard let lt = lowerLine[scan...].firstIndex(of: "<") else { break }
            if lowerLine[lt...].hasPrefix("<!--") {
                if let close = lowerLine[lt...].range(of: "-->") {
                    scan = close.upperBound
                    continue
                }
                break
            }
            if lowerLine[lt...].hasPrefix(closeTag) {
                if let after = lowerLine.index(lt, offsetBy: closeTag.count, limitedBy: lowerLine.endIndex),
                   after < lowerLine.endIndex,
                   let gt = lowerLine[after...].firstIndex(of: ">"),
                   lowerLine[after..<gt].trimmingCharacters(in: .whitespaces).isEmpty {
                    delta -= 1
                    scan = lowerLine.index(after: gt)
                    continue
                }
            } else if lowerLine[lt...].hasPrefix(openPrefix) {
                if let after = lowerLine.index(lt, offsetBy: openPrefix.count, limitedBy: lowerLine.endIndex),
                   after < lowerLine.endIndex,
                   (lowerLine[after] == ">" || lowerLine[after] == "/" || lowerLine[after].isWhitespace),
                   let gt = lowerLine[after...].firstIndex(of: ">") {
                    let selfClosing = gt > after && lowerLine[lowerLine.index(before: gt)] == "/"
                    if !selfClosing {
                        delta += 1
                    }
                    scan = lowerLine.index(after: gt)
                    continue
                }
            }
            scan = lowerLine.index(after: lt)
        }
        return delta
    }

    private static func extractSummary(from text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?is)<summary\b[^>]*>([\s\S]*?)</summary>"#) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseColumnsBlock(
        lines: [String],
        startIndex: Int,
        context: inout ParseContext
    ) -> (MarkdownBlock, Int) {
        let lineNumber = startIndex + 1
        var columnsLines: [[String]] = [[]]
        var i = startIndex + 1

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed == ":::" {
                i += 1
                break
            }
            if trimmed == "---" || trimmed == ":::column" {
                if !(columnsLines.last?.isEmpty ?? true) {
                    columnsLines.append([])
                }
                i += 1
                continue
            }
            columnsLines[columnsLines.count - 1].append(lines[i])
            i += 1
        }

        let parsedColumns = columnsLines
            .filter { !$0.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
            .map { parseBlocks(lines: $0, startIndex: 0, stopCondition: nil, context: &context) }

        return (.columns(columns: parsedColumns, lineNumber: lineNumber), i)
    }

    private static func parseTabsBlock(
        lines: [String],
        startIndex: Int,
        context: inout ParseContext
    ) -> (MarkdownBlock, Int) {
        let lineNumber = startIndex + 1
        var rawTabs: [(title: String, lines: [String])] = []
        var i = startIndex + 1

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed == ":::" {
                i += 1
                break
            }
            if trimmed.hasPrefix(":::tab ") {
                let title = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                rawTabs.append((title.isEmpty ? "Tab \(rawTabs.count + 1)" : title, []))
                i += 1
                continue
            }
            if rawTabs.isEmpty {
                rawTabs.append(("Tab 1", []))
            }
            rawTabs[rawTabs.count - 1].lines.append(lines[i])
            i += 1
        }

        let sections = rawTabs.map { tab in
            MarkdownTabSection(
                title: tab.title,
                blocks: parseBlocks(lines: tab.lines, startIndex: 0, stopCondition: nil, context: &context)
            )
        }
        return (.tabs(sections: sections, lineNumber: lineNumber), i)
    }

    private static func tryParseProgressBar(line: String, lineNumber: Int) -> MarkdownBlock? {
        let lower = line.lowercased()
        guard lower.hasPrefix("[progress:"), line.hasSuffix("]") else { return nil }
        let inner = String(line.dropFirst("[progress:".count).dropLast()).trimmingCharacters(in: .whitespaces)

        var label: String?
        var numberText = inner

        if let pipeIdx = inner.firstIndex(of: "|") {
            let rawLabel = String(inner[..<pipeIdx]).trimmingCharacters(in: .whitespaces)
            label = rawLabel.isEmpty ? nil : rawLabel
            numberText = String(inner[inner.index(after: pipeIdx)...]).trimmingCharacters(in: .whitespaces)
        }

        let cleaned = numberText.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        guard let value = Double(cleaned) else { return nil }
        let clamped = min(max(value, 0), 100)
        return .progressBar(label: label, percentage: clamped, lineNumber: lineNumber)
    }

    // MARK: - Footnotes

    private static func isFootnoteDefinitionLine(_ trimmed: String) -> (id: String, body: String)? {
        guard trimmed.hasPrefix("[^"),
              let closeRange = trimmed.range(of: "]:") else {
            return nil
        }
        let idStart = trimmed.index(trimmed.startIndex, offsetBy: 2)
        guard idStart < closeRange.lowerBound else { return nil }
        let footnoteID = String(trimmed[idStart..<closeRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        guard !footnoteID.isEmpty, !footnoteID.contains(" ") else { return nil }
        let body = String(trimmed[closeRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        return (footnoteID, body)
    }

    private static func tryParseFootnoteDefinition(
        lines: [String],
        startIndex: Int,
        context: inout ParseContext
    ) -> Int? {
        let trimmed = lines[startIndex].trimmingCharacters(in: .whitespaces)
        guard let (id, firstBody) = isFootnoteDefinitionLine(trimmed) else { return nil }

        let lineNumber = startIndex + 1
        var bodyParts: [String] = firstBody.isEmpty ? [] : [firstBody]
        var i = startIndex + 1

        while i < lines.count {
            let raw = lines[i]
            if raw.hasPrefix("    ") || raw.hasPrefix("\t") || raw.hasPrefix("  ") {
                let cont = raw.trimmingCharacters(in: .whitespaces)
                if !cont.isEmpty {
                    bodyParts.append(cont)
                }
                i += 1
            } else {
                break
            }
        }

        let combinedBody = bodyParts.joined(separator: " ")
        let inlines = parseInlines(combinedBody, lineNumber: lineNumber, context: &context)
        context.footnotes.append(MarkdownFootnote(id: id, inlines: inlines, lineNumber: lineNumber))
        return i
    }

    // MARK: - Inline Parsing

    /// Public helper for parsing a single inline string (e.g. a table cell) without block-level rules.
    public static func parseInlines(
        _ text: String,
        lineNumber: Int = 1,
        syntax: SyntaxExtensionSettings
    ) -> [MarkdownInline] {
        var context = ParseContext(syntax: syntax)
        return parseInlines(text, lineNumber: lineNumber, context: &context)
    }

    private static let escapablePunctuation: Set<Character> = [
        "\\", "*", "_", "~", "`", "[", "]", "^", "=", "$", "<", ">", "#"
    ]

    private static func parseInlines(
        _ text: String,
        lineNumber: Int,
        context: inout ParseContext
    ) -> [MarkdownInline] {
        var result: [MarkdownInline] = []
        var buffer = ""
        var idx = text.startIndex

        func flushBuffer() {
            if !buffer.isEmpty {
                result.append(.text(buffer))
                buffer = ""
            }
        }

        while idx < text.endIndex {
            // 0. Backslash escape preserves literal Markdown punctuation.
            if text[idx] == "\\" {
                let next = text.index(after: idx)
                if next < text.endIndex, escapablePunctuation.contains(text[next]) {
                    buffer.append(text[next])
                    idx = text.index(after: next)
                    continue
                }
            }

            // 1. Inline code (`...`)
            if text[idx] == "`" {
                let afterTick = text.index(after: idx)
                if let endTick = text[afterTick...].firstIndex(of: "`") {
                    flushBuffer()
                    result.append(.inlineCode(String(text[afterTick..<endTick])))
                    idx = text.index(after: endTick)
                    continue
                }
            }

            // 1b. Inline LaTeX Math ($...$)
            if text[idx] == "$", !text[idx...].hasPrefix("$$") {
                let afterDollar = text.index(after: idx)
                if afterDollar < text.endIndex,
                   !text[afterDollar].isWhitespace,
                   let closeDollar = text[afterDollar...].firstIndex(of: "$"),
                   closeDollar > afterDollar {
                    let beforeClose = text.index(before: closeDollar)
                    if !text[beforeClose].isWhitespace {
                        let latex = String(text[afterDollar..<closeDollar])
                        if !latex.contains("\n") {
                            flushBuffer()
                            result.append(.inlineMath(latex))
                            idx = text.index(after: closeDollar)
                            continue
                        }
                    }
                }
            }

            // 2. Embed or Wikilink (![[...]] or [[...]])
            if text[idx...].hasPrefix("![[") || text[idx...].hasPrefix("[[") {
                let isEmbed = text[idx] == "!"
                let prefixLen = isEmbed ? 3 : 2
                let innerStart = text.index(idx, offsetBy: prefixLen)
                if let closeRange = text[innerStart...].range(of: "]]") {
                    flushBuffer()
                    let inner = String(text[innerStart..<closeRange.lowerBound])
                    let raw = String(text[idx..<closeRange.upperBound])
                    let ref = parseWikilinkInner(inner, raw: raw, isEmbed: isEmbed, lineNumber: lineNumber)
                    context.wikilinks.append(ref)
                    result.append(.wikilink(ref))
                    idx = closeRange.upperBound
                    continue
                }
            }

            // 3. Textra Status Badge ([badge:color:label])
            if context.syntax.allowsInteractiveWidgets,
               text[idx...].hasPrefix("[badge:"),
               let closeIdx = text[idx...].firstIndex(of: "]") {
                let innerStart = text.index(idx, offsetBy: 7)
                let inner = String(text[innerStart..<closeIdx])
                let parts = inner.split(separator: ":", maxSplits: 1).map(String.init)
                flushBuffer()
                if parts.count == 2 {
                    result.append(.badge(color: parts[0].trimmingCharacters(in: .whitespaces), label: parts[1].trimmingCharacters(in: .whitespaces)))
                } else {
                    result.append(.badge(color: nil, label: inner.trimmingCharacters(in: .whitespaces)))
                }
                idx = text.index(after: closeIdx)
                continue
            }

            // 3b. Footnote reference ([^id])
            if text[idx...].hasPrefix("[^"),
               let closeBracket = text[idx...].firstIndex(of: "]") {
                let idStart = text.index(idx, offsetBy: 2)
                if idStart < closeBracket {
                    let footnoteID = String(text[idStart..<closeBracket])
                    if !footnoteID.isEmpty && !footnoteID.contains(" ") && !footnoteID.contains("\n") {
                        flushBuffer()
                        result.append(.footnoteRef(footnoteID))
                        idx = text.index(after: closeBracket)
                        continue
                    }
                }
            }

            // 3c. Inline Markdown Image (![alt](target))
            if text[idx...].hasPrefix("![") {
                let altStart = text.index(idx, offsetBy: 2)
                if let closeBracket = text[altStart...].firstIndex(of: "]") {
                    let afterBracket = text.index(after: closeBracket)
                    if afterBracket < text.endIndex,
                       text[afterBracket] == "(",
                       let closeParen = text[afterBracket...].firstIndex(of: ")") {
                        let raw = String(text[idx...closeParen])
                        if let ref = parseMarkdownImageBlock(raw, lineNumber: lineNumber) {
                            flushBuffer()
                            context.wikilinks.append(ref)
                            result.append(.wikilink(ref))
                            idx = text.index(after: closeParen)
                            continue
                        }
                    }
                }
            }

            // 4. Markdown Link ([label](url))
            if text[idx] == "[",
               let closeBracket = text[idx...].firstIndex(of: "]") {
                let afterBracket = text.index(after: closeBracket)
                if afterBracket < text.endIndex,
                   text[afterBracket] == "(",
                   let closeParen = text[afterBracket...].firstIndex(of: ")") {
                    flushBuffer()
                    let label = String(text[text.index(after: idx)..<closeBracket])
                    let dest = String(text[text.index(after: afterBracket)..<closeParen])
                    result.append(.markdownLink(label: label, destination: dest))
                    idx = text.index(after: closeParen)
                    continue
                }
            }

            // 5. Keyboard shortcut tag (<kbd>...</kbd>)
            // 5. Keyboard shortcut tag (<kbd>...</kbd>)
            if context.syntax.allowsKeyboardTags,
               text[idx] == "<",
               let openRange = text.range(of: "<kbd>", options: [.anchored, .caseInsensitive], range: idx..<text.endIndex),
               let closeRange = text.range(of: "</kbd>", options: .caseInsensitive, range: openRange.upperBound..<text.endIndex) {
                flushBuffer()
                let keyText = String(text[openRange.upperBound..<closeRange.lowerBound])
                result.append(.keyboard(keyText))
                idx = closeRange.upperBound
                continue
            }

            // 5b. Inline HTML formatting tags (<b>, <strong>, <i>, <em>, <s>, <del>, <code>, <mark>, <sup>, <sub>, <br>)
            if text[idx] == "<",
               let (htmlInline, nextIdx) = tryParseInlineHTMLTag(in: text, at: idx, lineNumber: lineNumber, context: &context) {
                flushBuffer()
                result.append(htmlInline)
                idx = nextIdx
                continue
            }

            // 6. Colored or plain Highlight (==color:text== or ==text==)
            if context.syntax.allowsColoredHighlights,
               text[idx...].hasPrefix("==") {
                let innerStart = text.index(idx, offsetBy: 2)
                if let closeRange = text[innerStart...].range(of: "=="),
                   closeRange.lowerBound > innerStart {
                    flushBuffer()
                    let inner = String(text[innerStart..<closeRange.lowerBound])
                    let (color, content) = extractHighlightColor(inner)
                    result.append(.highlight(color: color, parseInlines(content, lineNumber: lineNumber, context: &context)))
                    idx = closeRange.upperBound
                    continue
                }
            }

            // 7. Bold (**...** or __...__)
            if text[idx...].hasPrefix("**") || text[idx...].hasPrefix("__") {
                let marker = String(text[idx..<text.index(idx, offsetBy: 2)])
                let innerStart = text.index(idx, offsetBy: 2)
                if let closeRange = text[innerStart...].range(of: marker),
                   closeRange.lowerBound > innerStart {
                    flushBuffer()
                    let inner = String(text[innerStart..<closeRange.lowerBound])
                    result.append(.bold(parseInlines(inner, lineNumber: lineNumber, context: &context)))
                    idx = closeRange.upperBound
                    continue
                }
            }

            // 8. Strikethrough (~~...~~)
            if text[idx...].hasPrefix("~~") {
                let innerStart = text.index(idx, offsetBy: 2)
                if let closeRange = text[innerStart...].range(of: "~~"),
                   closeRange.lowerBound > innerStart {
                    flushBuffer()
                    let inner = String(text[innerStart..<closeRange.lowerBound])
                    result.append(.strikethrough(parseInlines(inner, lineNumber: lineNumber, context: &context)))
                    idx = closeRange.upperBound
                    continue
                }
            }

            // 9. Italic (*...* or _..._)
            if text[idx] == "*" || text[idx] == "_" {
                let marker = text[idx]
                let innerStart = text.index(after: idx)
                if innerStart < text.endIndex,
                   text[innerStart] != " ",
                   let endIdx = findClosingSingleMarker(marker, in: text, from: innerStart) {
                    flushBuffer()
                    let inner = String(text[innerStart..<endIdx])
                    result.append(.italic(parseInlines(inner, lineNumber: lineNumber, context: &context)))
                    idx = text.index(after: endIdx)
                    continue
                }
            }

            // 10. Superscript (^sup^)
            if context.syntax.allowsSuperSubScript, text[idx] == "^" {
                let innerStart = text.index(after: idx)
                if innerStart < text.endIndex,
                   text[innerStart] != " ",
                   let endIdx = text[innerStart...].firstIndex(of: "^"),
                   endIdx > innerStart {
                    flushBuffer()
                    let inner = String(text[innerStart..<endIdx])
                    result.append(.superscript(parseInlines(inner, lineNumber: lineNumber, context: &context)))
                    idx = text.index(after: endIdx)
                    continue
                }
            }

            // 11. Subscript (~sub~) — avoid colliding with ~~strikethrough~~
            if context.syntax.allowsSuperSubScript,
               text[idx] == "~",
               !text[idx...].hasPrefix("~~") {
                let innerStart = text.index(after: idx)
                if innerStart < text.endIndex,
                   text[innerStart] != " ",
                   let endIdx = text[innerStart...].firstIndex(of: "~"),
                   endIdx > innerStart {
                    flushBuffer()
                    let inner = String(text[innerStart..<endIdx])
                    result.append(.subscriptText(parseInlines(inner, lineNumber: lineNumber, context: &context)))
                    idx = text.index(after: endIdx)
                    continue
                }
            }

            // 12. Nested Hashtag (#tag/subtag)
            if text[idx] == "#", isTagBoundaryBefore(idx, in: text) {
                let tagStart = text.index(after: idx)
                var scan = tagStart
                while scan < text.endIndex {
                    let ch = text[scan]
                    if ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == "/" {
                        scan = text.index(after: scan)
                    } else {
                        break
                    }
                }
                if scan > tagStart {
                    let tagName = String(text[tagStart..<scan])
                    // Ignore pure numeric anchors such as #123.
                    if !tagName.allSatisfy(\.isNumber) {
                        flushBuffer()
                        context.recordTag(tagName)
                        result.append(.tag(tagName))
                        idx = scan
                        continue
                    }
                }
            }

            buffer.append(text[idx])
            idx = text.index(after: idx)
        }

        flushBuffer()
        return result
    }

    private static let supportedSimpleInlineHTMLTags: Set<String> = [
        "b", "strong", "i", "em", "u", "ins", "s", "del", "code", "mark", "sup", "sub"
    ]

    private static let extendedPairedInlineHTMLTags: Set<String> = [
        "a", "span", "small", "cite", "q", "dfn", "abbr", "ruby", "rt", "rp",
        "data", "time", "var", "samp", "bdi", "bdo", "label", "button",
        "output", "progress", "meter", "kbd",
        "font", "acronym", "big", "strike", "tt", "nobr", "blink"
    ]

    private static func tryParseInlineHTMLTag(
        in text: String,
        at idx: String.Index,
        lineNumber: Int,
        context: inout ParseContext
    ) -> (MarkdownInline, String.Index)? {
        // Inline HTML comment <!-- ... -->
        if text[idx...].hasPrefix("<!--") {
            guard context.syntax.allowsHTMLBlockStructure else { return nil }
            let bodyStart = text.index(idx, offsetBy: 4)
            if let closeRange = text[bodyStart...].range(of: "-->") {
                let commentText = String(text[bodyStart..<closeRange.lowerBound])
                return (.inlineHTMLVoid(tag: "!--", attributes: ["text": commentText]), closeRange.upperBound)
            }
            return nil
        }

        guard let (tagName, attrs, isSelfClosing, afterOpenTag) = HTMLDocumentParser.parseOpeningTag(in: text, at: idx) else {
            return nil
        }

        if tagName == "br" {
            return (.softBreak, afterOpenTag)
        }

        // Inline void tags (<wbr>, inline <img>, <input>, <spacer>)
        if HTMLTagCatalog.voidTags.contains(tagName) || isSelfClosing {
            guard HTMLTagCatalog.isKnownHTMLTag(tagName),
                  HTMLTagCatalog.isAllowed(tagName, syntax: context.syntax) else {
                return nil
            }
            if tagName == "wbr" || tagName == "img" || tagName == "input" || tagName == "spacer" {
                return (.inlineHTMLVoid(tag: tagName, attributes: attrs), afterOpenTag)
            }
            return nil
        }

        let isSimpleFormatting = supportedSimpleInlineHTMLTags.contains(tagName)
        let isExtendedInline = extendedPairedInlineHTMLTags.contains(tagName)
        guard isSimpleFormatting || isExtendedInline else { return nil }

        if (tagName == "u" || tagName == "ins") && !context.syntax.allowsUnderlineTags {
            return nil
        }
        if tagName == "kbd" && !context.syntax.allowsKeyboardTags {
            return nil
        }
        if !HTMLTagCatalog.isAllowed(tagName, syntax: context.syntax) {
            return nil
        }

        // Depth-counted search for matching </tagName> so nested identical tags work cleanly.
        let lowerOpenPrefix = "<\(tagName)"
        let lowerCloseTag = "</\(tagName)>"
        var depth = 1
        var searchIdx = afterOpenTag

        while searchIdx < text.endIndex {
            if text[searchIdx] == "<" {
                if let closeRange = text.range(of: lowerCloseTag, options: [.anchored, .caseInsensitive], range: searchIdx..<text.endIndex) {
                    depth -= 1
                    if depth == 0 {
                        let inner = String(text[afterOpenTag..<searchIdx])
                        let endIdx = closeRange.upperBound

                        // Preserve attributes/CSS cleanly via .styledHTML whenever present (or for extended tags).
                        if attrs.isEmpty {
                            switch tagName {
                            case "b", "strong":
                                return (.bold(parseInlines(inner, lineNumber: lineNumber, context: &context)), endIdx)
                            case "i", "em":
                                return (.italic(parseInlines(inner, lineNumber: lineNumber, context: &context)), endIdx)
                            case "u", "ins":
                                return (.underline(parseInlines(inner, lineNumber: lineNumber, context: &context)), endIdx)
                            case "s", "del":
                                return (.strikethrough(parseInlines(inner, lineNumber: lineNumber, context: &context)), endIdx)
                            case "code":
                                return (.inlineCode(HTMLDocumentParser.decodeEntities(inner)), endIdx)
                            case "mark":
                                return (.highlight(color: nil, parseInlines(inner, lineNumber: lineNumber, context: &context)), endIdx)
                            case "sup":
                                return (.superscript(parseInlines(inner, lineNumber: lineNumber, context: &context)), endIdx)
                            case "sub":
                                return (.subscriptText(parseInlines(inner, lineNumber: lineNumber, context: &context)), endIdx)
                            case "kbd":
                                return (.keyboard(inner), endIdx)
                            default:
                                break
                            }
                        } else if isSimpleFormatting && !context.syntax.allowsHTMLInlineSemantics {
                            return nil
                        }

                        if tagName == "code" || tagName == "tt" || tagName == "samp" {
                            return (.styledHTML(tag: tagName, attributes: attrs, children: [.text(HTMLDocumentParser.decodeEntities(inner))]), endIdx)
                        }
                        if tagName == "a", let href = attrs["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !href.isEmpty,
                           !isExternalOrAnchorURL(href) {
                            let decodedHref = href.removingPercentEncoding ?? href
                            let parsedTarget = VaultAssetResolver.parseTargetFragment(decodedHref)
                            if !parsedTarget.cleanPath.isEmpty {
                                let label = HTMLDocumentParser.decodeEntities(inner).trimmingCharacters(in: .whitespacesAndNewlines)
                                context.wikilinks.append(
                                    WikilinkReference(
                                        raw: String(text[idx..<endIdx]),
                                        target: parsedTarget.cleanPath,
                                        heading: parsedTarget.fragment,
                                        blockID: nil,
                                        alias: label.isEmpty ? nil : label,
                                        isEmbed: false,
                                        lineNumber: lineNumber
                                    )
                                )
                            }
                        }
                        let children = parseInlines(inner, lineNumber: lineNumber, context: &context)
                        return (.styledHTML(tag: tagName, attributes: attrs, children: children), endIdx)
                    }
                    searchIdx = closeRange.upperBound
                    continue
                }
                if let openRange = text.range(of: lowerOpenPrefix, options: [.anchored, .caseInsensitive], range: searchIdx..<text.endIndex) {
                    let afterCandidate = openRange.upperBound
                    if afterCandidate < text.endIndex,
                       (text[afterCandidate] == ">" || text[afterCandidate].isWhitespace),
                       let closeBracket = text[afterCandidate...].firstIndex(of: ">") {
                        depth += 1
                        searchIdx = text.index(after: closeBracket)
                        continue
                    }
                }
            }
            searchIdx = text.index(after: searchIdx)
        }
        return nil
    }

    private static func findClosingSingleMarker(_ marker: Character, in text: String, from start: String.Index) -> String.Index? {
        var scan = start
        while scan < text.endIndex {
            if text[scan] == "\\" {
                let next = text.index(after: scan)
                if next < text.endIndex {
                    scan = text.index(after: next)
                    continue
                }
            }
            if text[scan] == marker {
                let next = text.index(after: scan)
                if next < text.endIndex && text[next] == marker {
                    // Skip double markers belonging to bold.
                    scan = text.index(after: next)
                    continue
                }
                if scan > start {
                    return scan
                }
            }
            scan = text.index(after: scan)
        }
        return nil
    }

    private static func isTagBoundaryBefore(_ index: String.Index, in text: String) -> Bool {
        if index == text.startIndex { return true }
        let prev = text[text.index(before: index)]
        return prev.isWhitespace || prev == "(" || prev == "["
    }

    private static func extractHighlightColor(_ inner: String) -> (String?, String) {
        let supportedColors: Set<String> = ["yellow", "green", "blue", "pink", "red", "purple", "orange", "cyan"]
        if let colon = inner.firstIndex(of: ":") {
            let prefix = String(inner[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            if supportedColors.contains(prefix) {
                let content = String(inner[inner.index(after: colon)...])
                return (prefix, content)
            }
        }
        return (nil, inner)
    }

    /// Parses the interior of `[[Note#Heading|Alias]]` or `[[Note#^block|Alias]]`.
    public static func parseWikilinkInner(
        _ inner: String,
        raw: String,
        isEmbed: Bool,
        lineNumber: Int
    ) -> WikilinkReference {
        var mainPart = inner
        var alias: String?

        if let pipeIdx = inner.firstIndex(of: "|") {
            mainPart = String(inner[..<pipeIdx])
            alias = String(inner[inner.index(after: pipeIdx)...]).trimmingCharacters(in: .whitespaces)
        }

        var target = mainPart.trimmingCharacters(in: .whitespaces)
        var heading: String?
        var blockID: String?

        if let hashIdx = mainPart.firstIndex(of: "#") {
            target = String(mainPart[..<hashIdx]).trimmingCharacters(in: .whitespaces)
            let fragment = String(mainPart[mainPart.index(after: hashIdx)...]).trimmingCharacters(in: .whitespaces)
            if fragment.hasPrefix("^") {
                blockID = String(fragment.dropFirst())
            } else if !fragment.isEmpty {
                heading = fragment
            }
        }

        return WikilinkReference(
            raw: raw,
            target: target,
            heading: heading,
            blockID: blockID,
            alias: alias,
            isEmbed: isEmbed,
            lineNumber: lineNumber
        )
    }

    private static func parseMarkdownImageBlock(_ trimmed: String, lineNumber: Int) -> WikilinkReference? {
        guard trimmed.hasPrefix("!["), trimmed.hasSuffix(")"),
              let closeBracket = trimmed.range(of: "]("),
              closeBracket.lowerBound >= trimmed.index(trimmed.startIndex, offsetBy: 2) else {
            return nil
        }

        let altStart = trimmed.index(trimmed.startIndex, offsetBy: 2)
        let alt = String(trimmed[altStart..<closeBracket.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let destStart = closeBracket.upperBound
        let destEnd = trimmed.index(before: trimmed.endIndex)
        guard destStart < destEnd else { return nil }

        var destRaw = String(trimmed[destStart..<destEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
        if destRaw.hasPrefix("<"), let closeAngle = destRaw.firstIndex(of: ">") {
            destRaw = String(destRaw[destRaw.index(after: destRaw.startIndex)..<closeAngle])
        } else if let quoteIdx = destRaw.firstIndex(where: { $0 == "\"" || $0 == "'" }) {
            destRaw = String(destRaw[..<quoteIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !destRaw.isEmpty else { return nil }

        let parsed = VaultAssetResolver.parseTargetFragment(destRaw)
        guard !parsed.cleanPath.isEmpty else { return nil }

        return WikilinkReference(
            raw: trimmed,
            target: parsed.cleanPath,
            heading: parsed.fragment,
            blockID: nil,
            alias: alt.isEmpty ? nil : alt,
            isEmbed: true,
            lineNumber: lineNumber
        )
    }

    private static func parseHTMLImageBlock(_ trimmed: String, lineNumber: Int) -> WikilinkReference? {
        let lower = trimmed.lowercased()
        guard lower.hasPrefix("<img"), trimmed.hasSuffix(">") else { return nil }
        // Route styled or interactive image-mapped HTML <img> elements through NativeHTMLMediaView.
        if lower.contains("style=") || lower.contains("class=") || lower.contains("usemap=") {
            return nil
        }
        guard let src = extractHTMLAttribute("src", from: trimmed), !src.isEmpty else { return nil }

        let alt = extractHTMLAttribute("alt", from: trimmed)
        let width = extractHTMLAttribute("width", from: trimmed)
        let alias = (width?.isEmpty == false ? width : nil) ?? (alt?.isEmpty == false ? alt : nil)
        let parsed = VaultAssetResolver.parseTargetFragment(src)
        guard !parsed.cleanPath.isEmpty else { return nil }

        return WikilinkReference(
            raw: trimmed,
            target: parsed.cleanPath,
            heading: parsed.fragment,
            blockID: nil,
            alias: alias,
            isEmbed: true,
            lineNumber: lineNumber
        )
    }

    private static func extractHTMLAttribute(_ name: String, from html: String) -> String? {
        let pattern = #"(?i)\b"# + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)) else {
            return nil
        }
        for groupIdx in 1...3 {
            let range = match.range(at: groupIdx)
            if range.location != NSNotFound, let swiftRange = Range(range, in: html) {
                return String(html[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }
}
