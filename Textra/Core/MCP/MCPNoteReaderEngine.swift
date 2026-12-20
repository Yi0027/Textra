//
//  MCPNoteReaderEngine.swift
//  Textra
//
//  Platform-independent Markdown outline, depth-aware section reader,
//  line-range slicer, ^block-id extractor, and literal/regex vault grep engine.
//

import Foundation

/// Pure-Swift, concurrency-safe engine for targeted reading of large notes and vault-wide grep.
public nonisolated enum MCPNoteReaderEngine {

    public struct HeadingOutlineEntry: Equatable, Sendable {
        public let level: Int
        public let title: String
        public let lineNumber: Int
        public let endLine: Int
        public let lineCount: Int
        public let childCount: Int
    }

    public struct OutlineResult: Equatable, Sendable {
        public let totalLines: Int
        public let totalChars: Int
        public let headings: [HeadingOutlineEntry]
    }

    public struct OmittedSectionSummary: Equatable, Sendable {
        public let level: Int
        public let title: String
        public let startLine: Int
        public let endLine: Int
        public let lineCount: Int
    }

    public struct SectionResult: Equatable, Sendable {
        public let headingLevel: Int
        public let headingTitle: String
        public let startLine: Int
        public let endLine: Int
        public let totalLinesInNote: Int
        public let content: String
        public let omittedSections: [OmittedSectionSummary]
    }

    public struct LineRangeResult: Equatable, Sendable {
        public let startLine: Int
        public let endLine: Int
        public let totalLines: Int
        public let truncated: Bool
        public let content: String
    }

    public struct BlockExtractResult: Equatable, Sendable {
        public let blockID: String
        public let startLine: Int
        public let endLine: Int
        public let totalLines: Int
        public let content: String
    }

    public struct GrepMatch: Equatable, Sendable {
        public let relativePath: String
        public let lineNumber: Int
        public let lineText: String
        public let contextBefore: [String]
        public let contextAfter: [String]
    }

    public enum ReaderError: LocalizedError, Sendable {
        case headingNotFound(String)
        case blockNotFound(String)
        case invalidLineRange(String)
        case invalidRegex(String)

        public var errorDescription: String? {
            switch self {
            case .headingNotFound(let msg): return msg
            case .blockNotFound(let msg): return msg
            case .invalidLineRange(let msg): return msg
            case .invalidRegex(let msg): return msg
            }
        }
    }

    // MARK: - Line Splitting & Heading Index

    public static func splitNormalizedLines(_ rawText: String) -> [String] {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    /// Scans headings across `lines`, skipping YAML frontmatter and fenced code blocks.
    private static func scanHeadings(in lines: [String]) -> [HeadingOutlineEntry] {
        guard !lines.isEmpty else { return [] }

        var index = 0
        // Skip leading YAML frontmatter if present on line 0.
        if lines[0].trimmingCharacters(in: .whitespaces) == "---" {
            var closingIndex: Int?
            var searchIdx = 1
            while searchIdx < lines.count {
                let trimmed = lines[searchIdx].trimmingCharacters(in: .whitespaces)
                if trimmed == "---" || trimmed == "..." {
                    closingIndex = searchIdx
                    break
                }
                searchIdx += 1
            }
            if let closingIndex {
                index = closingIndex + 1
            }
        }

        struct RawHeading {
            let level: Int
            let title: String
            let lineNumber: Int
        }

        var rawHeadings: [RawHeading] = []
        var activeFenceChar: Character?
        var activeFenceCount = 0
        var activeRawHTMLTag: String?

        while index < lines.count {
            let line = lines[index]
            let trimmedLeading = line.drop(while: { $0 == " " || $0 == "\t" })

            if activeRawHTMLTag == nil, let fence = parseFencePrefix(trimmedLeading) {
                if let currentChar = activeFenceChar {
                    if fence.char == currentChar && fence.count >= activeFenceCount && fence.trailingIsBlank {
                        activeFenceChar = nil
                        activeFenceCount = 0
                    }
                } else {
                    activeFenceChar = fence.char
                    activeFenceCount = fence.count
                }
                index += 1
                continue
            }

            if activeFenceChar == nil {
                if let rawTag = activeRawHTMLTag {
                    if line.range(of: "</\(rawTag)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
                        activeRawHTMLTag = nil
                    }
                    index += 1
                    continue
                }
                if let openedRaw = ["script", "style", "pre", "svg"].first(where: { tag in
                    line.range(of: "<\(tag)\\b", options: [.regularExpression, .caseInsensitive]) != nil
                        && line.range(of: "</\(tag)\\b", options: [.regularExpression, .caseInsensitive]) == nil
                }) {
                    activeRawHTMLTag = openedRaw
                    index += 1
                    continue
                }

                if let parsed = parseATXHeading(line) ?? parseHTMLHeading(line) {
                    rawHeadings.append(
                        RawHeading(level: parsed.level, title: parsed.title, lineNumber: index + 1)
                    )
                }
            }
            index += 1
        }

        let totalLines = lines.count
        var result: [HeadingOutlineEntry] = []
        result.reserveCapacity(rawHeadings.count)

        for i in rawHeadings.indices {
            let current = rawHeadings[i]
            var endLine = totalLines
            var childCount = 0
            for j in (i + 1)..<rawHeadings.count {
                if rawHeadings[j].level <= current.level {
                    endLine = rawHeadings[j].lineNumber - 1
                    break
                }
                childCount += 1
            }
            let safeEnd = max(current.lineNumber, endLine)
            result.append(
                HeadingOutlineEntry(
                    level: current.level,
                    title: current.title,
                    lineNumber: current.lineNumber,
                    endLine: safeEnd,
                    lineCount: safeEnd - current.lineNumber + 1,
                    childCount: childCount
                )
            )
        }
        return result
    }

    private static func parseFencePrefix(_ trimmed: Substring) -> (char: Character, count: Int, trailingIsBlank: Bool)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        var count = 0
        var cursor = trimmed.startIndex
        while cursor < trimmed.endIndex && trimmed[cursor] == first {
            count += 1
            cursor = trimmed.index(after: cursor)
        }
        guard count >= 3 else { return nil }
        let rest = trimmed[cursor...]
        let trailingIsBlank = rest.trimmingCharacters(in: .whitespaces).isEmpty
        return (first, count, trailingIsBlank)
    }

    private static func parseATXHeading(_ line: String) -> (level: Int, title: String)? {
        // ATX headings allow up to 3 leading spaces.
        var spaceCount = 0
        var cursor = line.startIndex
        while cursor < line.endIndex && line[cursor] == " " && spaceCount < 3 {
            spaceCount += 1
            cursor = line.index(after: cursor)
        }
        var level = 0
        while cursor < line.endIndex && line[cursor] == "#" && level <= 6 {
            level += 1
            cursor = line.index(after: cursor)
        }
        guard (1...6).contains(level),
              cursor < line.endIndex,
              line[cursor] == " " || line[cursor] == "\t" else {
            return nil
        }
        var title = String(line[cursor...]).trimmingCharacters(in: .whitespaces)
        // Strip optional trailing closing `#` sequence preceded by whitespace.
        if title.hasSuffix("#") {
            let trimmedBack = title.reversed().drop(while: { $0 == "#" })
            if let lastBeforeHashes = trimmedBack.first, lastBeforeHashes == " " || lastBeforeHashes == "\t" {
                title = String(trimmedBack.reversed()).trimmingCharacters(in: .whitespaces)
            }
        }
        guard !title.isEmpty else { return nil }
        return (level, title)
    }

    private static let htmlHeadingRegex = try? NSRegularExpression(
        pattern: #"(?is)<h([1-6])\b[^>]*>(.*?)</h\1>"#
    )

    private static func parseHTMLHeading(_ line: String) -> (level: Int, title: String)? {
        guard let regex = htmlHeadingRegex else { return nil }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: nsRange),
              match.numberOfRanges >= 3,
              let levelRange = Range(match.range(at: 1), in: line),
              let innerRange = Range(match.range(at: 2), in: line),
              let level = Int(line[levelRange]) else {
            return nil
        }
        var inner = String(line[innerRange])
        if let tagStrip = try? NSRegularExpression(pattern: #"<[^>]+>"#) {
            inner = tagStrip.stringByReplacingMatches(
                in: inner,
                range: NSRange(inner.startIndex..<inner.endIndex, in: inner),
                withTemplate: ""
            )
        }
        let title = HTMLDocumentParser.decodeEntities(inner)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return (level, title)
    }

    // MARK: - Outline & Section Extraction

    public static func extractOutline(from rawText: String, maxDepth: Int? = nil) -> OutlineResult {
        let lines = splitNormalizedLines(rawText)
        let allHeadings = scanHeadings(in: lines)
        let filtered: [HeadingOutlineEntry]
        if let maxDepth {
            let clamped = max(1, min(6, maxDepth))
            filtered = allHeadings.filter { $0.level <= clamped }
        } else {
            filtered = allHeadings
        }
        return OutlineResult(
            totalLines: lines.count,
            totalChars: rawText.count,
            headings: filtered
        )
    }

    public static func extractSection(
        from rawText: String,
        heading: String? = nil,
        headingLine: Int? = nil,
        subheadingDepth: Int? = nil
    ) throws -> SectionResult {
        let lines = splitNormalizedLines(rawText)
        let headings = scanHeadings(in: lines)

        let target: HeadingOutlineEntry
        if let headingLine {
            guard let matched = headings.first(where: { $0.lineNumber == headingLine }) else {
                throw ReaderError.headingNotFound("No Markdown heading found at line \(headingLine).")
            }
            target = matched
        } else if let heading {
            target = try resolveHeading(heading, in: headings)
        } else {
            throw ReaderError.headingNotFound("Provide either 'heading' or 'heading_line'.")
        }

        if subheadingDepth == nil {
            let slice = lines[(target.lineNumber - 1)...(target.endLine - 1)]
            return SectionResult(
                headingLevel: target.level,
                headingTitle: target.title,
                startLine: target.lineNumber,
                endLine: target.endLine,
                totalLinesInNote: lines.count,
                content: slice.joined(separator: "\n"),
                omittedSections: []
            )
        }

        let depth = max(0, subheadingDepth ?? 0)
        let maxIncludedLevel = min(6, target.level + depth)
        let headingsByLine = Dictionary(headings.map { ($0.lineNumber, $0) }, uniquingKeysWith: { first, _ in first })

        var outputLines: [String] = []
        var omitted: [OmittedSectionSummary] = []
        var currentLine = target.lineNumber

        while currentLine <= target.endLine {
            if currentLine > target.lineNumber,
               let child = headingsByLine[currentLine],
               child.level > maxIncludedLevel {
                omitted.append(
                    OmittedSectionSummary(
                        level: child.level,
                        title: child.title,
                        startLine: child.lineNumber,
                        endLine: child.endLine,
                        lineCount: child.lineCount
                    )
                )
                let hashes = String(repeating: "#", count: child.level)
                outputLines.append(
                    "<!-- [Omitted section: \(hashes) \(child.title) (L\(child.lineNumber)-L\(child.endLine), \(child.lineCount) lines)] -->"
                )
                currentLine = child.endLine + 1
            } else {
                outputLines.append(lines[currentLine - 1])
                currentLine += 1
            }
        }

        return SectionResult(
            headingLevel: target.level,
            headingTitle: target.title,
            startLine: target.lineNumber,
            endLine: target.endLine,
            totalLinesInNote: lines.count,
            content: outputLines.joined(separator: "\n"),
            omittedSections: omitted
        )
    }

    private static func resolveHeading(
        _ query: String,
        in headings: [HeadingOutlineEntry]
    ) throws -> HeadingOutlineEntry {
        let strippedQuery = stripLeadingHashes(query)
        guard !strippedQuery.isEmpty else {
            throw ReaderError.headingNotFound("Heading query must not be empty.")
        }

        // Support hierarchical "Parent > Child" queries to disambiguate identically named subheadings.
        if strippedQuery.contains(">") {
            let segments = strippedQuery
                .split(separator: ">")
                .map { stripLeadingHashes(String($0)) }
                .filter { !$0.isEmpty }
            if !segments.isEmpty {
                var searchRange = 1...Int.max
                var currentMatch: HeadingOutlineEntry?
                for segment in segments {
                    guard let found = headings.first(where: {
                        searchRange.contains($0.lineNumber)
                            && $0.title.caseInsensitiveCompare(segment) == .orderedSame
                    }) else {
                        currentMatch = nil
                        break
                    }
                    currentMatch = found
                    searchRange = found.lineNumber...found.endLine
                }
                if let currentMatch {
                    return currentMatch
                }
            }
        }

        if let exact = headings.first(where: { $0.title.caseInsensitiveCompare(strippedQuery) == .orderedSame }) {
            return exact
        }

        let sample = headings.prefix(12).map { "L\($0.lineNumber): \(String(repeating: "#", count: $0.level)) \($0.title)" }
        let hint = sample.isEmpty ? "The note contains no headings." : "Available headings: \(sample.joined(separator: "; "))"
        throw ReaderError.headingNotFound("Heading '\(strippedQuery)' was not found. \(hint)")
    }

    private static func stripLeadingHashes(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasPrefix("#") {
            trimmed.removeFirst()
        }
        return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Line Range & Block Extraction

    public static func extractLineRange(
        from rawText: String,
        startLine: Int,
        endLine: Int? = nil,
        maxLines: Int = 500
    ) throws -> LineRangeResult {
        let lines = splitNormalizedLines(rawText)
        let total = lines.count
        guard startLine >= 1 else {
            throw ReaderError.invalidLineRange("'start_line' must be >= 1.")
        }
        guard startLine <= total else {
            throw ReaderError.invalidLineRange("'start_line' (\(startLine)) exceeds total lines in note (\(total)).")
        }

        let effectiveCap = max(1, min(1000, maxLines))
        let requestedEnd = endLine ?? min(total, startLine + effectiveCap - 1)
        guard requestedEnd >= startLine else {
            throw ReaderError.invalidLineRange("'end_line' (\(requestedEnd)) must be >= 'start_line' (\(startLine)).")
        }

        let clampedRequestedEnd = min(total, requestedEnd)
        let actualEnd = min(clampedRequestedEnd, startLine + effectiveCap - 1)
        let truncated = actualEnd < clampedRequestedEnd
        let content = lines[(startLine - 1)...(actualEnd - 1)].joined(separator: "\n")

        return LineRangeResult(
            startLine: startLine,
            endLine: actualEnd,
            totalLines: total,
            truncated: truncated,
            content: content
        )
    }

    public static func extractBlock(from rawText: String, blockID: String) throws -> BlockExtractResult {
        let total = splitNormalizedLines(rawText).count
        guard let resolved = BlockEmbedResolver.extractBlock(blockID: blockID, from: rawText) else {
            throw ReaderError.blockNotFound("Block '^\(blockID)' was not found in note.")
        }
        return BlockExtractResult(
            blockID: resolved.blockID,
            startLine: resolved.fullLineRange.lowerBound + 1,
            endLine: resolved.fullLineRange.upperBound + 1,
            totalLines: total,
            content: resolved.cleanBlockMarkdown
        )
    }

    // MARK: - Vault Grep

    public static func compileRegex(pattern: String, caseSensitive: Bool) throws -> NSRegularExpression {
        let options: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
        do {
            return try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            throw ReaderError.invalidRegex("Invalid regular expression '\(pattern)': \(error.localizedDescription)")
        }
    }

    public static func grepLines(
        in rawText: String,
        relativePath: String,
        pattern: String,
        regex: NSRegularExpression?,
        caseSensitive: Bool,
        contextLines: Int,
        maxMatches: Int
    ) -> [GrepMatch] {
        guard !pattern.isEmpty, maxMatches > 0 else { return [] }
        let lines = splitNormalizedLines(rawText)
        let clampedContext = max(0, min(5, contextLines))
        let compareOptions: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]

        var matches: [GrepMatch] = []
        for idx in lines.indices {
            let line = lines[idx]
            let isHit: Bool
            if let regex {
                let range = NSRange(line.startIndex..., in: line)
                isHit = regex.firstMatch(in: line, options: [], range: range) != nil
            } else {
                isHit = line.range(of: pattern, options: compareOptions) != nil
            }

            guard isHit else { continue }

            let beforeStart = max(0, idx - clampedContext)
            let contextBefore = beforeStart < idx ? Array(lines[beforeStart..<idx]) : []
            let afterEnd = min(lines.count - 1, idx + clampedContext)
            let contextAfter = idx < afterEnd ? Array(lines[(idx + 1)...afterEnd]) : []

            matches.append(
                GrepMatch(
                    relativePath: relativePath,
                    lineNumber: idx + 1,
                    lineText: line,
                    contextBefore: contextBefore,
                    contextAfter: contextAfter
                )
            )
            if matches.count >= maxMatches {
                break
            }
        }
        return matches
    }
}
