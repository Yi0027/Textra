//
//  StandardMarkdownTextView.swift
//  Textra
//
//  Native TextKit 2 editor (NSTextView on macOS, UITextView on iOS/iPadOS) supporting both:
//  - Live Preview: hides Markdown delimiters on inactive lines while styling headings, links, and highlights.
//  - Raw Source: keeps all Markdown syntax visible with full semantic syntax highlighting.
//

import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

// MARK: - Shared Platform-Agnostic Live Preview & Raw Source Highlighter

@MainActor
fileprivate enum MarkdownSyntaxHighlighter {
    struct StyleSignature: Equatable {
        let textLength: Int
        let textHash: Int
        let subMode: StandardEditorSubMode
        let syntax: SyntaxExtensionSettings
        let fontSize: Double
        let lineSpacing: Double
        let activeLineRange: NSRange?
        let highlightedLineNumber: Int?
        let paletteKey: String
    }

    static func makeSignature(
        text: String,
        selectedRange: NSRange,
        subMode: StandardEditorSubMode,
        syntax: SyntaxExtensionSettings,
        fontSize: Double,
        lineSpacing: Double,
        highlightedLineNumber: Int?,
        palette: TextraThemePalette
    ) -> StyleSignature {
        let nsString = text as NSString
        let activeLineRange: NSRange?
        if subMode == .livePreview {
            let clampedLoc = min(max(0, selectedRange.location), nsString.length)
            let clampedLen = min(max(0, selectedRange.length), max(0, nsString.length - clampedLoc))
            activeLineRange = nsString.lineRange(for: NSRange(location: clampedLoc, length: clampedLen))
        } else {
            activeLineRange = nil
        }
        let paletteKey = String(describing: (
            palette.editorBackground,
            palette.accent,
            palette.primaryText
        ))
        return StyleSignature(
            textLength: nsString.length,
            textHash: text.hashValue,
            subMode: subMode,
            syntax: syntax,
            fontSize: fontSize,
            lineSpacing: lineSpacing,
            activeLineRange: activeLineRange,
            highlightedLineNumber: highlightedLineNumber,
            paletteKey: paletteKey
        )
    }

    static func applyStyling(
        to storage: NSTextStorage,
        fullString: String,
        selectedRange: NSRange,
        subMode: StandardEditorSubMode,
        syntax: SyntaxExtensionSettings,
        palette: TextraThemePalette,
        fontSize: Double,
        lineSpacing: Double,
        highlightedLineNumber: Int?
    ) {
        let nsString = fullString as NSString
        let fullRange = NSRange(location: 0, length: nsString.length)
        guard fullRange.length > 0 else { return }

        let isRaw = subMode == .rawSource
        let baseFont: TextraPlatformFont = isRaw
            ? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            : .systemFont(ofSize: fontSize, weight: .regular)

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = lineSpacing

        let clampedLoc = min(max(0, selectedRange.location), nsString.length)
        let clampedLen = min(max(0, selectedRange.length), max(0, nsString.length - clampedLoc))
        let activeRange = NSRange(location: clampedLoc, length: clampedLen)
        let activeLineRange = nsString.lineRange(for: activeRange)

        storage.beginEditing()
        storage.setAttributes([
            .font: baseFont,
            .foregroundColor: TextraPlatformColor(palette.primaryText),
            .paragraphStyle: paragraphStyle
        ], range: fullRange)

        var insideCodeFence = false
        var index = 0
        var lineNumber = 1
        var inFrontmatter = false

        while index < nsString.length {
            let lineRange = nsString.lineRange(for: NSRange(location: index, length: 0))
            let lineText = nsString.substring(with: lineRange)
            let trimmed = lineText.trimmingCharacters(in: .whitespacesAndNewlines)
            let isCursorOnLine = NSIntersectionRange(lineRange, activeLineRange).length > 0
                || (activeRange.location >= lineRange.location && activeRange.location <= NSMaxRange(lineRange))

            // YAML frontmatter highlight
            if lineNumber == 1 && trimmed == "---" {
                inFrontmatter = true
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.syntaxMarker), range: lineRange)
                index = NSMaxRange(lineRange)
                lineNumber += 1
                continue
            }
            if inFrontmatter {
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.secondaryText), range: lineRange)
                storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: max(12, fontSize - 1), weight: .regular), range: lineRange)
                if trimmed == "---" || trimmed == "..." {
                    inFrontmatter = false
                }
                index = NSMaxRange(lineRange)
                lineNumber += 1
                continue
            }

            // Fenced code blocks
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                insideCodeFence.toggle()
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.syntaxMarker), range: lineRange)
                storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: max(12, fontSize - 1), weight: .regular), range: lineRange)
                index = NSMaxRange(lineRange)
                lineNumber += 1
                continue
            }

            if insideCodeFence {
                storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: max(12, fontSize - 1), weight: .regular), range: lineRange)
                storage.addAttribute(.backgroundColor, value: TextraPlatformColor(palette.cardBackground), range: lineRange)
                index = NSMaxRange(lineRange)
                lineNumber += 1
                continue
            }

            // Headings
            if let headingMatch = matchHeading(line: lineText) {
                let level = headingMatch.level
                let sizeBoost = CGFloat(max(0, 14 - level * 2))
                let headingFont: TextraPlatformFont = isRaw
                    ? .monospacedSystemFont(ofSize: fontSize + (sizeBoost * 0.4), weight: .bold)
                    : .systemFont(ofSize: fontSize + sizeBoost, weight: .bold)
                storage.addAttribute(.font, value: headingFont, range: lineRange)

                let prefixRange = NSRange(location: lineRange.location, length: min(headingMatch.prefixLength, lineRange.length))
                applyDelimiterStyle(range: prefixRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            }

            // Horizontal Rules
            if isHorizontalRuleLine(trimmed) {
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.border), range: lineRange)
            }

            // Bullet, Ordered, and Task Lists
            styleListPrefix(
                in: lineText,
                trimmed: trimmed,
                lineRange: lineRange,
                isRaw: isRaw,
                isCursorOnLine: isCursorOnLine,
                palette: palette,
                fontSize: fontSize,
                storage: storage
            )

            // Callouts & Blockquotes
            if trimmed.hasPrefix(">") {
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.secondaryText), range: lineRange)
                if trimmed.contains("[!") {
                    storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: lineRange)
                    storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: fontSize, weight: .semibold), range: lineRange)
                }
            }

            // Standalone Progress Bars
            if syntax.allowsInteractiveWidgets,
               trimmed.lowercased().hasPrefix("[progress:"),
               trimmed.hasSuffix("]") {
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: lineRange)
                storage.addAttribute(.backgroundColor, value: TextraPlatformColor(palette.accent.opacity(0.14)), range: lineRange)
                storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: fontSize, weight: .semibold), range: lineRange)
            }

            // Inline patterns
            styleInlinePattern(#"\*\*(.+?)\*\*"#, in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: fontSize, weight: .bold), range: contentRange)
            }
            styleInlinePattern(#"(?<!\*)\*(?!\*)(.+?)(?<!\*)\*(?!\*)"#, in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                let italicFont = TextraFontFactory.withTraits(bold: false, italic: true, base: baseFont)
                storage.addAttribute(.font, value: italicFont, range: contentRange)
            }
            styleInlinePattern(#"~~(.+?)~~"#, in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: contentRange)
            }
            styleInlinePattern(#"`([^`]+)`"#, in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: max(12, fontSize - 1), weight: .regular), range: contentRange)
                storage.addAttribute(.backgroundColor, value: TextraPlatformColor(palette.cardBackground), range: contentRange)
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: contentRange)
            }
            styleInlinePattern(#"(?<!\$)\$(?!\$)([^\s\$\n](?:[^\$\n]*?[^\s\$\n])?)\$(?!\$)"#, in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                let serif = TextraPlatformFont(name: "Times New Roman", size: fontSize) ?? baseFont
                let mathFont = TextraFontFactory.withTraits(bold: false, italic: true, base: serif)
                storage.addAttribute(.font, value: mathFont, range: contentRange)
                storage.addAttribute(.backgroundColor, value: TextraPlatformColor(palette.cardBackground), range: contentRange)
            }
            styleMarkdownLinks(in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            styleFootnoteMarkers(in: fullString, lineRange: lineRange, palette: palette, fontSize: fontSize, storage: storage)
            styleWikilinks(in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            styleTags(in: fullString, lineRange: lineRange, palette: palette, storage: storage)

            if syntax.allowsColoredHighlights {
                styleHighlights(in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            }
            if syntax.allowsSuperSubScript {
                styleInlinePattern(#"(?<!\^)\^([^\^\n]+?)\^(?!\^)"#, in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                    storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: max(10, fontSize - 3)), range: contentRange)
                    storage.addAttribute(.baselineOffset, value: 5, range: contentRange)
                }
                styleInlinePattern(#"(?<!~)~([^~\n]+?)~(?!~)"#, in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                    storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: max(10, fontSize - 3)), range: contentRange)
                    storage.addAttribute(.baselineOffset, value: -3, range: contentRange)
                }
            }
            if syntax.allowsKeyboardTags {
                styleInlinePattern(#"(?i)<kbd>(.+?)</kbd>"#, in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                    storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: max(11, fontSize - 2), weight: .semibold), range: contentRange)
                    storage.addAttribute(.backgroundColor, value: TextraPlatformColor(palette.border), range: contentRange)
                }
            }
            if syntax.allowsUnderlineTags {
                styleInlinePattern(#"(?i)<(?:u|ins)\b[^>]*>(.+?)</(?:u|ins)>"#, in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                    storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: contentRange)
                }
            }
            if syntax.allowsInteractiveWidgets {
                styleBadges(in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, fontSize: fontSize, storage: storage)
            }
            if syntax.allowsDetailsBlocks {
                styleDetailsTagTokens(in: fullString, lineRange: lineRange, palette: palette, storage: storage)
            }
            if syntax.htmlTagsPluginEnabled && trimmed.contains("<") {
                styleHTMLBlockTagTokens(in: fullString, lineRange: lineRange, syntax: syntax, palette: palette, storage: storage)
                styleHTMLInlinePatterns(in: fullString, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, syntax: syntax, palette: palette, fontSize: fontSize, baseFont: baseFont, storage: storage)
            }
            if trimmed.contains("^") {
                styleBlockIDTokens(in: lineText, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, fontSize: fontSize, storage: storage)
            }

            if highlightedLineNumber == lineNumber {
                storage.addAttribute(.backgroundColor, value: TextraPlatformColor(palette.accent.opacity(0.22)), range: lineRange)
            }

            index = NSMaxRange(lineRange)
            lineNumber += 1
        }

        storage.endEditing()
    }

    static func zeroBasedLineIndex(for location: Int, in text: String) -> Int {
        let nsString = text as NSString
        let loc = min(max(0, location), nsString.length)
        var lineIndex = 0
        var pos = 0
        while pos < loc {
            let lineRange = nsString.lineRange(for: NSRange(location: pos, length: 0))
            if NSMaxRange(lineRange) <= loc {
                lineIndex += 1
                pos = NSMaxRange(lineRange)
            } else {
                break
            }
        }
        return lineIndex
    }

    static func characterLocation(forOneBasedLine line: Int, in text: String) -> NSRange {
        let nsText = text as NSString
        var currentLine = 1
        var charIndex = 0
        while currentLine < line && charIndex < nsText.length {
            let lineRange = nsText.lineRange(for: NSRange(location: charIndex, length: 0))
            charIndex = NSMaxRange(lineRange)
            currentLine += 1
        }
        return NSRange(location: min(charIndex, nsText.length), length: 0)
    }

    static func listContinuationPrefix(for line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") {
            return "\(indent)- [ ] "
        }
        if trimmed.hasPrefix("- ") { return "\(indent)- " }
        if trimmed.hasPrefix("* ") { return "\(indent)* " }
        if let dotIdx = trimmed.firstIndex(of: "."),
           let num = Int(String(trimmed[..<dotIdx])),
           trimmed[trimmed.index(after: dotIdx)...].hasPrefix(" ") {
            return "\(indent)\(num + 1). "
        }
        return nil
    }

    private static let wikilinkFindRegex = try? NSRegularExpression(pattern: #"!?\[\[(.+?)\]\]"#)
    private static let wikilinkPartsRegex = try? NSRegularExpression(pattern: #"(!?\[\[)(.+?)(\]\])"#)
    private static let boldInlineRegex = try? NSRegularExpression(pattern: #"\*\*(.+?)\*\*"#)
    private static let italicInlineRegex = try? NSRegularExpression(pattern: #"(?<!\*)\*(?!\*)(.+?)(?<!\*)\*(?!\*)"#)
    private static let strikeInlineRegex = try? NSRegularExpression(pattern: #"~~(.+?)~~"#)
    private static let codeInlineRegex = try? NSRegularExpression(pattern: #"`([^`]+)`"#)
    private static let mathInlineRegex = try? NSRegularExpression(pattern: #"(?<!\$)\$(?!\$)([^\s\$\n](?:[^\$\n]*?[^\s\$\n])?)\$(?!\$)"#)
    private static let tagsRegex = try? NSRegularExpression(pattern: #"(?:^|\s)(#[A-Za-z][A-Za-z0-9_/-]*)"#)
    private static let highlightRegex = try? NSRegularExpression(pattern: #"==(?:(yellow|green|blue|pink|red|purple|orange|cyan):)?(.+?)=="#)
    private static let markdownLinkRegex = try? NSRegularExpression(pattern: #"(?<!\!)\[([^\]]+)\]\(([^)\n]+)\)"#)
    private static let footnoteMarkerRegex = try? NSRegularExpression(pattern: #"\[\^([^\]]+)\](?!:)"#)
    private static let badgeRegex = try? NSRegularExpression(pattern: #"(?i)\[badge:([a-z]+):([^\]]+)\]"#)
    private static let detailsTagTokenRegex = try? NSRegularExpression(pattern: #"(?i)</?(?:details|summary)\b[^>]*>"#)
    private static let htmlBoldRegex = try? NSRegularExpression(pattern: #"(?i)<(?:b|strong)\b[^>]*>(.+?)</(?:b|strong)>"#)
    private static let htmlItalicRegex = try? NSRegularExpression(pattern: #"(?i)<(?:i|em)\b[^>]*>(.+?)</(?:i|em)>"#)
    private static let htmlStrikeRegex = try? NSRegularExpression(pattern: #"(?i)<(?:s|del|strike)\b[^>]*>(.+?)</(?:s|del|strike)>"#)
    private static let htmlCodeRegex = try? NSRegularExpression(pattern: #"(?i)<(?:code|tt|samp)\b[^>]*>(.+?)</(?:code|tt|samp)>"#)
    private static let htmlMarkRegex = try? NSRegularExpression(pattern: #"(?i)<mark\b[^>]*>(.+?)</mark>"#)
    private static let htmlLinkRegex = try? NSRegularExpression(pattern: #"(?i)<a\b[^>]*>(.+?)</a>"#)
    private static let htmlSpanFontRegex = try? NSRegularExpression(pattern: #"(?i)<(span|font)\b([^>]*)>(.+?)</\1>"#)
    private static let htmlCommentRegex = try? NSRegularExpression(pattern: #"<!--[\s\S]*?-->"#)
    private static let htmlBlockTagTokenRegex = try? NSRegularExpression(pattern: #"(?i)</?(?:html|head|body|title|base|link|meta|style|script|noscript|header|nav|main|section|article|aside|footer|address|search|h[1-6]|p|hr|pre|blockquote|ol|ul|menu|li|dl|dt|dd|figure|figcaption|div|table|caption|colgroup|col|tbody|thead|tfoot|tr|td|th|form|label|input|button|select|datalist|optgroup|option|textarea|output|fieldset|legend|progress|meter|dialog|picture|source|img|iframe|embed|object|video|audio|track|map|area|canvas|math|svg|template|slot|center|font|marquee|acronym|big|strike|tt|frameset|frame|noframes|applet|param|dir|plaintext|xmp|basefont|isindex|listing|nextid|spacer|nobr|multicol|blink)\b[^>]*>"#)

    private static let inlineRegexCache: [String: NSRegularExpression] = {
        let patterns = [
            #"\*\*(.+?)\*\*"#,
            #"(?<!\*)\*(?!\*)(.+?)(?<!\*)\*(?!\*)"#,
            #"~~(.+?)~~"#,
            #"`([^`]+)`"#,
            #"(?<!\$)\$(?!\$)([^\s\$\n](?:[^\$\n]*?[^\s\$\n])?)\$(?!\$)"#,
            #"(?<!\^)\^([^\^\n]+?)\^(?!\^)"#,
            #"(?<!~)~([^~\n]+?)~(?!~)"#,
            #"(?i)<kbd>(.+?)</kbd>"#,
            #"(?i)<(?:u|ins)\b[^>]*>(.+?)</(?:u|ins)>"#,
            #"(?i)<(?:b|strong)\b[^>]*>(.+?)</(?:b|strong)>"#,
            #"(?i)<(?:i|em)\b[^>]*>(.+?)</(?:i|em)>"#,
            #"(?i)<(?:i|em|cite|dfn|var)\b[^>]*>(.+?)</(?:i|em|cite|dfn|var)>"#,
            #"(?i)<(?:s|del|strike)\b[^>]*>(.+?)</(?:s|del|strike)>"#,
            #"(?i)<(?:s|del)\b[^>]*>(.+?)</(?:s|del)>"#,
            #"(?i)<(?:code|tt|samp)\b[^>]*>(.+?)</(?:code|tt|samp)>"#,
            #"(?i)<(?:code|samp)\b[^>]*>(.+?)</(?:code|samp)>"#,
            #"(?i)<mark\b[^>]*>(.+?)</mark>"#,
            #"(?i)<a\b[^>]*>(.+?)</a>"#,
            #"(?i)<(?:abbr|q|small|ruby|rt|time|data)\b[^>]*>(.+?)</(?:abbr|q|small|ruby|rt|time|data)>"#,
            #"(?i)<(?:strike)\b[^>]*>(.+?)</(?:strike)>"#,
            #"(?i)<(?:tt)\b[^>]*>(.+?)</(?:tt)>"#,
            #"(?i)<(?:big)\b[^>]*>(.+?)</(?:big)>"#
        ]
        var map: [String: NSRegularExpression] = [:]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                map[pattern] = regex
            }
        }
        return map
    }()

    static func findWikilink(in line: String, atOffset offset: Int) -> WikilinkReference? {
        guard let regex = wikilinkFindRegex else { return nil }
        let nsLine = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
        for match in matches where NSLocationInRange(offset, match.range) {
            let raw = nsLine.substring(with: match.range)
            let inner = nsLine.substring(with: match.range(at: 1))
            return MarkdownParser.parseWikilinkInner(inner, raw: raw, isEmbed: raw.hasPrefix("!"), lineNumber: 1)
        }
        return nil
    }

    static func findMarkdownLink(in line: String, atOffset offset: Int) -> (label: String, destination: String)? {
        guard let regex = markdownLinkRegex else { return nil }
        let nsLine = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
        for match in matches where NSLocationInRange(offset, match.range) && match.numberOfRanges >= 3 {
            let label = nsLine.substring(with: match.range(at: 1))
            let destination = nsLine.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            return (label, destination)
        }
        return nil
    }

    // MARK: - Pattern Helpers

    private static func matchHeading(line: String) -> (level: Int, prefixLength: Int)? {
        var hashes = 0
        for ch in line {
            if ch == "#" { hashes += 1 } else { break }
        }
        guard (1...6).contains(hashes) else { return nil }
        let after = line.dropFirst(hashes)
        guard after.first == " " else { return nil }
        return (hashes, hashes + 1)
    }

    private static func applyDelimiterStyle(
        range: NSRange,
        isCursorOnLine: Bool,
        isRaw: Bool,
        palette: TextraThemePalette,
        storage: NSTextStorage
    ) {
        if isRaw || isCursorOnLine {
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.syntaxMarker), range: range)
        } else {
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor.clear, range: range)
            storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: 0.5), range: range)
        }
    }

    private static func styleInlinePattern(
        _ pattern: String,
        in text: String,
        lineRange: NSRange,
        isCursorOnLine: Bool,
        isRaw: Bool,
        palette: TextraThemePalette,
        storage: NSTextStorage,
        applyContent: (NSRange) -> Void
    ) {
        guard let regex = inlineRegexCache[pattern] ?? (try? NSRegularExpression(pattern: pattern)) else { return }
        for match in regex.matches(in: text, range: lineRange) where match.numberOfRanges >= 2 {
            let fullMatch = match.range(at: 0)
            let inner = match.range(at: 1)
            applyContent(inner)

            let leftDelim = NSRange(location: fullMatch.location, length: inner.location - fullMatch.location)
            let rightStart = NSMaxRange(inner)
            let rightDelim = NSRange(location: rightStart, length: NSMaxRange(fullMatch) - rightStart)
            applyDelimiterStyle(range: leftDelim, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            applyDelimiterStyle(range: rightDelim, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
        }
    }

    private static func styleWikilinks(
        in text: String,
        lineRange: NSRange,
        isCursorOnLine: Bool,
        isRaw: Bool,
        palette: TextraThemePalette,
        storage: NSTextStorage
    ) {
        guard let regex = wikilinkPartsRegex else { return }
        for match in regex.matches(in: text, range: lineRange) where match.numberOfRanges == 4 {
            let openDelim = match.range(at: 1)
            let inner = match.range(at: 2)
            let closeDelim = match.range(at: 3)

            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.wikilink), range: inner)
            storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: inner)
            applyDelimiterStyle(range: openDelim, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            applyDelimiterStyle(range: closeDelim, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
        }
    }

    private static func styleTags(in text: String, lineRange: NSRange, palette: TextraThemePalette, storage: NSTextStorage) {
        guard let regex = tagsRegex else { return }
        for match in regex.matches(in: text, range: lineRange) where match.numberOfRanges >= 2 {
            let tagRange = match.range(at: 1)
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: tagRange)
            storage.addAttribute(.backgroundColor, value: TextraPlatformColor(palette.accent.opacity(0.12)), range: tagRange)
        }
    }

    private static func styleHighlights(
        in text: String,
        lineRange: NSRange,
        isCursorOnLine: Bool,
        isRaw: Bool,
        palette: TextraThemePalette,
        storage: NSTextStorage
    ) {
        guard let regex = highlightRegex else { return }
        let nsText = text as NSString
        for match in regex.matches(in: text, range: lineRange) where match.numberOfRanges >= 3 {
            let full = match.range(at: 0)
            let colorRange = match.range(at: 1)
            let contentRange = match.range(at: 2)
            let colorName = colorRange.location != NSNotFound ? nsText.substring(with: colorRange) : nil
            let bg = TextraPlatformColor(TextraThemePalette.semanticColor(named: colorName).opacity(0.32))
            storage.addAttribute(.backgroundColor, value: bg, range: contentRange)

            let openLen = contentRange.location - full.location
            let closeStart = NSMaxRange(contentRange)
            applyDelimiterStyle(range: NSRange(location: full.location, length: openLen), isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            applyDelimiterStyle(range: NSRange(location: closeStart, length: NSMaxRange(full) - closeStart), isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
        }
    }

    private static func isHorizontalRuleLine(_ trimmed: String) -> Bool {
        let noSpaces = trimmed.replacingOccurrences(of: " ", with: "")
        guard noSpaces.count >= 3 else { return false }
        return noSpaces.allSatisfy { $0 == "-" }
            || noSpaces.allSatisfy { $0 == "*" }
            || noSpaces.allSatisfy { $0 == "_" }
    }

    private static func styleListPrefix(
        in lineText: String,
        trimmed: String,
        lineRange: NSRange,
        isRaw: Bool,
        isCursorOnLine: Bool,
        palette: TextraThemePalette,
        fontSize: Double,
        storage: NSTextStorage
    ) {
        let leadingUTF16 = lineText.prefix { $0 == " " || $0 == "\t" }.utf16.count
        let available = max(0, lineRange.length - leadingUTF16)
        guard available > 0 else { return }

        if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("* [ ] ") {
            let prefixRange = NSRange(location: lineRange.location + leadingUTF16, length: min(6, available))
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.secondaryText), range: prefixRange)
            storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold), range: prefixRange)
        } else if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ")
            || trimmed.hasPrefix("* [x] ") || trimmed.hasPrefix("* [X] ") {
            let prefixLen = min(6, available)
            let prefixRange = NSRange(location: lineRange.location + leadingUTF16, length: prefixLen)
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: prefixRange)
            storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold), range: prefixRange)

            let contentStart = lineRange.location + leadingUTF16 + prefixLen
            let contentLen = max(0, NSMaxRange(lineRange) - contentStart)
            if contentLen > 0 && (!isRaw || !isCursorOnLine) {
                let bodyRange = NSRange(location: contentStart, length: contentLen)
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: bodyRange)
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.secondaryText), range: bodyRange)
            }
        } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            let bulletRange = NSRange(location: lineRange.location + leadingUTF16, length: min(1, available))
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: bulletRange)
            storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: fontSize, weight: .bold), range: bulletRange)
        } else if let dotIdx = trimmed.firstIndex(of: "."),
                  dotIdx > trimmed.startIndex,
                  Int(String(trimmed[..<dotIdx])) != nil {
            let afterDot = trimmed.index(after: dotIdx)
            if afterDot < trimmed.endIndex && trimmed[afterDot] == " " {
                let tokenLen = trimmed.distance(from: trimmed.startIndex, to: afterDot)
                let numRange = NSRange(location: lineRange.location + leadingUTF16, length: min(tokenLen, available))
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.secondaryText), range: numRange)
                storage.addAttribute(.font, value: TextraPlatformFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold), range: numRange)
            }
        }
    }

    private static func styleMarkdownLinks(
        in text: String,
        lineRange: NSRange,
        isCursorOnLine: Bool,
        isRaw: Bool,
        palette: TextraThemePalette,
        storage: NSTextStorage
    ) {
        guard let regex = markdownLinkRegex else { return }
        for match in regex.matches(in: text, range: lineRange) where match.numberOfRanges >= 3 {
            let fullMatch = match.range(at: 0)
            let labelRange = match.range(at: 1)
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.wikilink), range: labelRange)
            storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: labelRange)

            let leftLen = labelRange.location - fullMatch.location
            let rightStart = NSMaxRange(labelRange)
            applyDelimiterStyle(range: NSRange(location: fullMatch.location, length: leftLen), isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            applyDelimiterStyle(range: NSRange(location: rightStart, length: NSMaxRange(fullMatch) - rightStart), isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
        }
    }

    private static func styleFootnoteMarkers(
        in text: String,
        lineRange: NSRange,
        palette: TextraThemePalette,
        fontSize: Double,
        storage: NSTextStorage
    ) {
        guard let regex = footnoteMarkerRegex else { return }
        for match in regex.matches(in: text, range: lineRange) {
            let full = match.range(at: 0)
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: full)
            storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: max(10, fontSize - 3), weight: .semibold), range: full)
            storage.addAttribute(.baselineOffset, value: 5, range: full)
        }
    }

    private static func styleBadges(
        in text: String,
        lineRange: NSRange,
        isCursorOnLine: Bool,
        isRaw: Bool,
        palette: TextraThemePalette,
        fontSize: Double,
        storage: NSTextStorage
    ) {
        guard let regex = badgeRegex else { return }
        let nsText = text as NSString
        for match in regex.matches(in: text, range: lineRange) where match.numberOfRanges >= 3 {
            let full = match.range(at: 0)
            let colorRange = match.range(at: 1)
            let labelRange = match.range(at: 2)
            let colorName = colorRange.location != NSNotFound ? nsText.substring(with: colorRange) : nil
            let color = TextraPlatformColor(TextraThemePalette.semanticColor(named: colorName))
            storage.addAttribute(.foregroundColor, value: color, range: labelRange)
            storage.addAttribute(.backgroundColor, value: color.withAlphaComponent(0.22), range: labelRange)
            storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: max(11, fontSize - 1.5), weight: .semibold), range: labelRange)

            let openLen = labelRange.location - full.location
            let closeStart = NSMaxRange(labelRange)
            applyDelimiterStyle(range: NSRange(location: full.location, length: openLen), isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            applyDelimiterStyle(range: NSRange(location: closeStart, length: NSMaxRange(full) - closeStart), isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
        }
    }

    private static func styleDetailsTagTokens(
        in text: String,
        lineRange: NSRange,
        palette: TextraThemePalette,
        storage: NSTextStorage
    ) {
        guard let regex = detailsTagTokenRegex else { return }
        for match in regex.matches(in: text, range: lineRange) {
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: match.range)
        }
    }

    private static func styleHTMLBlockTagTokens(
        in text: String,
        lineRange: NSRange,
        syntax: SyntaxExtensionSettings,
        palette: TextraThemePalette,
        storage: NSTextStorage
    ) {
        if syntax.allowsHTMLBlockStructure, let commentRegex = htmlCommentRegex {
            for match in commentRegex.matches(in: text, range: lineRange) {
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.secondaryText), range: match.range)
            }
        }
        guard let regex = htmlBlockTagTokenRegex else { return }
        let nsText = text as NSString
        for match in regex.matches(in: text, range: lineRange) {
            let tagSnippet = nsText.substring(with: match.range)
            let name = tagSnippet
                .trimmingCharacters(in: CharacterSet(charactersIn: "</>"))
                .split(whereSeparator: \.isWhitespace)
                .first
                .map(String.init)?
                .lowercased() ?? ""
            guard HTMLTagCatalog.isAllowed(name, syntax: syntax) else { continue }
            storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.syntaxMarker), range: match.range)
        }
    }

    private static func styleHTMLInlinePatterns(
        in text: String,
        lineRange: NSRange,
        isCursorOnLine: Bool,
        isRaw: Bool,
        syntax: SyntaxExtensionSettings,
        palette: TextraThemePalette,
        fontSize: Double,
        baseFont: TextraPlatformFont,
        storage: NSTextStorage
    ) {
        if syntax.allowsHTMLInlineSemantics {
            styleInlinePattern(#"(?i)<(?:b|strong)\b[^>]*>(.+?)</(?:b|strong)>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: fontSize, weight: .bold), range: contentRange)
            }
            styleInlinePattern(#"(?i)<(?:i|em|cite|dfn|var)\b[^>]*>(.+?)</(?:i|em|cite|dfn|var)>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                let italicFont = TextraFontFactory.withTraits(bold: false, italic: true, base: baseFont)
                storage.addAttribute(.font, value: italicFont, range: contentRange)
            }
            styleInlinePattern(#"(?i)<(?:s|del)\b[^>]*>(.+?)</(?:s|del)>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: contentRange)
            }
            styleInlinePattern(#"(?i)<(?:code|samp)\b[^>]*>(.+?)</(?:code|samp)>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: max(12, fontSize - 1), weight: .regular), range: contentRange)
                storage.addAttribute(.backgroundColor, value: TextraPlatformColor(palette.cardBackground), range: contentRange)
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: contentRange)
            }
            styleInlinePattern(#"(?i)<mark\b[^>]*>(.+?)</mark>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.backgroundColor, value: TextraPlatformColor(TextraThemePalette.semanticColor(named: "yellow").opacity(0.32)), range: contentRange)
            }
            styleInlinePattern(#"(?i)<a\b[^>]*>(.+?)</a>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.wikilink), range: contentRange)
                storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: contentRange)
            }
            styleInlinePattern(#"(?i)<(?:abbr|q|small|ruby|rt|time|data)\b[^>]*>(.+?)</(?:abbr|q|small|ruby|rt|time|data)>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.accent), range: contentRange)
            }
        }

        if syntax.allowsHTMLDeprecatedTags {
            styleInlinePattern(#"(?i)<(?:strike)\b[^>]*>(.+?)</(?:strike)>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: contentRange)
            }
            styleInlinePattern(#"(?i)<(?:tt)\b[^>]*>(.+?)</(?:tt)>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: max(12, fontSize - 1), weight: .regular), range: contentRange)
            }
            styleInlinePattern(#"(?i)<(?:big)\b[^>]*>(.+?)</(?:big)>"#, in: text, lineRange: lineRange, isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage) { contentRange in
                storage.addAttribute(.font, value: TextraPlatformFont.systemFont(ofSize: fontSize + 3, weight: .medium), range: contentRange)
            }
        }

        // Apply CSS/legacy foreground & background colors inside <span> and <font> tags.
        if let spanRegex = htmlSpanFontRegex {
            let nsText = text as NSString
            for match in spanRegex.matches(in: text, range: lineRange) where match.numberOfRanges >= 4 {
                let tagName = nsText.substring(with: match.range(at: 1)).lowercased()
                if tagName == "span" && !syntax.allowsHTMLInlineSemantics { continue }
                if tagName == "font" && !syntax.allowsHTMLDeprecatedTags { continue }
                let full = match.range(at: 0)
                let attrRaw = nsText.substring(with: match.range(at: 2))
                let contentRange = match.range(at: 3)
                if let (_, attrs, _, _) = HTMLDocumentParser.parseOpeningTag(in: "<\(tagName)\(attrRaw)>", at: "<\(tagName)\(attrRaw)>".startIndex) {
                    let css = HTMLInlineStyle.parse(styleAttribute: attrs["style"], tag: tagName, attributes: attrs)
                    if let fg = HTMLColorResolver.color(from: css.textColor) {
                        storage.addAttribute(.foregroundColor, value: TextraPlatformColor(fg), range: contentRange)
                    }
                    if let bg = HTMLColorResolver.color(from: css.backgroundColor) {
                        storage.addAttribute(.backgroundColor, value: TextraPlatformColor(bg), range: contentRange)
                    }
                }
                let openLen = contentRange.location - full.location
                let closeStart = NSMaxRange(contentRange)
                applyDelimiterStyle(range: NSRange(location: full.location, length: openLen), isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
                applyDelimiterStyle(range: NSRange(location: closeStart, length: NSMaxRange(full) - closeStart), isCursorOnLine: isCursorOnLine, isRaw: isRaw, palette: palette, storage: storage)
            }
        }
    }

    private static func styleBlockIDTokens(
        in lineText: String,
        lineRange: NSRange,
        isCursorOnLine: Bool,
        isRaw: Bool,
        palette: TextraThemePalette,
        fontSize: Double,
        storage: NSTextStorage
    ) {
        let cleanLine = lineText.replacingOccurrences(of: "[\r\n]+$", with: "", options: .regularExpression)
        guard !cleanLine.isEmpty else { return }

        let tokenRange: NSRange?
        let tokenWithPrefixRange: NSRange?

        if BlockEmbedResolver.parseStandaloneBlockID(cleanLine) != nil,
           let caretIdx = cleanLine.firstIndex(of: "^") {
            let startUTF16 = cleanLine[..<caretIdx].utf16.count
            let tokLen = cleanLine[caretIdx...].trimmingCharacters(in: .whitespaces).utf16.count
            let absLoc = lineRange.location + startUTF16
            if absLoc + tokLen <= NSMaxRange(lineRange) {
                let range = NSRange(location: absLoc, length: tokLen)
                tokenRange = range
                tokenWithPrefixRange = range
            } else {
                tokenRange = nil
                tokenWithPrefixRange = nil
            }
        } else if BlockEmbedResolver.extractInlineTrailingBlockID(from: cleanLine) != nil,
                  let lastSpaceIdx = cleanLine.lastIndex(where: { $0 == " " || $0 == "\t" }) {
            let afterSpace = cleanLine.index(after: lastSpaceIdx)
            let tokenOffset = cleanLine[..<afterSpace].utf16.count
            let spaceOffset = cleanLine[..<lastSpaceIdx].utf16.count
            let tokLen = cleanLine[afterSpace...].trimmingCharacters(in: .whitespaces).utf16.count
            let absTokLoc = lineRange.location + tokenOffset
            let absSpaceLoc = lineRange.location + spaceOffset
            if absTokLoc + tokLen <= NSMaxRange(lineRange) {
                tokenRange = NSRange(location: absTokLoc, length: tokLen)
                tokenWithPrefixRange = NSRange(location: absSpaceLoc, length: (absTokLoc - absSpaceLoc) + tokLen)
            } else {
                tokenRange = nil
                tokenWithPrefixRange = nil
            }
        } else {
            return
        }

        if isRaw || isCursorOnLine {
            if let tokenRange {
                storage.addAttribute(.foregroundColor, value: TextraPlatformColor(palette.syntaxMarker), range: tokenRange)
                storage.addAttribute(.font, value: TextraPlatformFont.monospacedSystemFont(ofSize: max(11, fontSize - 2), weight: .regular), range: tokenRange)
            }
        } else if let tokenWithPrefixRange {
            applyDelimiterStyle(
                range: tokenWithPrefixRange,
                isCursorOnLine: false,
                isRaw: false,
                palette: palette,
                storage: storage
            )
        }
    }
}

#if os(macOS)

// MARK: - macOS AppKit Implementation

/// Standard Markdown editor supporting Live Preview and Raw Source modes on macOS.
public struct StandardMarkdownTextView: NSViewRepresentable {
    @Binding public var text: String
    public let subMode: StandardEditorSubMode
    public let syntax: SyntaxExtensionSettings
    public let palette: TextraThemePalette
    public let fontSize: Double
    public let lineSpacing: Double
    public let showLineNumbersInRawMode: Bool
    public let scrollToLine: Int?
    public let navigationHighlightLine: Int?
    public let navigationHighlightToken: UUID?
    public let noteTitlesForAutocomplete: [String]
    public let onOpenWikilink: (WikilinkReference) -> Void
    public let onCursorLineChange: ((Int) -> Void)?
    public let onVisibleLineChange: ((Int) -> Void)?
    public let onCreateFlashcardFromSelection: ((String) -> Void)?
    public let isHTMLConverterEnabled: Bool
    public let onConvertSelection: ((HTMLConversionDirection, String, NSRange) -> Void)?

    public init(
        text: Binding<String>,
        subMode: StandardEditorSubMode,
        syntax: SyntaxExtensionSettings,
        palette: TextraThemePalette,
        fontSize: Double,
        lineSpacing: Double,
        showLineNumbersInRawMode: Bool,
        scrollToLine: Int?,
        navigationHighlightLine: Int? = nil,
        navigationHighlightToken: UUID? = nil,
        noteTitlesForAutocomplete: [String],
        onOpenWikilink: @escaping (WikilinkReference) -> Void,
        onCursorLineChange: ((Int) -> Void)? = nil,
        onVisibleLineChange: ((Int) -> Void)? = nil,
        onCreateFlashcardFromSelection: ((String) -> Void)? = nil,
        isHTMLConverterEnabled: Bool = false,
        onConvertSelection: ((HTMLConversionDirection, String, NSRange) -> Void)? = nil
    ) {
        self._text = text
        self.subMode = subMode
        self.syntax = syntax
        self.palette = palette
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
        self.showLineNumbersInRawMode = showLineNumbersInRawMode
        self.scrollToLine = scrollToLine
        self.navigationHighlightLine = navigationHighlightLine
        self.navigationHighlightToken = navigationHighlightToken
        self.noteTitlesForAutocomplete = noteTitlesForAutocomplete
        self.onOpenWikilink = onOpenWikilink
        self.onCursorLineChange = onCursorLineChange
        self.onVisibleLineChange = onVisibleLineChange
        self.onCreateFlashcardFromSelection = onCreateFlashcardFromSelection
        self.isHTMLConverterEnabled = isHTMLConverterEnabled
        self.onConvertSelection = onConvertSelection
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        let textView = TextraNSTextView()
        textView.delegate = context.coordinator
        textView.coordinator = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.usesFindBar = true
        textView.textContainerInset = NSSize(width: 28, height: 24)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.drawsBackground = true
        textView.backgroundColor = NSColor(palette.editorBackground)
        textView.insertionPointColor = NSColor(palette.accent)
        textView.string = text

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.applyStyling()
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        textView.backgroundColor = NSColor(palette.editorBackground)
        textView.insertionPointColor = NSColor(palette.accent)

        var didChangeText = false
        if textView.string != text && !context.coordinator.isUpdatingFromTextView {
            context.coordinator.isProgrammaticUpdate = true
            defer { context.coordinator.isProgrammaticUpdate = false }
            let selected = textView.selectedRange()
            textView.string = text
            let clampedLoc = min(selected.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: clampedLoc, length: 0))
            didChangeText = true
        }

        let currentSignature = context.coordinator.makeStyleSignature(for: textView)
        if didChangeText || context.coordinator.lastStyleSignature != currentSignature {
            context.coordinator.applyStyling()
        }

        if let token = navigationHighlightToken, token != context.coordinator.lastHandledHighlightToken {
            context.coordinator.lastHandledHighlightToken = token
            if let targetLine = navigationHighlightLine {
                DispatchQueue.main.async { [weak coord = context.coordinator] in
                    guard let coord else { return }
                    coord.scrollTo(line: targetLine)
                    coord.highlightedLineNumber = targetLine
                    coord.applyStyling()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak coord] in
                        guard let coord, coord.lastHandledHighlightToken == token else { return }
                        coord.highlightedLineNumber = nil
                        coord.applyStyling()
                    }
                }
            }
        } else if let targetLine = scrollToLine, targetLine != context.coordinator.lastScrolledLine {
            context.coordinator.lastScrolledLine = targetLine
            DispatchQueue.main.async { [weak coord = context.coordinator] in
                coord?.scrollTo(line: targetLine)
            }
        }
    }

    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: StandardMarkdownTextView
        weak var textView: TextraNSTextView?
        var isUpdatingFromTextView = false
        var isProgrammaticUpdate = false
        var lastReportedCursorLine: Int?
        var lastScrolledLine: Int?
        var lastHandledHighlightToken: UUID?
        var highlightedLineNumber: Int?
        fileprivate var lastStyleSignature: MarkdownSyntaxHighlighter.StyleSignature?
        private var autocompletePopover: NSPopover?

        init(parent: StandardMarkdownTextView) {
            self.parent = parent
        }

        fileprivate func makeStyleSignature(for textView: NSTextView) -> MarkdownSyntaxHighlighter.StyleSignature {
            MarkdownSyntaxHighlighter.makeSignature(
                text: textView.string,
                selectedRange: textView.selectedRange(),
                subMode: parent.subMode,
                syntax: parent.syntax,
                fontSize: parent.fontSize,
                lineSpacing: parent.lineSpacing,
                highlightedLineNumber: highlightedLineNumber,
                palette: parent.palette
            )
        }

        public func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            isUpdatingFromTextView = true
            parent.text = textView.string
            isUpdatingFromTextView = false
            applyStyling()
            reportCursorLine(in: textView)
            checkWikilinkAutocomplete(in: textView)
        }

        public func textViewDidChangeSelection(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView else { return }
            reportCursorLine(in: textView)
            guard parent.subMode == .livePreview else { return }
            let signature = makeStyleSignature(for: textView)
            if lastStyleSignature?.activeLineRange != signature.activeLineRange {
                applyStyling()
            }
        }

        private func reportCursorLine(in textView: NSTextView) {
            guard let onCursorLineChange = parent.onCursorLineChange else { return }
            let lineIndex = MarkdownSyntaxHighlighter.zeroBasedLineIndex(
                for: textView.selectedRange().location,
                in: textView.string
            )
            guard lineIndex != lastReportedCursorLine else { return }
            lastReportedCursorLine = lineIndex
            DispatchQueue.main.async {
                onCursorLineChange(lineIndex)
            }
        }

        func scrollTo(line: Int) {
            guard let textView else { return }
            let targetRange = MarkdownSyntaxHighlighter.characterLocation(forOneBasedLine: line, in: textView.string)
            textView.scrollRangeToVisible(targetRange)
            textView.setSelectedRange(targetRange)
        }

        func applyStyling() {
            guard let textView, let storage = textView.textStorage else { return }
            lastStyleSignature = makeStyleSignature(for: textView)
            MarkdownSyntaxHighlighter.applyStyling(
                to: storage,
                fullString: textView.string,
                selectedRange: textView.selectedRange(),
                subMode: parent.subMode,
                syntax: parent.syntax,
                palette: parent.palette,
                fontSize: parent.fontSize,
                lineSpacing: parent.lineSpacing,
                highlightedLineNumber: highlightedLineNumber
            )
        }

        func wrapSelection(prefix: String, suffix: String) {
            guard let textView else { return }
            let range = textView.selectedRange()
            let nsString = textView.string as NSString
            let selected = nsString.substring(with: range)
            let replacement = "\(prefix)\(selected)\(suffix)"
            if textView.shouldChangeText(in: range, replacementString: replacement) {
                textView.replaceCharacters(in: range, with: replacement)
                textView.didChangeText()
                let cursorPos = range.location + prefix.utf16.count + selected.utf16.count
                textView.setSelectedRange(NSRange(location: cursorPos, length: 0))
            }
        }

        func checkWikilinkAutocomplete(in textView: NSTextView) {
            let cursor = textView.selectedRange().location
            let nsText = textView.string as NSString
            guard cursor >= 2, cursor <= nsText.length else {
                autocompletePopover?.close()
                return
            }

            let lineRange = nsText.lineRange(for: NSRange(location: cursor, length: 0))
            let beforeCursor = nsText.substring(with: NSRange(location: lineRange.location, length: cursor - lineRange.location))
            guard let openRange = beforeCursor.range(of: "[[", options: .backwards) else {
                autocompletePopover?.close()
                return
            }
            let query = String(beforeCursor[openRange.upperBound...])
            guard !query.contains("]]"), !query.contains("\n") else {
                autocompletePopover?.close()
                return
            }

            let matches = parent.noteTitlesForAutocomplete.filter {
                query.isEmpty || $0.localizedCaseInsensitiveContains(query)
            }
            guard !matches.isEmpty else {
                autocompletePopover?.close()
                return
            }

            let popover = autocompletePopover ?? NSPopover()
            popover.behavior = .transient
            let listView = WikilinkAutocompletePopoverView(titles: Array(matches.prefix(8))) { [weak self, weak textView] chosenTitle in
                guard let self, let textView else { return }
                let replaceLen = query.utf16.count
                let replaceRange = NSRange(location: cursor - replaceLen, length: replaceLen)
                let insertion = "\(chosenTitle)]]"
                if textView.shouldChangeText(in: replaceRange, replacementString: insertion) {
                    textView.replaceCharacters(in: replaceRange, with: insertion)
                    textView.didChangeText()
                }
                self.autocompletePopover?.close()
            }
            popover.contentViewController = NSHostingController(rootView: listView)
            autocompletePopover = popover

            let rect = textView.firstRect(forCharacterRange: NSRange(location: cursor, length: 0), actualRange: nil)
            if let window = textView.window {
                let localRect = textView.convert(window.convertFromScreen(rect), from: nil)
                popover.show(relativeTo: localRect, of: textView, preferredEdge: .maxY)
            }
        }
    }
}

/// Custom `NSTextView` supporting Markdown shortcuts and smart list continuation.
public final class TextraNSTextView: NSTextView {
    weak var coordinator: StandardMarkdownTextView.Coordinator?

    public override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "b":
                coordinator?.wrapSelection(prefix: "**", suffix: "**")
                return
            case "i":
                coordinator?.wrapSelection(prefix: "*", suffix: "*")
                return
            case "u":
                if coordinator?.parent.syntax.allowsUnderlineTags == true {
                    coordinator?.wrapSelection(prefix: "<u>", suffix: "</u>")
                    return
                }
            case "e":
                coordinator?.wrapSelection(prefix: "`", suffix: "`")
                return
            case "k":
                coordinator?.wrapSelection(prefix: "[[", suffix: "]]")
                return
            default:
                break
            }
        }

        // Smart list continuation on Enter
        if event.keyCode == 36, flags.isEmpty {
            let cursor = selectedRange().location
            let nsText = string as NSString
            let lineRange = nsText.lineRange(for: NSRange(location: cursor, length: 0))
            let line = nsText.substring(with: lineRange).trimmingCharacters(in: .newlines)
            if let continuation = MarkdownSyntaxHighlighter.listContinuationPrefix(for: line) {
                if line.trimmingCharacters(in: .whitespaces) == continuation.trimmingCharacters(in: .whitespaces) {
                    if shouldChangeText(in: lineRange, replacementString: "\n") {
                        replaceCharacters(in: lineRange, with: "\n")
                        didChangeText()
                    }
                    return
                }
                insertText("\n\(continuation)", replacementRange: selectedRange())
                return
            }
        }

        super.keyDown(with: event)
    }

    public override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            let point = convert(event.locationInWindow, from: nil)
            let charIndex = characterIndexForInsertion(at: point)
            let nsText = string as NSString
            if charIndex < nsText.length {
                let lineRange = nsText.lineRange(for: NSRange(location: charIndex, length: 0))
                let line = nsText.substring(with: lineRange)
                let offsetInLine = charIndex - lineRange.location
                if let linkRef = MarkdownSyntaxHighlighter.findWikilink(in: line, atOffset: offsetInLine) {
                    coordinator?.parent.onOpenWikilink(linkRef)
                    return
                }
                if let mdLink = MarkdownSyntaxHighlighter.findMarkdownLink(in: line, atOffset: offsetInLine) {
                    let trimmedDest = mdLink.destination.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmedDest.hasPrefix("#") {
                        let ref = WikilinkReference(
                            raw: "[[\(trimmedDest)]]",
                            target: "",
                            heading: String(trimmedDest.dropFirst()),
                            alias: mdLink.label,
                            isEmbed: false,
                            lineNumber: 1
                        )
                        coordinator?.parent.onOpenWikilink(ref)
                        return
                    } else if let url = URL(string: trimmedDest),
                              let scheme = url.scheme,
                              !scheme.isEmpty,
                              !url.isFileURL {
                        NSWorkspace.shared.open(url)
                        return
                    } else {
                        let pathPart: String
                        let fragmentPart: String?
                        if let hashIndex = trimmedDest.firstIndex(of: "#") {
                            pathPart = String(trimmedDest[..<hashIndex])
                            let frag = String(trimmedDest[trimmedDest.index(after: hashIndex)...])
                            fragmentPart = frag.isEmpty ? nil : frag
                        } else {
                            pathPart = trimmedDest
                            fragmentPart = nil
                        }
                        let decodedPath = pathPart.removingPercentEncoding ?? pathPart
                        let ref = WikilinkReference(
                            raw: "[[\(trimmedDest)]]",
                            target: decodedPath,
                            heading: fragmentPart,
                            alias: mdLink.label,
                            isEmbed: false,
                            lineNumber: 1
                        )
                        coordinator?.parent.onOpenWikilink(ref)
                        return
                    }
                }
            }
        }
        super.mouseDown(with: event)
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        let baseMenu = super.menu(for: event) ?? NSMenu()
        let sel = selectedRange()
        guard sel.length > 0 else { return baseMenu }

        var insertedAny = false
        if coordinator?.parent.isHTMLConverterEnabled == true,
           coordinator?.parent.onConvertSelection != nil {
            let mdToHtml = NSMenuItem(
                title: L10n.tr("converter.selectionMarkdownToHTML"),
                action: #selector(convertSelectionMarkdownToHTMLMenu(_:)),
                keyEquivalent: ""
            )
            mdToHtml.target = self
            baseMenu.insertItem(mdToHtml, at: 0)

            let htmlToMd = NSMenuItem(
                title: L10n.tr("converter.selectionHTMLToMarkdown"),
                action: #selector(convertSelectionHTMLToMarkdownMenu(_:)),
                keyEquivalent: ""
            )
            htmlToMd.target = self
            baseMenu.insertItem(htmlToMd, at: 0)
            insertedAny = true
        }

        if coordinator?.parent.onCreateFlashcardFromSelection != nil {
            let item = NSMenuItem(
                title: "Create Flashcard from Selection…",
                action: #selector(createFlashcardFromSelectionMenu(_:)),
                keyEquivalent: ""
            )
            item.target = self
            baseMenu.insertItem(item, at: 0)
            insertedAny = true
        }
        if insertedAny {
            baseMenu.insertItem(NSMenuItem.separator(), at: coordinator?.parent.onCreateFlashcardFromSelection != nil && coordinator?.parent.isHTMLConverterEnabled == true ? 3 : 1)
        }
        return baseMenu
    }

    @objc private func convertSelectionHTMLToMarkdownMenu(_ sender: Any?) {
        let sel = selectedRange()
        guard sel.length > 0 else { return }
        let selectedText = (string as NSString).substring(with: sel)
        coordinator?.parent.onConvertSelection?(.htmlToMarkdown, selectedText, sel)
    }

    @objc private func convertSelectionMarkdownToHTMLMenu(_ sender: Any?) {
        let sel = selectedRange()
        guard sel.length > 0 else { return }
        let selectedText = (string as NSString).substring(with: sel)
        coordinator?.parent.onConvertSelection?(.markdownToHTML, selectedText, sel)
    }

    @objc private func createFlashcardFromSelectionMenu(_ sender: Any?) {
        let sel = selectedRange()
        guard sel.length > 0 else { return }
        let selectedText = (string as NSString).substring(with: sel).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selectedText.isEmpty else { return }
        coordinator?.parent.onCreateFlashcardFromSelection?(selectedText)
    }
}

private struct WikilinkAutocompletePopoverView: View {
    let titles: [String]
    let onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(titles, id: \.self) { title in
                Button {
                    onSelect(title)
                } label: {
                    HStack {
                        Image(systemName: "doc.text")
                            .foregroundStyle(.secondary)
                        Text(title)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .frame(width: 240)
    }
}

#elseif os(iOS)

// MARK: - iOS & iPadOS UIKit Implementation

/// Standard Markdown editor supporting Live Preview, Raw Source, and keyboard toolbar on iOS/iPadOS.
public struct StandardMarkdownTextView: UIViewRepresentable {
    @Binding public var text: String
    public let subMode: StandardEditorSubMode
    public let syntax: SyntaxExtensionSettings
    public let palette: TextraThemePalette
    public let fontSize: Double
    public let lineSpacing: Double
    public let showLineNumbersInRawMode: Bool
    public let scrollToLine: Int?
    public let navigationHighlightLine: Int?
    public let navigationHighlightToken: UUID?
    public let noteTitlesForAutocomplete: [String]
    public let onOpenWikilink: (WikilinkReference) -> Void
    public let onCursorLineChange: ((Int) -> Void)?
    public let onVisibleLineChange: ((Int) -> Void)?
    public let onCreateFlashcardFromSelection: ((String) -> Void)?
    public let isHTMLConverterEnabled: Bool
    public let onConvertSelection: ((HTMLConversionDirection, String, NSRange) -> Void)?

    public init(
        text: Binding<String>,
        subMode: StandardEditorSubMode,
        syntax: SyntaxExtensionSettings,
        palette: TextraThemePalette,
        fontSize: Double,
        lineSpacing: Double,
        showLineNumbersInRawMode: Bool,
        scrollToLine: Int?,
        navigationHighlightLine: Int? = nil,
        navigationHighlightToken: UUID? = nil,
        noteTitlesForAutocomplete: [String],
        onOpenWikilink: @escaping (WikilinkReference) -> Void,
        onCursorLineChange: ((Int) -> Void)? = nil,
        onVisibleLineChange: ((Int) -> Void)? = nil,
        onCreateFlashcardFromSelection: ((String) -> Void)? = nil,
        isHTMLConverterEnabled: Bool = false,
        onConvertSelection: ((HTMLConversionDirection, String, NSRange) -> Void)? = nil
    ) {
        self._text = text
        self.subMode = subMode
        self.syntax = syntax
        self.palette = palette
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
        self.showLineNumbersInRawMode = showLineNumbersInRawMode
        self.scrollToLine = scrollToLine
        self.navigationHighlightLine = navigationHighlightLine
        self.navigationHighlightToken = navigationHighlightToken
        self.noteTitlesForAutocomplete = noteTitlesForAutocomplete
        self.onOpenWikilink = onOpenWikilink
        self.onCursorLineChange = onCursorLineChange
        self.onVisibleLineChange = onVisibleLineChange
        self.onCreateFlashcardFromSelection = onCreateFlashcardFromSelection
        self.isHTMLConverterEnabled = isHTMLConverterEnabled
        self.onConvertSelection = onConvertSelection
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> TextraUITextView {
        let textView = TextraUITextView()
        textView.delegate = context.coordinator
        textView.coordinator = context.coordinator
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.autocorrectionType = .default
        textView.autocapitalizationType = .sentences
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 104, right: 16)
        textView.backgroundColor = UIColor(palette.editorBackground)
        textView.tintColor = UIColor(palette.accent)
        let baseFont: UIFont = subMode == .rawSource
            ? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            : .systemFont(ofSize: fontSize, weight: .regular)
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = lineSpacing
        textView.typingAttributes = [
            .font: baseFont,
            .foregroundColor: UIColor(palette.primaryText),
            .paragraphStyle: pStyle
        ]
        textView.text = text

        let toolbar = context.coordinator.makeToolbar(accentColor: UIColor(palette.accent))
        toolbar.setUnderlineVisible(syntax.allowsUnderlineTags)
        textView.inputAccessoryView = toolbar

        context.coordinator.textView = textView
        context.coordinator.lastEmittedText = text
        context.coordinator.applyStyling()
        return textView
    }

    public static func dismantleUIView(_ textView: TextraUITextView, coordinator: Coordinator) {
        coordinator.flushPendingTextSync()
    }

    public func updateUIView(_ textView: TextraUITextView, context: Context) {
        context.coordinator.parent = self
        textView.backgroundColor = UIColor(palette.editorBackground)
        textView.tintColor = UIColor(palette.accent)
        context.coordinator.toolbar?.updateAccentColor(UIColor(palette.accent))
        context.coordinator.toolbar?.setUnderlineVisible(syntax.allowsUnderlineTags)

        var didChangeText = false
        if text != context.coordinator.lastEmittedText,
           (textView.text ?? "") != text,
           !context.coordinator.isUpdatingFromTextView,
           textView.markedTextRange == nil {
            context.coordinator.isProgrammaticUpdate = true
            defer { context.coordinator.isProgrammaticUpdate = false }
            let selected = textView.selectedRange
            textView.text = text
            context.coordinator.lastEmittedText = text
            let clampedLoc = min(selected.location, (text as NSString).length)
            textView.selectedRange = NSRange(location: clampedLoc, length: 0)
            didChangeText = true
        }

        if textView.markedTextRange == nil {
            let currentSignature = context.coordinator.makeStyleSignature(for: textView)
            if didChangeText || context.coordinator.lastStyleSignature != currentSignature {
                context.coordinator.applyStyling()
            }
        }

        if let token = navigationHighlightToken, token != context.coordinator.lastHandledHighlightToken {
            context.coordinator.lastHandledHighlightToken = token
            if let targetLine = navigationHighlightLine {
                DispatchQueue.main.async { [weak coord = context.coordinator] in
                    guard let coord else { return }
                    coord.scrollTo(line: targetLine)
                    coord.highlightedLineNumber = targetLine
                    coord.applyStyling()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak coord] in
                        guard let coord, coord.lastHandledHighlightToken == token else { return }
                        coord.highlightedLineNumber = nil
                        coord.applyStyling()
                    }
                }
            }
        } else if let targetLine = scrollToLine, targetLine != context.coordinator.lastScrolledLine {
            context.coordinator.lastScrolledLine = targetLine
            DispatchQueue.main.async { [weak coord = context.coordinator] in
                coord?.scrollTo(line: targetLine)
            }
        }
    }

    @MainActor
    public final class Coordinator: NSObject, UITextViewDelegate {
        var parent: StandardMarkdownTextView
        weak var textView: TextraUITextView?
        var toolbar: IOSMarkdownKeyboardToolbar?
        var isUpdatingFromTextView = false
        var isProgrammaticUpdate = false
        var lastReportedCursorLine: Int?
        var lastEmittedText: String = ""
        private var pendingTextSyncWorkItem: DispatchWorkItem?
        private var pendingStylingWorkItem: DispatchWorkItem?
        var lastScrolledLine: Int?
        var lastReportedVisibleLine: Int = 1
        var lastHandledHighlightToken: UUID?
        var highlightedLineNumber: Int?
        fileprivate var lastStyleSignature: MarkdownSyntaxHighlighter.StyleSignature?

        init(parent: StandardMarkdownTextView) {
            self.parent = parent
        }

        func makeToolbar(accentColor: UIColor) -> IOSMarkdownKeyboardToolbar {
            let actions = IOSMarkdownToolbarActions()
            actions.onHeading = { [weak self] in self?.toggleHeadingOnCurrentLine() }
            actions.onBold = { [weak self] in self?.wrapSelection(prefix: "**", suffix: "**") }
            actions.onItalic = { [weak self] in self?.wrapSelection(prefix: "*", suffix: "*") }
            actions.onUnderline = { [weak self] in
                guard self?.parent.syntax.allowsUnderlineTags == true else { return }
                self?.wrapSelection(prefix: "<u>", suffix: "</u>")
            }
            actions.onStrikethrough = { [weak self] in self?.wrapSelection(prefix: "~~", suffix: "~~") }
            actions.onCode = { [weak self] in self?.wrapSelection(prefix: "`", suffix: "`") }
            actions.onHighlight = { [weak self] in self?.wrapSelection(prefix: "==", suffix: "==") }
            actions.onChecklist = { [weak self] in self?.toggleLinePrefix("- [ ] ") }
            actions.onBulletList = { [weak self] in self?.toggleLinePrefix("- ") }
            actions.onWikilink = { [weak self] in self?.wrapSelection(prefix: "[[", suffix: "]]") }
            actions.onMath = { [weak self] in self?.wrapSelection(prefix: "$", suffix: "$") }
            actions.onIndent = { [weak self] in self?.indentCurrentLine() }
            actions.onOutdent = { [weak self] in self?.outdentCurrentLine() }
            actions.onUndo = { [weak self] in self?.textView?.undoManager?.undo() }
            actions.onRedo = { [weak self] in self?.textView?.undoManager?.redo() }
            actions.onDismissKeyboard = { [weak self] in self?.textView?.resignFirstResponder() }

            let bar = IOSMarkdownKeyboardToolbar(
                actions: actions,
                showsLineStructureActions: true,
                accentColor: accentColor
            )
            self.toolbar = bar
            return bar
        }

        fileprivate func makeStyleSignature(for textView: UITextView) -> MarkdownSyntaxHighlighter.StyleSignature {
            MarkdownSyntaxHighlighter.makeSignature(
                text: textView.text ?? "",
                selectedRange: textView.selectedRange,
                subMode: parent.subMode,
                syntax: parent.syntax,
                fontSize: parent.fontSize,
                lineSpacing: parent.lineSpacing,
                highlightedLineNumber: highlightedLineNumber,
                palette: parent.palette
            )
        }

        public func textViewDidChange(_ textView: UITextView) {
            pendingTextSyncWorkItem?.cancel()
            pendingStylingWorkItem?.cancel()

            let syncItem = DispatchWorkItem { [weak self] in
                guard let self, let tv = self.textView else { return }
                let latest = tv.text ?? ""
                if latest != self.lastEmittedText {
                    self.isUpdatingFromTextView = true
                    self.lastEmittedText = latest
                    self.parent.text = latest
                    self.isUpdatingFromTextView = false
                }
                self.reportCursorLine(in: tv)
            }
            pendingTextSyncWorkItem = syncItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: syncItem)

            let styleItem = DispatchWorkItem { [weak self] in
                guard let self, let tv = self.textView else { return }
                if tv.markedTextRange == nil {
                    self.applyStyling()
                }
                self.checkWikilinkAutocomplete(in: tv)
            }
            pendingStylingWorkItem = styleItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: styleItem)
        }

        public func textViewDidEndEditing(_ textView: UITextView) {
            flushPendingTextSync()
        }

        func flushPendingTextSync() {
            pendingTextSyncWorkItem?.cancel()
            pendingTextSyncWorkItem = nil
            pendingStylingWorkItem?.cancel()
            pendingStylingWorkItem = nil
            guard let textView else { return }
            let latest = textView.text ?? ""
            if latest != lastEmittedText {
                isUpdatingFromTextView = true
                lastEmittedText = latest
                parent.text = latest
                isUpdatingFromTextView = false
            }
            if textView.markedTextRange == nil {
                applyStyling()
            }
        }

        public func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isProgrammaticUpdate else { return }
            reportCursorLine(in: textView)
            guard parent.subMode == .livePreview, textView.markedTextRange == nil else { return }
            let signature = makeStyleSignature(for: textView)
            if lastStyleSignature?.activeLineRange != signature.activeLineRange {
                applyStyling()
            }
        }

        public func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let textView, let onVisibleLineChange = parent.onVisibleLineChange else { return }
            let probeY = max(0, scrollView.contentOffset.y + textView.textContainerInset.top + 4)
            guard let pos = textView.closestPosition(to: CGPoint(x: 16, y: probeY)) else { return }
            let charOffset = textView.offset(from: textView.beginningOfDocument, to: pos)
            let oneBasedLine = MarkdownSyntaxHighlighter.zeroBasedLineIndex(for: charOffset, in: textView.text ?? "") + 1
            if oneBasedLine != lastReportedVisibleLine {
                lastReportedVisibleLine = oneBasedLine
                onVisibleLineChange(oneBasedLine)
            }
        }

        public func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            guard text == "\n" else { return true }
            let full = (textView.text ?? "") as NSString
            guard range.location <= full.length else { return true }
            let lineRange = full.lineRange(for: NSRange(location: range.location, length: 0))
            let line = full.substring(with: lineRange).trimmingCharacters(in: .newlines)
            guard let continuation = MarkdownSyntaxHighlighter.listContinuationPrefix(for: line) else {
                return true
            }

            if line.trimmingCharacters(in: .whitespaces) == continuation.trimmingCharacters(in: .whitespaces) {
                replaceRange(lineRange, with: "\n", cursorOffsetFromStart: 1, in: textView)
                return false
            }
            replaceRange(range, with: "\n\(continuation)", cursorOffsetFromStart: 1 + continuation.utf16.count, in: textView)
            return false
        }

        public func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            var extras: [UIMenuElement] = []

            if let linkRef = wikilinkAt(location: range.location, in: textView.text ?? "") {
                extras.append(UIAction(title: "Open [[\(linkRef.target)]]", image: UIImage(systemName: "arrow.up.right.square")) { [weak self] _ in
                    self?.parent.onOpenWikilink(linkRef)
                })
            } else if let mdLink = markdownLinkAt(location: range.location, in: textView.text ?? "") {
                if mdLink.destination.hasPrefix("#") {
                    let heading = String(mdLink.destination.dropFirst())
                    extras.append(UIAction(title: "Jump to \(mdLink.label)", image: UIImage(systemName: "arrow.down.to.line")) { [weak self] _ in
                        let ref = WikilinkReference(
                            raw: "[[\(mdLink.destination)]]",
                            target: "",
                            heading: heading,
                            alias: mdLink.label,
                            isEmbed: false,
                            lineNumber: 1
                        )
                        self?.parent.onOpenWikilink(ref)
                    })
                } else if let url = URL(string: mdLink.destination), url.scheme != nil {
                    extras.append(UIAction(title: "Open Link", image: UIImage(systemName: "safari")) { _ in
                        TextraPlatformActions.openExternalURL(url)
                    })
                }
            }

            if range.length > 0, parent.onCreateFlashcardFromSelection != nil {
                let nsText = (textView.text ?? "") as NSString
                if NSMaxRange(range) <= nsText.length {
                    let selected = nsText.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !selected.isEmpty {
                        extras.append(UIAction(title: "Create Flashcard…", image: UIImage(systemName: "plus.rectangle.on.rectangle")) { [weak self] _ in
                            self?.parent.onCreateFlashcardFromSelection?(selected)
                        })
                    }
                }
            }

            guard !extras.isEmpty else { return UIMenu(children: suggestedActions) }
            return UIMenu(children: extras + suggestedActions)
        }

        private func reportCursorLine(in textView: UITextView) {
            guard let onCursorLineChange = parent.onCursorLineChange else { return }
            let lineIndex = MarkdownSyntaxHighlighter.zeroBasedLineIndex(
                for: textView.selectedRange.location,
                in: textView.text ?? ""
            )
            guard lineIndex != lastReportedCursorLine else { return }
            lastReportedCursorLine = lineIndex
            DispatchQueue.main.async {
                onCursorLineChange(lineIndex)
            }
        }

        func scrollTo(line: Int) {
            guard let textView else { return }
            let targetRange = MarkdownSyntaxHighlighter.characterLocation(forOneBasedLine: line, in: textView.text ?? "")
            textView.selectedRange = targetRange
            textView.scrollRangeToVisible(targetRange)
        }

        func applyStyling() {
            guard let textView else { return }
            let savedSelection = textView.selectedRange
            lastStyleSignature = makeStyleSignature(for: textView)
            MarkdownSyntaxHighlighter.applyStyling(
                to: textView.textStorage,
                fullString: textView.text ?? "",
                selectedRange: savedSelection,
                subMode: parent.subMode,
                syntax: parent.syntax,
                palette: parent.palette,
                fontSize: parent.fontSize,
                lineSpacing: parent.lineSpacing,
                highlightedLineNumber: highlightedLineNumber
            )
            let clampedLoc = min(savedSelection.location, textView.textStorage.length)
            let clampedLen = min(savedSelection.length, max(0, textView.textStorage.length - clampedLoc))
            if textView.selectedRange != NSRange(location: clampedLoc, length: clampedLen) {
                textView.selectedRange = NSRange(location: clampedLoc, length: clampedLen)
            }
        }

        func wrapSelection(prefix: String, suffix: String) {
            guard let textView else { return }
            let range = textView.selectedRange
            let nsString = (textView.text ?? "") as NSString
            guard NSMaxRange(range) <= nsString.length else { return }
            let selected = nsString.substring(with: range)
            let replacement = "\(prefix)\(selected)\(suffix)"
            let cursorOffset = prefix.utf16.count + selected.utf16.count
            replaceRange(range, with: replacement, cursorOffsetFromStart: cursorOffset, in: textView)
            checkWikilinkAutocomplete(in: textView)
        }

        private func toggleHeadingOnCurrentLine() {
            guard let textView else { return }
            let nsText = (textView.text ?? "") as NSString
            let loc = min(textView.selectedRange.location, nsText.length)
            let lineRange = nsText.lineRange(for: NSRange(location: loc, length: 0))
            let line = nsText.substring(with: lineRange)
            if line.hasPrefix("### ") {
                replaceRange(NSRange(location: lineRange.location, length: 4), with: "", cursorOffsetFromStart: 0, in: textView)
            } else if line.hasPrefix("## ") {
                replaceRange(NSRange(location: lineRange.location, length: 3), with: "### ", cursorOffsetFromStart: 4, in: textView)
            } else if line.hasPrefix("# ") {
                replaceRange(NSRange(location: lineRange.location, length: 2), with: "## ", cursorOffsetFromStart: 3, in: textView)
            } else {
                replaceRange(NSRange(location: lineRange.location, length: 0), with: "# ", cursorOffsetFromStart: 2, in: textView)
            }
        }

        private func toggleLinePrefix(_ prefix: String) {
            guard let textView else { return }
            let nsText = (textView.text ?? "") as NSString
            let loc = min(textView.selectedRange.location, nsText.length)
            let lineRange = nsText.lineRange(for: NSRange(location: loc, length: 0))
            let line = nsText.substring(with: lineRange)
            if line.hasPrefix(prefix) {
                replaceRange(NSRange(location: lineRange.location, length: prefix.utf16.count), with: "", cursorOffsetFromStart: 0, in: textView)
            } else {
                replaceRange(NSRange(location: lineRange.location, length: 0), with: prefix, cursorOffsetFromStart: prefix.utf16.count, in: textView)
            }
        }

        private func indentCurrentLine() {
            guard let textView else { return }
            let nsText = (textView.text ?? "") as NSString
            let loc = min(textView.selectedRange.location, nsText.length)
            let lineRange = nsText.lineRange(for: NSRange(location: loc, length: 0))
            replaceRange(NSRange(location: lineRange.location, length: 0), with: "  ", cursorOffsetFromStart: 2, in: textView)
        }

        private func outdentCurrentLine() {
            guard let textView else { return }
            let nsText = (textView.text ?? "") as NSString
            let loc = min(textView.selectedRange.location, nsText.length)
            let lineRange = nsText.lineRange(for: NSRange(location: loc, length: 0))
            let line = nsText.substring(with: lineRange)
            if line.hasPrefix("  ") {
                replaceRange(NSRange(location: lineRange.location, length: 2), with: "", cursorOffsetFromStart: 0, in: textView)
            } else if line.hasPrefix("\t") {
                replaceRange(NSRange(location: lineRange.location, length: 1), with: "", cursorOffsetFromStart: 0, in: textView)
            }
        }

        private func replaceRange(
            _ range: NSRange,
            with replacement: String,
            cursorOffsetFromStart: Int,
            in textView: UITextView
        ) {
            pendingTextSyncWorkItem?.cancel()
            pendingStylingWorkItem?.cancel()
            let startOffset = range.location
            if let startPos = textView.position(from: textView.beginningOfDocument, offset: startOffset),
               let endPos = textView.position(from: startPos, offset: range.length),
               let uiRange = textView.textRange(from: startPos, to: endPos) {
                textView.replace(uiRange, withText: replacement)
            } else {
                let nsText = (textView.text ?? "") as NSString
                let updated = nsText.replacingCharacters(in: range, with: replacement)
                textView.text = updated
            }
            let targetCursor = min(startOffset + cursorOffsetFromStart, (textView.text ?? "").utf16.count)
            textView.selectedRange = NSRange(location: targetCursor, length: 0)
            flushPendingTextSync()
            checkWikilinkAutocomplete(in: textView)
        }

        private func wikilinkAt(location: Int, in text: String) -> WikilinkReference? {
            let nsText = text as NSString
            guard location < nsText.length else { return nil }
            let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
            let line = nsText.substring(with: lineRange)
            return MarkdownSyntaxHighlighter.findWikilink(in: line, atOffset: location - lineRange.location)
        }

        private func markdownLinkAt(location: Int, in text: String) -> (label: String, destination: String)? {
            let nsText = text as NSString
            guard location < nsText.length else { return nil }
            let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
            let line = nsText.substring(with: lineRange)
            return MarkdownSyntaxHighlighter.findMarkdownLink(in: line, atOffset: location - lineRange.location)
        }

        func checkWikilinkAutocomplete(in textView: UITextView) {
            let cursor = textView.selectedRange.location
            let nsText = (textView.text ?? "") as NSString
            guard cursor >= 2, cursor <= nsText.length else {
                toolbar?.updateAutocompleteSuggestions([]) { _ in }
                return
            }

            let lineRange = nsText.lineRange(for: NSRange(location: cursor, length: 0))
            let beforeCursor = nsText.substring(with: NSRange(location: lineRange.location, length: cursor - lineRange.location))
            guard let openRange = beforeCursor.range(of: "[[", options: .backwards) else {
                toolbar?.updateAutocompleteSuggestions([]) { _ in }
                return
            }
            let query = String(beforeCursor[openRange.upperBound...])
            guard !query.contains("]]"), !query.contains("\n") else {
                toolbar?.updateAutocompleteSuggestions([]) { _ in }
                return
            }

            let matches = parent.noteTitlesForAutocomplete.filter {
                query.isEmpty || $0.localizedCaseInsensitiveContains(query)
            }
            toolbar?.updateAutocompleteSuggestions(matches) { [weak self, weak textView] chosenTitle in
                guard let self, let textView else { return }
                let currentCursor = textView.selectedRange.location
                let replaceLen = min(query.utf16.count, currentCursor)
                let replaceRange = NSRange(location: currentCursor - replaceLen, length: replaceLen)
                let insertion = "\(chosenTitle)]]"
                self.replaceRange(replaceRange, with: insertion, cursorOffsetFromStart: insertion.utf16.count, in: textView)
                self.toolbar?.updateAutocompleteSuggestions([]) { _ in }
            }
        }
    }
}

/// Custom `UITextView` supporting iPad hardware keyboard Markdown shortcuts (`Cmd+B/I/E/K`).
public final class TextraUITextView: UITextView {
    weak var coordinator: StandardMarkdownTextView.Coordinator?

    public override var keyCommands: [UIKeyCommand]? {
        let base = super.keyCommands ?? []
        return base + [
            UIKeyCommand(input: "b", modifierFlags: .command, action: #selector(handleCmdB)),
            UIKeyCommand(input: "i", modifierFlags: .command, action: #selector(handleCmdI)),
            UIKeyCommand(input: "u", modifierFlags: .command, action: #selector(handleCmdU)),
            UIKeyCommand(input: "e", modifierFlags: .command, action: #selector(handleCmdE)),
            UIKeyCommand(input: "k", modifierFlags: .command, action: #selector(handleCmdK)),
        ]
    }

    public override func editMenu(for textRange: UITextRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        let sel = selectedRange
        guard sel.length > 0,
              coordinator?.parent.isHTMLConverterEnabled == true,
              let onConvert = coordinator?.parent.onConvertSelection else {
            return super.editMenu(for: textRange, suggestedActions: suggestedActions)
        }
        let fullText = (self.text ?? "") as NSString
        guard sel.location + sel.length <= fullText.length else {
            return super.editMenu(for: textRange, suggestedActions: suggestedActions)
        }
        let selectedStr = fullText.substring(with: sel)
        let htmlToMdAction = UIAction(title: L10n.tr("converter.selectionHTMLToMarkdown"), image: UIImage(systemName: "arrow.left.arrow.right")) { _ in
            onConvert(.htmlToMarkdown, selectedStr, sel)
        }
        let mdToHtmlAction = UIAction(title: L10n.tr("converter.selectionMarkdownToHTML"), image: UIImage(systemName: "chevron.left.forwardslash.chevron.right")) { _ in
            onConvert(.markdownToHTML, selectedStr, sel)
        }
        let convertMenu = UIMenu(title: L10n.tr("converter.title"), children: [htmlToMdAction, mdToHtmlAction])
        return UIMenu(children: [convertMenu] + suggestedActions)
    }

    @objc private func handleCmdB() { coordinator?.wrapSelection(prefix: "**", suffix: "**") }
    @objc private func handleCmdI() { coordinator?.wrapSelection(prefix: "*", suffix: "*") }
    @objc private func handleCmdU() {
        guard coordinator?.parent.syntax.allowsUnderlineTags == true else { return }
        coordinator?.wrapSelection(prefix: "<u>", suffix: "</u>")
    }
    @objc private func handleCmdE() { coordinator?.wrapSelection(prefix: "`", suffix: "`") }
    @objc private func handleCmdK() { coordinator?.wrapSelection(prefix: "[[", suffix: "]]") }
}
#endif
