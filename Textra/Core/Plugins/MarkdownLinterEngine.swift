//
//  MarkdownLinterEngine.swift
//  Textra
//
//  Context-aware Markdown linter & formatter that normalizes whitespace, headings,
//  bullet lists, GFM tables, and YAML frontmatter without touching code or math blocks.
//

import Foundation

/// Outcome produced by running `MarkdownLinterEngine.lint`.
public nonisolated struct MarkdownLintResult: Equatable, Sendable {
    public let formattedText: String
    public let didChange: Bool
    public let appliedRuleCount: Int
    public let summary: [String]

    public init(
        formattedText: String,
        didChange: Bool,
        appliedRuleCount: Int,
        summary: [String]
    ) {
        self.formattedText = formattedText
        self.didChange = didChange
        self.appliedRuleCount = appliedRuleCount
        self.summary = summary
    }
}

/// Deterministic, non-destructive Markdown formatter & style linter.
public nonisolated enum MarkdownLinterEngine {
    /// Formats `markdown` according to `settings`, preserving fenced code and display math verbatim.
    public static func lint(
        _ markdown: String,
        settings: LinterSettings = LinterSettings(),
        referenceDate: Date = Date()
    ) -> MarkdownLintResult {
        let normalizedInput = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var appliedRules: [String] = []
        let lines = normalizedInput.components(separatedBy: "\n")

        let (frontmatterLines, bodyStartIndex) = extractFrontmatter(from: lines)
        var processedFrontmatter = frontmatterLines

        if !processedFrontmatter.isEmpty {
            if settings.normalizeFrontmatterTags {
                let updated = lintFrontmatterTags(processedFrontmatter)
                if updated != processedFrontmatter {
                    processedFrontmatter = updated
                    appliedRules.append("Normalized frontmatter tags")
                }
            }
            if settings.updateModifiedTimestamp {
                let updated = upsertModifiedTimestamp(processedFrontmatter, date: referenceDate)
                if updated != processedFrontmatter {
                    processedFrontmatter = updated
                    appliedRules.append("Updated modified date")
                }
            }
        }

        var bodyLines = Array(lines[bodyStartIndex...])

        if settings.trimTrailingWhitespace {
            let updated = trimTrailingWhitespace(
                in: bodyLines,
                preserveTwoSpaceHardBreaks: settings.preserveTwoSpaceHardBreaks
            )
            if updated != bodyLines {
                bodyLines = updated
                appliedRules.append("Trimmed trailing whitespace")
            }
        }

        if settings.normalizeBulletListMarkers {
            let updated = normalizeBulletMarkers(in: bodyLines)
            if updated != bodyLines {
                bodyLines = updated
                appliedRules.append("Unified bullet list markers")
            }
        }

        if settings.normalizeHeadingSpacing {
            let updated = normalizeHeadings(in: bodyLines)
            if updated != bodyLines {
                bodyLines = updated
                appliedRules.append("Normalized heading spacing")
            }
        }

        if settings.alignMarkdownTables {
            let updated = alignTables(in: bodyLines)
            if updated != bodyLines {
                bodyLines = updated
                appliedRules.append("Aligned Markdown tables")
            }
        }

        if settings.formatHTMLIndentation {
            let updated = formatHTMLBlocks(in: bodyLines)
            if updated != bodyLines {
                bodyLines = updated
                appliedRules.append("Formatted HTML indentation")
            }
        }

        if settings.collapseMultipleBlankLines {
            let updated = collapseBlankLines(in: bodyLines)
            if updated != bodyLines {
                bodyLines = updated
                appliedRules.append("Collapsed extra blank lines")
            }
        }

        var combinedLines: [String] = []
        if !processedFrontmatter.isEmpty {
            combinedLines.append("---")
            combinedLines.append(contentsOf: processedFrontmatter)
            combinedLines.append("---")
        }
        combinedLines.append(contentsOf: bodyLines)

        var output = combinedLines.joined(separator: "\n")

        if settings.ensureSingleTrailingNewline {
            let updated = normalizeTrailingNewline(output)
            if updated != output {
                output = updated
                appliedRules.append("Normalized trailing newline")
            }
        }

        let didChange = output != markdown
        if didChange && appliedRules.isEmpty && output != normalizedInput {
            appliedRules.append("Normalized line endings")
        }

        return MarkdownLintResult(
            formattedText: output,
            didChange: didChange,
            appliedRuleCount: appliedRules.count,
            summary: appliedRules
        )
    }

    // MARK: - Frontmatter

    private static func extractFrontmatter(from lines: [String]) -> (frontmatter: [String], bodyStartIndex: Int) {
        guard let first = lines.first,
              first.trimmingCharacters(in: .whitespaces) == "---" else {
            return ([], 0)
        }
        for idx in 1..<lines.count {
            if lines[idx].trimmingCharacters(in: .whitespaces) == "---" {
                return (Array(lines[1..<idx]), idx + 1)
            }
        }
        return ([], 0)
    }

    private static func lintFrontmatterTags(_ lines: [String]) -> [String] {
        var result = lines
        var idx = 0
        while idx < result.count {
            let line = result[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let colonRange = trimmed.range(of: ":") else {
                idx += 1
                continue
            }
            let key = String(trimmed[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespaces).lowercased()
            guard key == "tags" || key == "tag" else {
                idx += 1
                continue
            }

            let rawValue = String(trimmed[colonRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !rawValue.isEmpty {
                let normalized = normalizeTagTokens(splitInlineYAMLList(rawValue))
                let leadingIndent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
                let formattedList = "[\(normalized.joined(separator: ", "))]"
                let originalKey = String(trimmed[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                result[idx] = "\(leadingIndent)\(originalKey): \(formattedList)"
                idx += 1
                continue
            }

            // Multi-line YAML sequence (`tags:\n  - foo`)
            var itemEnd = idx + 1
            var rawItems: [String] = []
            var itemIndent = "  "
            while itemEnd < result.count {
                let nextLine = result[itemEnd]
                let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                if nextTrimmed.hasPrefix("- ") {
                    if rawItems.isEmpty {
                        itemIndent = String(nextLine.prefix(while: { $0 == " " || $0 == "\t" }))
                    }
                    rawItems.append(String(nextTrimmed.dropFirst(2)))
                    itemEnd += 1
                } else if nextTrimmed == "-" {
                    itemEnd += 1
                } else {
                    break
                }
            }
            if !rawItems.isEmpty {
                let normalized = normalizeTagTokens(rawItems)
                let replacement = normalized.map { "\(itemIndent)- \($0)" }
                result.replaceSubrange((idx + 1)..<itemEnd, with: replacement)
                idx += 1 + replacement.count
                continue
            }
            idx += 1
        }
        return result
    }

    private static func splitInlineYAMLList(_ raw: String) -> [String] {
        var inner = raw.trimmingCharacters(in: .whitespaces)
        if inner.hasPrefix("[") && inner.hasSuffix("]") && inner.count >= 2 {
            inner = String(inner.dropFirst().dropLast())
        }
        let separatorSet = CharacterSet(charactersIn: ",")
        let commaSplit = inner.components(separatedBy: separatorSet)
        if commaSplit.count == 1 && !inner.contains(",") {
            return inner.components(separatedBy: .whitespaces)
        }
        return commaSplit
    }

    private static func normalizeTagTokens(_ rawTokens: [String]) -> [String] {
        var seen = Set<String>()
        for token in rawTokens {
            var cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
            if (cleaned.hasPrefix("\"") && cleaned.hasSuffix("\"") && cleaned.count >= 2) ||
               (cleaned.hasPrefix("'") && cleaned.hasSuffix("'") && cleaned.count >= 2) {
                cleaned = String(cleaned.dropFirst().dropLast())
            }
            while cleaned.hasPrefix("#") {
                cleaned.removeFirst()
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !cleaned.isEmpty {
                seen.insert(cleaned)
            }
        }
        return seen.sorted()
    }

    private static func upsertModifiedTimestamp(_ lines: [String], date: Date) -> [String] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let dateString = formatter.string(from: date)

        var result = lines
        for idx in result.indices {
            let trimmed = result[idx].trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()
            if lower.hasPrefix("updated:") || lower.hasPrefix("modified:") {
                let colon = trimmed.firstIndex(of: ":")!
                let key = String(trimmed[..<colon])
                let indent = String(result[idx].prefix(while: { $0 == " " || $0 == "\t" }))
                result[idx] = "\(indent)\(key): \(dateString)"
                return result
            }
        }
        result.append("updated: \(dateString)")
        return result
    }

    // MARK: - Code / Math / HTML Zone Tracking

    private static let rawHTMLTags: Set<String> = [
        "pre", "style", "script", "svg", "textarea", "xmp", "listing", "plaintext"
    ]

    private static let htmlContainerTags: Set<String> = [
        "table", "thead", "tbody", "tfoot", "tr", "colgroup",
        "form", "fieldset", "select", "dl", "figure", "math",
        "div", "section", "article", "aside", "header", "footer",
        "nav", "main", "dialog", "multicol", "frameset", "ul", "ol"
    ]

    private static let htmlTagRegex = try? NSRegularExpression(
        pattern: #"<(/?)([a-zA-Z][a-zA-Z0-9-]*)(?:\s[^>]*)?(/?)>"#
    )

    private struct ZoneTracker {
        private var fenceChar: Character?
        private var fenceLength: Int = 0
        private var inMathBlock: Bool = false
        private var activeRawHTMLTag: String?
        private var inHTMLComment: Bool = false
        private var htmlContainerDepth: Int = 0

        var isProtected: Bool {
            fenceChar != nil || inMathBlock || activeRawHTMLTag != nil || inHTMLComment
        }

        var isInHTMLBlock: Bool {
            htmlContainerDepth > 0 || activeRawHTMLTag != nil || inHTMLComment
        }

        /// Updates state for `line` and returns `true` if `line` (or its interior) must stay untouched by Markdown rules.
        mutating func advance(line: String) -> Bool {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if let activeChar = fenceChar {
                if isClosingFence(trimmed, char: activeChar, minLength: fenceLength) {
                    fenceChar = nil
                    fenceLength = 0
                }
                return true
            }

            if !inMathBlock && activeRawHTMLTag == nil && !inHTMLComment,
               let opened = parseOpeningFence(trimmed) {
                fenceChar = opened.char
                fenceLength = opened.length
                return true
            }

            if activeRawHTMLTag == nil && !inHTMLComment && trimmed == "$$" {
                inMathBlock.toggle()
                return true
            }

            if inMathBlock {
                return true
            }

            // Multi-line HTML comment tracking
            if inHTMLComment {
                if trimmed.contains("-->") {
                    inHTMLComment = false
                }
                return true
            }
            if trimmed.hasPrefix("<!--") && !trimmed.contains("-->") {
                inHTMLComment = true
                return true
            }

            // Multi-line raw-text HTML blocks (<pre>, <style>, <script>, <svg>, <textarea>, ...)
            if let activeRaw = activeRawHTMLTag {
                if line.range(of: "</\(activeRaw)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
                    activeRawHTMLTag = nil
                }
                return true
            }

            let delta = scanHTMLTagEvents(in: line)
            if let openedRaw = delta.openedUnclosedRawTag {
                activeRawHTMLTag = openedRaw
                return true
            }
            htmlContainerDepth = max(0, htmlContainerDepth + delta.containerDelta)

            return false
        }

        private func scanHTMLTagEvents(in line: String) -> (containerDelta: Int, openedUnclosedRawTag: String?) {
            guard let regex = MarkdownLinterEngine.htmlTagRegex, line.contains("<") else {
                return (0, nil)
            }
            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            var containerDelta = 0
            var rawStack: [String] = []

            for match in regex.matches(in: line, range: nsRange) {
                guard match.numberOfRanges >= 4,
                      let closeRange = Range(match.range(at: 1), in: line),
                      let nameRange = Range(match.range(at: 2), in: line),
                      let selfCloseRange = Range(match.range(at: 3), in: line) else { continue }

                let isClosing = !line[closeRange].isEmpty
                let isSelfClosing = !line[selfCloseRange].isEmpty
                let tag = line[nameRange].lowercased()

                if HTMLTagCatalog.voidTags.contains(tag) || (isSelfClosing && !isClosing) {
                    continue
                }

                if MarkdownLinterEngine.rawHTMLTags.contains(tag) {
                    if isClosing {
                        if let idx = rawStack.lastIndex(of: tag) {
                            rawStack.remove(at: idx)
                        }
                    } else {
                        rawStack.append(tag)
                    }
                    continue
                }

                if MarkdownLinterEngine.htmlContainerTags.contains(tag) {
                    containerDelta += isClosing ? -1 : 1
                }
            }

            return (containerDelta, rawStack.last)
        }

        private func parseOpeningFence(_ trimmed: String) -> (char: Character, length: Int)? {
            guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
            let count = trimmed.prefix(while: { $0 == first }).count
            guard count >= 3 else { return nil }
            if first == "`" && trimmed.dropFirst(count).contains("`") {
                return nil
            }
            return (first, count)
        }

        private func isClosingFence(_ trimmed: String, char: Character, minLength: Int) -> Bool {
            guard trimmed.first == char else { return false }
            let count = trimmed.prefix(while: { $0 == char }).count
            guard count >= minLength else { return false }
            return trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    // MARK: - Body Rules

    private static func trimTrailingWhitespace(in lines: [String], preserveTwoSpaceHardBreaks: Bool) -> [String] {
        var tracker = ZoneTracker()
        return lines.map { line in
            let wasInHTML = tracker.isInHTMLBlock
            if tracker.advance(line: line) {
                return line
            }
            let trailingSpaces = countTrailingSpaces(in: line)
            var trimmed = line
            while let last = trimmed.last, last == " " || last == "\t" {
                trimmed.removeLast()
            }
            let looksHTML = wasInHTML || tracker.isInHTMLBlock || trimmed.hasPrefix("<")
            if preserveTwoSpaceHardBreaks,
               !looksHTML,
               trailingSpaces >= 2,
               !trimmed.isEmpty,
               !trimmed.hasPrefix("#") {
                return trimmed + "  "
            }
            return trimmed
        }
    }

    private static func countTrailingSpaces(in line: String) -> Int {
        var count = 0
        for ch in line.reversed() {
            if ch == " " {
                count += 1
            } else {
                break
            }
        }
        return count
    }

    private static func normalizeBulletMarkers(in lines: [String]) -> [String] {
        var tracker = ZoneTracker()
        return lines.map { line in
            let wasHTML = tracker.isInHTMLBlock
            if tracker.advance(line: line) || wasHTML || tracker.isInHTMLBlock {
                return line
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("<") || isHorizontalRule(trimmed) {
                return line
            }
            let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
            let rest = String(line.dropFirst(indent.count))
            if (rest.hasPrefix("* ") || rest.hasPrefix("+ ")) && rest.count >= 2 {
                return indent + "- " + rest.dropFirst(2)
            }
            if (rest.hasPrefix("*\t") || rest.hasPrefix("+\t")) && rest.count >= 2 {
                return indent + "- " + rest.dropFirst(2)
            }
            return line
        }
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        return compact.allSatisfy({ $0 == "*" })
            || compact.allSatisfy({ $0 == "-" })
            || compact.allSatisfy({ $0 == "_" })
    }

    private static func normalizeHeadings(in lines: [String]) -> [String] {
        var tracker = ZoneTracker()
        var normalizedLines: [String] = []
        var isHeadingLine: [Bool] = []

        for line in lines {
            let wasHTML = tracker.isInHTMLBlock
            if tracker.advance(line: line) || wasHTML || tracker.isInHTMLBlock {
                normalizedLines.append(line)
                isHeadingLine.append(false)
                continue
            }

            if let fixed = normalizeSingleHeadingLine(line) {
                normalizedLines.append(fixed)
                isHeadingLine.append(true)
            } else {
                normalizedLines.append(line)
                isHeadingLine.append(false)
            }
        }

        var result: [String] = []
        var outputTracker = ZoneTracker()
        for idx in normalizedLines.indices {
            let line = normalizedLines[idx]
            let protected = outputTracker.advance(line: line)
            let isHeading = !protected && isHeadingLine[idx]

            if isHeading,
               let prev = result.last,
               !prev.trimmingCharacters(in: .whitespaces).isEmpty,
               !isStructuralContainerBoundary(prev) {
                result.append("")
            }

            result.append(line)

            if isHeading, idx + 1 < normalizedLines.count {
                let next = normalizedLines[idx + 1]
                let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
                if !nextTrimmed.isEmpty && !isStructuralContainerClosing(nextTrimmed) {
                    result.append("")
                }
            }
        }

        return result
    }

    private static func normalizeSingleHeadingLine(_ line: String) -> String? {
        let indent = String(line.prefix(while: { $0 == " " }))
        guard indent.count <= 3, !line.hasPrefix("\t") else { return nil }
        let rest = String(line.dropFirst(indent.count))
        guard rest.hasPrefix("#") else { return nil }
        let hashCount = rest.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashCount) else { return nil }
        let afterHashes = String(rest.dropFirst(hashCount))
        // Ignore pure `#tag` tokens (like `#flashcards` or `#project/ios`) that aren't headings
        if afterHashes.isEmpty {
            return nil
        }
        // Only treat `#word` as missing-space heading if there is NO space requirement ambiguity?
        // Actually in CommonMark `#tag` with hashCount == 1 could be a tag on its own line!
        // Only insert space for `##+Title` OR `#Title` when it has multiple words or is clearly a heading?
        // Wait: in Textra, `#tag` at start of line is very common (`#flashcards`), whereas `##Heading` is unambiguously a broken heading.
        // For `#word`, keep `#tag` safe if it's a single tag token without spaces!
        let hasSpaceAfterHashes = afterHashes.first == " " || afterHashes.first == "\t"
        if !hasSpaceAfterHashes {
            let isSingleTagToken = hashCount == 1 && !afterHashes.contains(" ") && !afterHashes.contains("\t")
            if isSingleTagToken {
                return nil
            }
        }

        var title = afterHashes.trimmingCharacters(in: .whitespaces)
        // Remove redundant closing ATX hashes (`## Title ##`)
        if title.hasSuffix("#") {
            let stripped = title.reversed().drop(while: { $0 == "#" })
            let candidate = String(stripped.reversed())
            if candidate.isEmpty || candidate.last == " " {
                title = candidate.trimmingCharacters(in: .whitespaces)
            }
        }
        // Collapse repeated spacing after hashes
        let hashes = String(repeating: "#", count: hashCount)
        return title.isEmpty ? "\(indent)\(hashes)" : "\(indent)\(hashes) \(title)"
    }

    private static func isStructuralContainerBoundary(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed == "---"
            || trimmed.hasPrefix(":::")
            || trimmed.hasPrefix("@tab")
            || trimmed.hasPrefix("<details")
            || trimmed.hasPrefix("<summary")
            || trimmed.hasPrefix("</summary")
    }

    private static func isStructuralContainerClosing(_ trimmed: String) -> Bool {
        trimmed == ":::"
            || trimmed.hasPrefix("@tab")
            || trimmed.hasPrefix("</details")
            || trimmed.hasPrefix("</summary")
    }

    // MARK: - Table Alignment

    private static func alignTables(in lines: [String]) -> [String] {
        var tracker = ZoneTracker()
        var protectedFlags = [Bool](repeating: false, count: lines.count)
        for idx in lines.indices {
            let wasHTML = tracker.isInHTMLBlock
            protectedFlags[idx] = tracker.advance(line: lines[idx]) || wasHTML || tracker.isInHTMLBlock
        }

        var result: [String] = []
        var idx = 0
        while idx < lines.count {
            if !protectedFlags[idx],
               idx + 1 < lines.count,
               !protectedFlags[idx + 1],
               lines[idx].contains("|"),
               let alignments = parseDelimiterRow(lines[idx + 1]) {
                let headerCells = splitTableRow(lines[idx])
                if headerCells.count == alignments.count && !alignments.isEmpty {
                    var bodyRows: [[String]] = []
                    var endIdx = idx + 2
                    while endIdx < lines.count, !protectedFlags[endIdx] {
                        let candidate = lines[endIdx]
                        let trimmed = candidate.trimmingCharacters(in: .whitespaces)
                        if trimmed.isEmpty || !candidate.contains("|") {
                            break
                        }
                        let rowCells = normalizedRowCells(splitTableRow(candidate), columnCount: alignments.count)
                        bodyRows.append(rowCells)
                        endIdx += 1
                    }

                    let formattedTable = formatTable(
                        headers: normalizedRowCells(headerCells, columnCount: alignments.count),
                        alignments: alignments,
                        rows: bodyRows
                    )
                    result.append(contentsOf: formattedTable)
                    idx = endIdx
                    continue
                }
            }

            result.append(lines[idx])
            idx += 1
        }

        return result
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") {
            trimmed.removeFirst()
        }
        if trimmed.hasSuffix("|") && !trimmed.hasSuffix("\\|") {
            trimmed.removeLast()
        }

        var cells: [String] = []
        var current = ""
        var escaped = false
        for ch in trimmed {
            if escaped {
                current.append(ch)
                escaped = false
            } else if ch == "\\" {
                current.append(ch)
                escaped = true
            } else if ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private static func parseDelimiterRow(_ line: String) -> [TableColumnAlignment]? {
        guard line.contains("|"), line.contains("-") else { return nil }
        let rawCells = splitTableRow(line)
        guard !rawCells.isEmpty else { return nil }

        var alignments: [TableColumnAlignment] = []
        for cell in rawCells {
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            let startsColon = trimmed.hasPrefix(":")
            let endsColon = trimmed.hasSuffix(":")
            let middleStart = startsColon ? trimmed.index(after: trimmed.startIndex) : trimmed.startIndex
            let middleEnd = endsColon ? trimmed.index(before: trimmed.endIndex) : trimmed.endIndex
            guard middleStart < middleEnd else { return nil }
            let dashes = trimmed[middleStart..<middleEnd]
            guard dashes.count >= 1, dashes.allSatisfy({ $0 == "-" }) else { return nil }

            switch (startsColon, endsColon) {
            case (true, true): alignments.append(.center)
            case (true, false): alignments.append(.left)
            case (false, true): alignments.append(.right)
            case (false, false): alignments.append(.none)
            }
        }
        return alignments
    }

    private static func normalizedRowCells(_ cells: [String], columnCount: Int) -> [String] {
        if cells.count == columnCount { return cells }
        if cells.count > columnCount { return Array(cells.prefix(columnCount)) }
        return cells + Array(repeating: "", count: columnCount - cells.count)
    }

    private static func formatTable(
        headers: [String],
        alignments: [TableColumnAlignment],
        rows: [[String]]
    ) -> [String] {
        var widths = headers.map { max(3, $0.count) }
        for row in rows {
            for col in 0..<alignments.count {
                widths[col] = max(widths[col], row[col].count)
            }
        }
        for col in 0..<alignments.count {
            let minDelimWidth: Int = switch alignments[col] {
            case .center: 5
            case .left, .right: 4
            case .none: 3
            }
            widths[col] = max(widths[col], minDelimWidth)
        }

        func formatRow(_ cells: [String]) -> String {
            let padded = zip(cells, widths).enumerated().map { col, pair -> String in
                let (text, width) = pair
                let pad = max(0, width - text.count)
                switch alignments[col] {
                case .right:
                    return String(repeating: " ", count: pad) + text
                case .center:
                    let leftPad = pad / 2
                    let rightPad = pad - leftPad
                    return String(repeating: " ", count: leftPad) + text + String(repeating: " ", count: rightPad)
                case .left, .none:
                    return text + String(repeating: " ", count: pad)
                }
            }
            return "| " + padded.joined(separator: " | ") + " |"
        }

        let delimiterCells = zip(alignments, widths).map { align, width -> String in
            switch align {
            case .left:
                return ":" + String(repeating: "-", count: max(2, width - 1))
            case .right:
                return String(repeating: "-", count: max(2, width - 1)) + ":"
            case .center:
                return ":" + String(repeating: "-", count: max(1, width - 2)) + ":"
            case .none:
                return String(repeating: "-", count: max(3, width))
            }
        }

        var output: [String] = []
        output.append(formatRow(headers))
        output.append("| " + delimiterCells.joined(separator: " | ") + " |")
        for row in rows {
            output.append(formatRow(row))
        }
        return output
    }

    // MARK: - Multi-Line HTML Block Indentation

    private static func formatHTMLBlocks(in lines: [String]) -> [String] {
        var tracker = ZoneTracker()
        var output: [String] = []
        var idx = 0

        while idx < lines.count {
            let line = lines[idx]
            let wasProtected = tracker.isProtected || tracker.isInHTMLBlock
            let advancedProtected = tracker.advance(line: line)
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Start formatting only at a top-level opening container HTML line that remains open past this line.
            if !wasProtected && !advancedProtected,
               trimmed.hasPrefix("<"),
               let tagStart = openingHTMLContainerTag(on: trimmed),
               let initialDelta = containerTagDelta(on: trimmed, tracking: htmlContainerTags),
               initialDelta > 0,
               !rawHTMLTags.contains(tagStart) {
                var depth = 0
                var cursor = idx
                var innerRawTag: String?
                var innerComment = false
                var formattedBlock: [String] = []

                while cursor < lines.count {
                    let current = lines[cursor]
                    let currentTrimmed = current.trimmingCharacters(in: .whitespaces)

                    if let raw = innerRawTag {
                        formattedBlock.append(current)
                        if current.range(of: "</\(raw)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
                            innerRawTag = nil
                        }
                        cursor += 1
                        continue
                    }

                    if innerComment {
                        formattedBlock.append(current)
                        if currentTrimmed.contains("-->") {
                            innerComment = false
                        }
                        cursor += 1
                        continue
                    }

                    if currentTrimmed.hasPrefix("<!--") && !currentTrimmed.contains("-->") {
                        formattedBlock.append(currentTrimmed.isEmpty ? "" : String(repeating: "  ", count: depth) + currentTrimmed)
                        innerComment = true
                        cursor += 1
                        continue
                    }

                    if currentTrimmed.isEmpty {
                        formattedBlock.append("")
                        cursor += 1
                        continue
                    }

                    let leadingCloses = leadingClosingTagCount(in: currentTrimmed)
                    let lineIndentLevel = max(0, depth - leadingCloses)
                    formattedBlock.append(String(repeating: "  ", count: lineIndentLevel) + currentTrimmed)

                    if let rawOpened = firstUnclosedRawHTMLTag(in: currentTrimmed) {
                        innerRawTag = rawOpened
                    }
                    let lineDelta = containerTagDelta(on: currentTrimmed, tracking: htmlContainerTags) ?? 0
                    depth += lineDelta

                    cursor += 1
                    if depth <= 0 {
                        break
                    }
                }

                // Reset outer tracker state to match block end.
                while idx + 1 < cursor {
                    idx += 1
                    _ = tracker.advance(line: lines[idx])
                }
                output.append(contentsOf: formattedBlock)
                idx = cursor
                continue
            }

            output.append(line)
            idx += 1
        }

        return output
    }

    private static func openingHTMLContainerTag(on trimmedLine: String) -> String? {
        guard let regex = htmlTagRegex else { return nil }
        let nsRange = NSRange(trimmedLine.startIndex..<trimmedLine.endIndex, in: trimmedLine)
        guard let match = regex.firstMatch(in: trimmedLine, range: nsRange),
              match.range(at: 0).location == 0,
              match.numberOfRanges >= 4,
              let closeRange = Range(match.range(at: 1), in: trimmedLine),
              let nameRange = Range(match.range(at: 2), in: trimmedLine),
              let selfCloseRange = Range(match.range(at: 3), in: trimmedLine) else {
            return nil
        }
        guard trimmedLine[closeRange].isEmpty && trimmedLine[selfCloseRange].isEmpty else { return nil }
        let tag = trimmedLine[nameRange].lowercased()
        return htmlContainerTags.contains(tag) ? tag : nil
    }

    private static func leadingClosingTagCount(in trimmedLine: String) -> Int {
        guard trimmedLine.hasPrefix("</"), let regex = htmlTagRegex else { return 0 }
        let nsRange = NSRange(trimmedLine.startIndex..<trimmedLine.endIndex, in: trimmedLine)
        guard let match = regex.firstMatch(in: trimmedLine, range: nsRange),
              match.range(at: 0).location == 0,
              match.numberOfRanges >= 3,
              let closeRange = Range(match.range(at: 1), in: trimmedLine),
              let nameRange = Range(match.range(at: 2), in: trimmedLine),
              !trimmedLine[closeRange].isEmpty else {
            return 0
        }
        let tag = trimmedLine[nameRange].lowercased()
        return htmlContainerTags.contains(tag) ? 1 : 0
    }

    private static func firstUnclosedRawHTMLTag(in line: String) -> String? {
        guard let regex = htmlTagRegex else { return nil }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        var stack: [String] = []
        for match in regex.matches(in: line, range: nsRange) {
            guard match.numberOfRanges >= 4,
                  let closeRange = Range(match.range(at: 1), in: line),
                  let nameRange = Range(match.range(at: 2), in: line),
                  let selfCloseRange = Range(match.range(at: 3), in: line) else { continue }
            let isClosing = !line[closeRange].isEmpty
            let isSelfClosing = !line[selfCloseRange].isEmpty
            let tag = line[nameRange].lowercased()
            guard rawHTMLTags.contains(tag) else { continue }
            if isSelfClosing && !isClosing { continue }
            if isClosing {
                if let idx = stack.lastIndex(of: tag) { stack.remove(at: idx) }
            } else {
                stack.append(tag)
            }
        }
        return stack.last
    }

    private static func containerTagDelta(on line: String, tracking containerTags: Set<String>) -> Int? {
        guard let regex = htmlTagRegex else { return nil }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        var delta = 0
        for match in regex.matches(in: line, range: nsRange) {
            guard match.numberOfRanges >= 4,
                  let closeRange = Range(match.range(at: 1), in: line),
                  let nameRange = Range(match.range(at: 2), in: line),
                  let selfCloseRange = Range(match.range(at: 3), in: line) else { continue }
            let isClosing = !line[closeRange].isEmpty
            let isSelfClosing = !line[selfCloseRange].isEmpty
            let tag = line[nameRange].lowercased()
            if HTMLTagCatalog.voidTags.contains(tag) || (isSelfClosing && !isClosing) { continue }
            if containerTags.contains(tag) {
                delta += isClosing ? -1 : 1
            }
        }
        return delta
    }

    // MARK: - Blank Lines & EOF

    private static func collapseBlankLines(in lines: [String]) -> [String] {
        var tracker = ZoneTracker()
        var result: [String] = []
        var blankRun = 0

        for line in lines {
            if tracker.advance(line: line) {
                blankRun = 0
                result.append(line)
                continue
            }

            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                blankRun += 1
                if blankRun <= 1 {
                    result.append("")
                }
            } else {
                blankRun = 0
                result.append(line)
            }
        }

        // Remove leading blank lines right at the start of body/document (or right after frontmatter)
        // Wait: preserve at most 1 blank line after frontmatter? Actually removing leading blanks at top of body keeps notes clean.
        while result.first?.isEmpty == true {
            result.removeFirst()
        }
        while result.last?.isEmpty == true {
            result.removeLast()
        }
        return result
    }

    private static func normalizeTrailingNewline(_ text: String) -> String {
        var trimmed = text
        while trimmed.hasSuffix("\n") {
            trimmed.removeLast()
        }
        guard !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ""
        }
        return trimmed + "\n"
    }
}
