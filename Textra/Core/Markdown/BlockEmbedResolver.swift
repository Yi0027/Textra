//
//  BlockEmbedResolver.swift
//  Textra
//
//  Locates, extracts, assigns, and surgically patches Obsidian-compatible `^block-id`
//  regions in Markdown documents for live bidirectional ![[Note#^block]] transclusion.
//

import Foundation

/// Records how a `^block-id` marker is attached to its target Markdown block.
public nonisolated enum BlockIDPlacement: Equatable, Sendable {
    case inlineTrailing
    case standaloneNextLine(hasBlankSeparator: Bool)
}

/// Extracted block region ready for live preview rendering and surgical two-way patching.
public nonisolated struct ResolvedBlockSlice: Equatable, Sendable {
    public let blockID: String
    public let contentLineRange: ClosedRange<Int>
    public let fullLineRange: ClosedRange<Int>
    public let idPlacement: BlockIDPlacement
    public let cleanBlockMarkdown: String
    public let parsedBlock: MarkdownBlock?

    public init(
        blockID: String,
        contentLineRange: ClosedRange<Int>,
        fullLineRange: ClosedRange<Int>,
        idPlacement: BlockIDPlacement,
        cleanBlockMarkdown: String,
        parsedBlock: MarkdownBlock?
    ) {
        self.blockID = blockID
        self.contentLineRange = contentLineRange
        self.fullLineRange = fullLineRange
        self.idPlacement = idPlacement
        self.cleanBlockMarkdown = cleanBlockMarkdown
        self.parsedBlock = parsedBlock
    }
}

/// Summary of an addressable `^block-id` inside a Markdown document for embed pickers.
public nonisolated struct BlockIDSummary: Identifiable, Equatable, Sendable {
    public var id: String { blockID }
    public let blockID: String
    public let lineNumber: Int
    public let preview: String

    public init(blockID: String, lineNumber: Int, preview: String) {
        self.blockID = blockID
        self.lineNumber = lineNumber
        self.preview = preview
    }
}

/// Pure-Swift resolver and surgical patcher for Obsidian `^block-id` block embeds.
public nonisolated enum BlockEmbedResolver {
    // MARK: - Extraction

    /// Finds `blockID` in `rawMarkdown` (skipping frontmatter, code fences, and math blocks)
    /// and returns its parsed AST block + exact source line range.
    public static func extractBlock(
        blockID: String,
        from rawMarkdown: String,
        syntax: SyntaxExtensionSettings = .allEnabled
    ) -> ResolvedBlockSlice? {
        let targetID = normalizeBlockID(blockID)
        guard !targetID.isEmpty else { return nil }

        let lines = splitLines(rawMarkdown)
        let protected = computeProtectedLineFlags(lines)

        // Form 1: standalone `^block-id` line immediately after a block (with up to 1 blank separator line).
        for idx in lines.indices where !protected[idx] {
            if let standaloneID = parseStandaloneBlockID(lines[idx]), standaloneID == targetID {
                var endIdx = idx - 1
                var hasBlankSeparator = false
                if endIdx >= 0 && !protected[endIdx] && lines[endIdx].trimmingCharacters(in: .whitespaces).isEmpty {
                    hasBlankSeparator = true
                    endIdx -= 1
                }
                guard endIdx >= 0 else { continue }
                // Do not cross past leading frontmatter delimiter.
                if protected[endIdx] && isFrontmatterBoundaryLine(lines, index: endIdx) {
                    continue
                }
                let startIdx = findBlockStartIndex(endingAt: endIdx, in: lines, protected: protected)
                let sliceLines = Array(lines[startIdx...endIdx])
                let cleanMD = sliceLines.joined(separator: "\n")
                let parsed = MarkdownParser.parse(cleanMD, syntax: syntax).blocks.first
                return ResolvedBlockSlice(
                    blockID: targetID,
                    contentLineRange: startIdx...endIdx,
                    fullLineRange: startIdx...idx,
                    idPlacement: .standaloneNextLine(hasBlankSeparator: hasBlankSeparator),
                    cleanBlockMarkdown: cleanMD,
                    parsedBlock: parsed
                )
            }
        }

        // Form 2: trailing inline ` ^block-id` at the end of a paragraph, heading, list/task item, or progress bar.
        for idx in lines.indices where !protected[idx] {
            if let (strippedLine, foundID) = extractInlineTrailingBlockID(from: lines[idx]), foundID == targetID {
                let startIdx: Int
                if isSingleLineInlineIDBlock(strippedLine) {
                    startIdx = idx
                } else {
                    startIdx = findParagraphStartIndex(endingAt: idx, in: lines, protected: protected)
                }
                var sliceLines = Array(lines[startIdx...idx])
                sliceLines[sliceLines.count - 1] = strippedLine
                let cleanMD = sliceLines.joined(separator: "\n")
                let parsed = MarkdownParser.parse(cleanMD, syntax: syntax).blocks.first
                return ResolvedBlockSlice(
                    blockID: targetID,
                    contentLineRange: startIdx...idx,
                    fullLineRange: startIdx...idx,
                    idPlacement: .inlineTrailing,
                    cleanBlockMarkdown: cleanMD,
                    parsedBlock: parsed
                )
            }
        }

        return nil
    }

    // MARK: - Surgical Two-Way Patching

    /// Replaces only the lines belonging to `blockID`, preserving `^blockID` and every other line untouched.
    public static func replaceBlock(
        blockID: String,
        in rawMarkdown: String,
        withNewCleanMarkdown newCleanMarkdown: String,
        syntax: SyntaxExtensionSettings = .allEnabled
    ) -> String? {
        guard let slice = extractBlock(blockID: blockID, from: rawMarkdown, syntax: syntax) else {
            return nil
        }

        let normalizedInput = normalizeNewlines(rawMarkdown)
        let hadTrailingNewline = normalizedInput.hasSuffix("\n")
        var lines = normalizedInput.components(separatedBy: "\n")
        if hadTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        var trimmedReplacement = normalizeNewlines(newCleanMarkdown)
        while trimmedReplacement.hasSuffix("\n") {
            trimmedReplacement.removeLast()
        }
        let replacementLines = trimmedReplacement.isEmpty ? [""] : trimmedReplacement.components(separatedBy: "\n")

        var finalReplacement: [String]
        switch slice.idPlacement {
        case .inlineTrailing:
            if replacementLines.count == 1,
               let singleLine = replacementLines.first,
               canAttachInlineBlockID(to: singleLine) {
                let cleaned = stripTrailingBlockID(from: singleLine)
                finalReplacement = ["\(cleaned) ^\(slice.blockID)"]
            } else {
                finalReplacement = replacementLines + ["^\(slice.blockID)"]
            }

        case .standaloneNextLine(let hasBlankSeparator):
            finalReplacement = replacementLines
            if hasBlankSeparator {
                finalReplacement.append("")
            }
            finalReplacement.append("^\(slice.blockID)")
        }

        guard slice.fullLineRange.lowerBound >= 0,
              slice.fullLineRange.upperBound < lines.count else {
            return nil
        }
        lines.replaceSubrange(slice.fullLineRange, with: finalReplacement)
        let joined = lines.joined(separator: "\n")
        return hadTrailingNewline ? (joined + "\n") : joined
    }

    // MARK: - Block ID Assignment & Discovery

    /// Ensures the block enclosing `oneBasedLine` has a `^block-id`, assigning one cleanly if missing.
    public static func ensureBlockID(
        atLine oneBasedLine: Int,
        in rawMarkdown: String,
        syntax: SyntaxExtensionSettings = .allEnabled
    ) -> (updatedMarkdown: String, blockID: String) {
        let normalized = normalizeNewlines(rawMarkdown)
        let hadTrailingNewline = normalized.hasSuffix("\n")
        var lines = normalized.components(separatedBy: "\n")
        if hadTrailingNewline, lines.last == "" {
            lines.removeLast()
        }
        guard !lines.isEmpty else {
            let newID = generateUniqueBlockID(notPresentIn: rawMarkdown)
            return (normalized, newID)
        }

        let protected = computeProtectedLineFlags(lines)
        var targetIdx = min(max(0, oneBasedLine - 1), lines.count - 1)

        // If cursor is inside leading frontmatter or on a blank line, step forward to the first body content line first.
        var scanForward = targetIdx
        while scanForward < lines.count && (
            (protected[scanForward] && lines[scanForward].trimmingCharacters(in: .whitespaces).isEmpty == false && isFrontmatterLine(lines, index: scanForward))
            || (!protected[scanForward] && lines[scanForward].trimmingCharacters(in: .whitespaces).isEmpty)
        ) {
            scanForward += 1
        }
        if scanForward < lines.count {
            targetIdx = scanForward
        } else {
            // Fall back backward to the nearest non-blank line.
            while targetIdx > 0 && !protected[targetIdx] && lines[targetIdx].trimmingCharacters(in: .whitespaces).isEmpty {
                targetIdx -= 1
            }
        }

        // If cursor is on a standalone `^id` line itself, reuse it directly.
        if !protected[targetIdx], let standalone = parseStandaloneBlockID(lines[targetIdx]) {
            return (rawMarkdown, standalone)
        }

        // Check existing inline trailing ` ^id` on target line.
        if !protected[targetIdx], let (_, existingInline) = extractInlineTrailingBlockID(from: lines[targetIdx]) {
            return (rawMarkdown, existingInline)
        }

        let blockEnd = findBlockEndIndex(enclosing: targetIdx, in: lines, protected: protected)

        // Check existing inline trailing ` ^id` on the last line of the enclosed block.
        if !protected[blockEnd], let (_, existingEndInline) = extractInlineTrailingBlockID(from: lines[blockEnd]) {
            return (rawMarkdown, existingEndInline)
        }

        // Check standalone `^id` immediately following the enclosed block (with up to 1 blank line).
        if blockEnd + 1 < lines.count && !protected[blockEnd + 1] {
            if let existingNext = parseStandaloneBlockID(lines[blockEnd + 1]) {
                return (rawMarkdown, existingNext)
            }
            if lines[blockEnd + 1].trimmingCharacters(in: .whitespaces).isEmpty,
               blockEnd + 2 < lines.count,
               !protected[blockEnd + 2],
               let existingAfterBlank = parseStandaloneBlockID(lines[blockEnd + 2]) {
                return (rawMarkdown, existingAfterBlank)
            }
        }

        let newID = generateUniqueBlockID(notPresentIn: rawMarkdown)
        if !protected[blockEnd],
           canAttachInlineBlockID(to: lines[blockEnd]),
           findBlockStartIndex(endingAt: blockEnd, in: lines, protected: protected) == blockEnd {
            let cleaned = lines[blockEnd].replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            lines[blockEnd] = "\(cleaned) ^\(newID)"
        } else {
            lines.insert("^\(newID)", at: blockEnd + 1)
        }

        let result = lines.joined(separator: "\n") + (hadTrailingNewline ? "\n" : "")
        return (result, newID)
    }

    /// Lists all addressable `^block-id` markers in `rawMarkdown` along with short previews.
    public static func listBlockIDs(in rawMarkdown: String) -> [BlockIDSummary] {
        let lines = splitLines(rawMarkdown)
        let protected = computeProtectedLineFlags(lines)
        var summaries: [BlockIDSummary] = []
        var seen = Set<String>()

        for idx in lines.indices where !protected[idx] {
            if let standalone = parseStandaloneBlockID(lines[idx]), seen.insert(standalone).inserted {
                var prevIdx = idx - 1
                if prevIdx >= 0 && lines[prevIdx].trimmingCharacters(in: .whitespaces).isEmpty {
                    prevIdx -= 1
                }
                let startIdx = prevIdx >= 0
                    ? findBlockStartIndex(endingAt: prevIdx, in: lines, protected: protected)
                    : idx
                let preview = lines[startIdx...max(startIdx, prevIdx)]
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .first(where: { !$0.isEmpty }) ?? "^\(standalone)"
                summaries.append(BlockIDSummary(
                    blockID: standalone,
                    lineNumber: startIdx + 1,
                    preview: String(preview.prefix(64))
                ))
            } else if let (stripped, inlineID) = extractInlineTrailingBlockID(from: lines[idx]),
                      seen.insert(inlineID).inserted {
                let preview = stripped.trimmingCharacters(in: .whitespaces)
                summaries.append(BlockIDSummary(
                    blockID: inlineID,
                    lineNumber: idx + 1,
                    preview: String(preview.prefix(64))
                ))
            }
        }
        return summaries
    }

    /// Returns the block ID if `inlines` represents a standalone `^block-id` paragraph.
    public static func standaloneBlockID(from inlines: [MarkdownInline]) -> String? {
        guard inlines.count == 1, case .text(let raw) = inlines[0] else { return nil }
        return parseStandaloneBlockID(raw)
    }

    /// Strips a trailing `^block-id` marker from an inline array without disturbing superscripts or math.
    public static func extractTrailingBlockID(from inlines: [MarkdownInline]) -> (inlines: [MarkdownInline], blockID: String?) {
        guard let last = inlines.last else { return (inlines, nil) }

        if case .text(let lastRaw) = last {
            if let (stripped, foundID) = extractInlineTrailingBlockID(from: lastRaw) {
                var updated = Array(inlines.dropLast())
                if !stripped.isEmpty {
                    updated.append(.text(stripped))
                }
                return (updated, foundID)
            }

            if inlines.count >= 2,
               let firstChar = lastRaw.first,
               (firstChar == " " || firstChar == "\t"),
               let foundID = parseStandaloneBlockID(lastRaw) {
                return (Array(inlines.dropLast()), foundID)
            }

            if inlines.count >= 2,
               inlines[inlines.count - 2] == .softBreak,
               let foundID = parseStandaloneBlockID(lastRaw) {
                return (Array(inlines.dropLast(2)), foundID)
            }
        }

        return (inlines, nil)
    }

    /// Convenience wrapper returning only display inlines with any trailing `^block-id` removed.
    public static func strippingTrailingBlockID(from inlines: [MarkdownInline]) -> [MarkdownInline] {
        extractTrailingBlockID(from: inlines).inlines
    }

    /// Strips a valid trailing ` ^block-id` token from a single line without altering math or superscripts.
    public static func stripTrailingBlockID(from line: String) -> String {
        extractInlineTrailingBlockID(from: line)?.strippedLine ?? line
    }

    // MARK: - Block Boundary & Syntax Helpers

    private static func normalizeNewlines(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func splitLines(_ rawMarkdown: String) -> [String] {
        let normalized = normalizeNewlines(rawMarkdown)
        var lines = normalized.components(separatedBy: "\n")
        if normalized.hasSuffix("\n"), lines.last == "" {
            lines.removeLast()
        }
        return lines
    }

    private static func normalizeBlockID(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("^") {
            cleaned.removeFirst()
        }
        return isValidBlockIDToken(cleaned) ? cleaned : ""
    }

    private static func isValidBlockIDToken(_ token: String) -> Bool {
        guard !token.isEmpty else { return false }
        return token.allSatisfy { ch in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-")
        }
    }

    public static func parseStandaloneBlockID(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("^") else { return nil }
        let candidate = String(trimmed.dropFirst())
        return isValidBlockIDToken(candidate) ? candidate : nil
    }

    public static func extractInlineTrailingBlockID(from line: String) -> (strippedLine: String, blockID: String)? {
        let trimmedEnd = line.replacingOccurrences(of: "[ \\t]+$", with: "", options: .regularExpression)
        guard let lastSpace = trimmedEnd.lastIndex(where: { $0 == " " || $0 == "\t" }) else {
            return nil
        }
        let trailingToken = String(trimmedEnd[trimmedEnd.index(after: lastSpace)...])
        guard trailingToken.hasPrefix("^") else { return nil }
        let candidate = String(trailingToken.dropFirst())
        guard isValidBlockIDToken(candidate) else { return nil }

        let beforeToken = String(trimmedEnd[..<lastSpace]).replacingOccurrences(
            of: "[ \\t]+$",
            with: "",
            options: .regularExpression
        )
        guard !beforeToken.isEmpty else { return nil }
        return (beforeToken, candidate)
    }

    private static func computeProtectedLineFlags(_ lines: [String]) -> [Bool] {
        var flags = [Bool](repeating: false, count: lines.count)
        var idx = 0

        // Skip leading YAML frontmatter.
        if let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" {
            for closeIdx in 1..<lines.count {
                if lines[closeIdx].trimmingCharacters(in: .whitespaces) == "---" {
                    for f in 0...closeIdx {
                        flags[f] = true
                    }
                    idx = closeIdx + 1
                    break
                }
            }
        }

        var fenceChar: Character?
        var fenceLen = 0
        var inMath = false

        while idx < lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if let active = fenceChar {
                flags[idx] = true
                if trimmed.first == active {
                    let count = trimmed.prefix(while: { $0 == active }).count
                    if count >= fenceLen && trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty {
                        fenceChar = nil
                        fenceLen = 0
                    }
                }
            } else if !inMath, let opened = parseCodeFenceOpen(trimmed) {
                flags[idx] = true
                fenceChar = opened.char
                fenceLen = opened.len
            } else if trimmed == "$$" {
                flags[idx] = true
                inMath.toggle()
            } else if inMath {
                flags[idx] = true
            }
            idx += 1
        }

        return flags
    }

    private static func parseCodeFenceOpen(_ trimmed: String) -> (char: Character, len: Int)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let count = trimmed.prefix(while: { $0 == first }).count
        guard count >= 3 else { return nil }
        if first == "`" && trimmed.dropFirst(count).contains("`") { return nil }
        return (first, count)
    }

    private static func isFrontmatterBoundaryLine(_ lines: [String], index: Int) -> Bool {
        lines[index].trimmingCharacters(in: .whitespaces) == "---"
    }

    private static func isFrontmatterLine(_ lines: [String], index: Int) -> Bool {
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else {
            return false
        }
        for closeIdx in 1..<lines.count {
            if lines[closeIdx].trimmingCharacters(in: .whitespaces) == "---" {
                return index <= closeIdx
            }
        }
        return false
    }

    private static func findBlockStartIndex(endingAt endIdx: Int, in lines: [String], protected: [Bool]) -> Int {
        let trimmedEnd = lines[endIdx].trimmingCharacters(in: .whitespaces)

        // Code block or display math block
        if protected[endIdx] {
            var cur = endIdx - 1
            while cur >= 0 && protected[cur] {
                cur -= 1
            }
            return cur + 1
        }

        // </details> or </tag> HTML block
        if trimmedEnd.lowercased() == "</details>" {
            var cur = endIdx - 1
            while cur >= 0 {
                if !protected[cur] && lines[cur].trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("<details") {
                    return cur
                }
                cur -= 1
            }
        }
        if trimmedEnd.hasPrefix("</"), trimmedEnd.hasSuffix(">") {
            let tagName = String(trimmedEnd.dropFirst(2).dropLast()).trimmingCharacters(in: .whitespaces).lowercased()
            if HTMLTagCatalog.blockLevelTags.contains(tagName) {
                var cur = endIdx - 1
                while cur >= 0 {
                    if !protected[cur],
                       let (openTag, _, _, _) = HTMLDocumentParser.parseOpeningTag(
                           in: lines[cur].trimmingCharacters(in: .whitespaces),
                           at: lines[cur].trimmingCharacters(in: .whitespaces).startIndex
                       ),
                       openTag == tagName {
                        return cur
                    }
                    cur -= 1
                }
            }
        }

        // :::tabs / :::columns block
        if trimmedEnd == ":::" {
            var cur = endIdx - 1
            while cur >= 0 {
                let t = lines[cur].trimmingCharacters(in: .whitespaces)
                if !protected[cur] && (t.hasPrefix(":::tabs") || t.hasPrefix(":::columns")) {
                    return cur
                }
                cur -= 1
            }
        }

        // Heading, progress bar, or HR
        if isStrictlySingleLineBlock(lines[endIdx]) {
            return endIdx
        }

        // GFM Table
        if lines[endIdx].contains("|") && endIdx > 0 && lines[endIdx - 1].contains("|") {
            var cur = endIdx
            while cur > 0 && !protected[cur - 1] && lines[cur - 1].contains("|") && !lines[cur - 1].trimmingCharacters(in: .whitespaces).isEmpty {
                cur -= 1
            }
            return cur
        }

        // Callout or blockquote
        if trimmedEnd.hasPrefix(">") {
            var cur = endIdx
            while cur > 0 && !protected[cur - 1] && lines[cur - 1].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                cur -= 1
            }
            return cur
        }

        // List / task list
        if isListOrTaskLine(lines[endIdx]) {
            var cur = endIdx
            while cur > 0 && !protected[cur - 1] {
                let prev = lines[cur - 1]
                if prev.trimmingCharacters(in: .whitespaces).isEmpty { break }
                if isListOrTaskLine(prev) || prev.hasPrefix("  ") || prev.hasPrefix("\t") {
                    cur -= 1
                } else {
                    break
                }
            }
            return cur
        }

        return findParagraphStartIndex(endingAt: endIdx, in: lines, protected: protected)
    }

    private static func findBlockEndIndex(enclosing lineIdx: Int, in lines: [String], protected: [Bool]) -> Int {
        // Inside fenced code or math block
        if protected[lineIdx] {
            var cur = lineIdx
            while cur + 1 < lines.count && protected[cur + 1] {
                cur += 1
            }
            return cur
        }

        let trimmed = lines[lineIdx].trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased().hasPrefix("<details") {
            var cur = lineIdx + 1
            while cur < lines.count {
                if !protected[cur] && lines[cur].trimmingCharacters(in: .whitespaces).lowercased() == "</details>" {
                    return cur
                }
                cur += 1
            }
        }
        if trimmed.hasPrefix("<"),
           let (openTag, _, isSelfClosing, _) = HTMLDocumentParser.parseOpeningTag(in: trimmed, at: trimmed.startIndex),
           HTMLTagCatalog.blockLevelTags.contains(openTag),
           !isSelfClosing,
           !HTMLTagCatalog.voidTags.contains(openTag) {
            let closeToken = "</\(openTag)>"
            if trimmed.lowercased().contains(closeToken) {
                return lineIdx
            }
            var cur = lineIdx + 1
            while cur < lines.count {
                if !protected[cur] && lines[cur].trimmingCharacters(in: .whitespaces).lowercased().contains(closeToken) {
                    return cur
                }
                cur += 1
            }
        }

        if trimmed.hasPrefix(":::tabs") || trimmed.hasPrefix(":::columns") {
            var cur = lineIdx + 1
            while cur < lines.count {
                if !protected[cur] && lines[cur].trimmingCharacters(in: .whitespaces) == ":::" {
                    return cur
                }
                cur += 1
            }
        }

        if isStrictlySingleLineBlock(lines[lineIdx]) {
            return lineIdx
        }

        if lines[lineIdx].contains("|") {
            var cur = lineIdx
            while cur + 1 < lines.count && !protected[cur + 1]
                && !lines[cur + 1].trimmingCharacters(in: .whitespaces).isEmpty
                && lines[cur + 1].contains("|") {
                cur += 1
            }
            if cur > lineIdx { return cur }
        }

        if trimmed.hasPrefix(">") {
            var cur = lineIdx
            while cur + 1 < lines.count && !protected[cur + 1] && lines[cur + 1].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                cur += 1
            }
            return cur
        }

        if isListOrTaskLine(lines[lineIdx]) {
            var cur = lineIdx
            while cur + 1 < lines.count && !protected[cur + 1] {
                let next = lines[cur + 1]
                if next.trimmingCharacters(in: .whitespaces).isEmpty { break }
                if isListOrTaskLine(next) || next.hasPrefix("  ") || next.hasPrefix("\t") {
                    cur += 1
                } else {
                    break
                }
            }
            return cur
        }

        var cur = lineIdx
        while cur + 1 < lines.count && !protected[cur + 1] {
            let nextTrimmed = lines[cur + 1].trimmingCharacters(in: .whitespaces)
            if nextTrimmed.isEmpty || isBlockStarter(lines[cur + 1]) || parseStandaloneBlockID(lines[cur + 1]) != nil {
                break
            }
            cur += 1
        }
        return cur
    }

    private static func findParagraphStartIndex(endingAt endIdx: Int, in lines: [String], protected: [Bool]) -> Int {
        var cur = endIdx
        while cur > 0 && !protected[cur - 1] {
            let prev = lines[cur - 1]
            let prevTrimmed = prev.trimmingCharacters(in: .whitespaces)
            if prevTrimmed.isEmpty || isBlockStarter(prev) || parseStandaloneBlockID(prev) != nil {
                break
            }
            cur -= 1
        }
        return cur
    }

    private static func isStrictlySingleLineBlock(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed == "---" || trimmed == "***" {
            return true
        }
        if trimmed.hasPrefix("#") && (trimmed.contains(" ") || trimmed.hasPrefix("##")) {
            return true
        }
        if trimmed.lowercased().hasPrefix("[progress:") && trimmed.hasSuffix("]") {
            return true
        }
        return false
    }

    private static func isSingleLineInlineIDBlock(_ line: String) -> Bool {
        isStrictlySingleLineBlock(line) || isListOrTaskLine(line)
    }

    private static func isListOrTaskLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            return true
        }
        if let dotIdx = trimmed.firstIndex(of: "."),
           dotIdx > trimmed.startIndex,
           Int(String(trimmed[..<dotIdx])) != nil,
           trimmed[trimmed.index(after: dotIdx)...].hasPrefix(" ") {
            return true
        }
        return false
    }

    private static func isBlockStarter(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("#")
            || trimmed.hasPrefix(">")
            || trimmed.hasPrefix(":::")
            || trimmed.lowercased().hasPrefix("<details")
            || trimmed == "---"
            || trimmed == "***"
            || isListOrTaskLine(line)
            || trimmed.lowercased().hasPrefix("[progress:")
    }

    private static func canAttachInlineBlockID(to line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("|") && (trimmed.hasPrefix("|") || trimmed.hasSuffix("|")) {
            return false
        }
        if trimmed == ":::" || trimmed.lowercased() == "</details>" || trimmed == "$$" || trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
            return false
        }
        return true
    }

    private static func generateUniqueBlockID(notPresentIn text: String) -> String {
        let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")
        for _ in 0..<40 {
            let suffix = String((0..<5).compactMap { _ in alphabet.randomElement() })
            let candidate = "b\(suffix)"
            if !text.contains("^\(candidate)") {
                return candidate
            }
        }
        return "blk\(Int.random(in: 1000...9999))"
    }
}
