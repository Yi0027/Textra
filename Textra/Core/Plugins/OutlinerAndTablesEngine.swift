import Foundation

// MARK: - Outliner Engine

/// A single bullet/task node in a hierarchical Markdown outline.
public nonisolated struct OutlineItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var indentLevel: Int
    public var text: String
    public var isTask: Bool
    public var isCompleted: Bool

    public init(
        id: UUID = UUID(),
        indentLevel: Int = 0,
        text: String,
        isTask: Bool = false,
        isCompleted: Bool = false
    ) {
        self.id = id
        self.indentLevel = max(0, indentLevel)
        self.text = text
        self.isTask = isTask
        self.isCompleted = isCompleted
    }
}

/// Scoped editable Markdown or HTML list block extracted from a note by line range.
public nonisolated struct EditableMarkdownList: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var items: [OutlineItem]
    public var startLine: Int
    public var endLine: Int
    public var outputFormat: OutlinerTablesOutputFormat
    public var isOrderedHTML: Bool

    public init(
        id: UUID = UUID(),
        items: [OutlineItem],
        startLine: Int,
        endLine: Int,
        outputFormat: OutlinerTablesOutputFormat = .markdown,
        isOrderedHTML: Bool = false
    ) {
        self.id = id
        self.items = items
        self.startLine = startLine
        self.endLine = endLine
        self.outputFormat = outputFormat
        self.isOrderedHTML = isOrderedHTML
    }
}

/// Hierarchical outliner parser, serializer, and subtree manipulation engine.
public nonisolated enum OutlinerEngine {
    /// Parses Markdown lines into flat `OutlineItem` nodes preserving indentation depth.
    public static func parse(_ markdown: String) -> [OutlineItem] {
        let (_, body) = splitFrontmatter(markdown) ?? (nil, markdown)
        let lines = body.components(separatedBy: .newlines)
        var items: [OutlineItem] = []

        for rawLine in lines {
            if rawLine.trimmingCharacters(in: .whitespaces).isEmpty { continue }

            var spaces = 0
            var index = rawLine.startIndex
            while index < rawLine.endIndex {
                let ch = rawLine[index]
                if ch == " " {
                    spaces += 1
                    index = rawLine.index(after: index)
                } else if ch == "\t" {
                    spaces += 2
                    index = rawLine.index(after: index)
                } else {
                    break
                }
            }

            let indent = spaces / 2
            let remainder = String(rawLine[index...])

            if remainder.hasPrefix("- [ ] ") || remainder.hasPrefix("* [ ] ") {
                let text = String(remainder.dropFirst(6))
                items.append(OutlineItem(indentLevel: indent, text: text, isTask: true, isCompleted: false))
            } else if remainder.hasPrefix("- [x] ") || remainder.hasPrefix("- [X] ")
                || remainder.hasPrefix("* [x] ") || remainder.hasPrefix("* [X] ")
            {
                let text = String(remainder.dropFirst(6))
                items.append(OutlineItem(indentLevel: indent, text: text, isTask: true, isCompleted: true))
            } else if remainder.hasPrefix("- ") || remainder.hasPrefix("* ") || remainder.hasPrefix("+ ") {
                let text = String(remainder.dropFirst(2))
                items.append(OutlineItem(indentLevel: indent, text: text, isTask: false, isCompleted: false))
            } else {
                // Keep non-bullet lines as root outline bullets when editing in Outliner mode.
                items.append(OutlineItem(indentLevel: indent, text: remainder.trimmingCharacters(in: .whitespaces)))
            }
        }

        if items.isEmpty {
            items.append(OutlineItem(indentLevel: 0, text: ""))
        }
        return items
    }

    /// Serializes outline items back to Markdown bullets, preserving any YAML frontmatter from `originalMarkdown`.
    public static func serialize(_ items: [OutlineItem], preservingFrontmatterFrom originalMarkdown: String? = nil) -> String {
        let lines = items.map { item -> String in
            let indent = String(repeating: "  ", count: max(0, item.indentLevel))
            if item.isTask {
                let mark = item.isCompleted ? "[x]" : "[ ]"
                return "\(indent)- \(mark) \(item.text)"
            }
            return "\(indent)- \(item.text)"
        }
        let body = lines.joined(separator: "\n") + "\n"
        if let orig = originalMarkdown, let (fm, _) = splitFrontmatter(orig) {
            return "---\n\(fm.trimmingCharacters(in: .newlines))\n---\n\n" + body
        }
        return body
    }

    /// Returns the closed index range covering the item at `index` and all of its contiguous descendants.
    public static func subtreeRange(forIndex index: Int, in items: [OutlineItem]) -> ClosedRange<Int>? {
        guard items.indices.contains(index) else { return nil }
        let rootLevel = items[index].indentLevel
        var end = index
        var cursor = index + 1
        while cursor < items.count && items[cursor].indentLevel > rootLevel {
            end = cursor
            cursor += 1
        }
        return index...end
    }

    /// Indents the subtree rooted at `index` by 1 level if a preceding sibling/parent allows nesting.
    @discardableResult
    public static func indentItem(at index: Int, in items: inout [OutlineItem]) -> Bool {
        guard index > 0,
              let range = subtreeRange(forIndex: index, in: items),
              items[index].indentLevel <= items[index - 1].indentLevel
        else { return false }

        for idx in range {
            items[idx].indentLevel += 1
        }
        return true
    }

    /// Outdents the subtree rooted at `index` by 1 level when `indentLevel > 0`.
    @discardableResult
    public static func outdentItem(at index: Int, in items: inout [OutlineItem]) -> Bool {
        guard let range = subtreeRange(forIndex: index, in: items),
              items[index].indentLevel > 0
        else { return false }

        for idx in range {
            items[idx].indentLevel = max(0, items[idx].indentLevel - 1)
        }
        return true
    }

    /// Moves a subtree up (`direction < 0`) or down (`direction > 0`) past an adjacent sibling subtree of the same level.
    @discardableResult
    public static func moveSubtree(at index: Int, direction: Int, in items: inout [OutlineItem]) -> Int? {
        guard let range = subtreeRange(forIndex: index, in: items) else { return nil }
        let targetLevel = items[index].indentLevel

        if direction < 0 {
            guard index > 0 else { return nil }
            // Find the start of the preceding sibling/block at <= targetLevel.
            var prevStart = index - 1
            while prevStart > 0 && items[prevStart].indentLevel > targetLevel {
                prevStart -= 1
            }
            guard items[prevStart].indentLevel == targetLevel else { return nil }

            let movingSlice = Array(items[range])
            items.removeSubrange(range)
            items.insert(contentsOf: movingSlice, at: prevStart)
            return prevStart
        } else if direction > 0 {
            let nextStart = range.upperBound + 1
            guard nextStart < items.count,
                  items[nextStart].indentLevel == targetLevel,
                  let nextRange = subtreeRange(forIndex: nextStart, in: items)
            else { return nil }

            let nextSlice = Array(items[nextRange])
            let movingCount = range.count
            items.removeSubrange(nextRange)
            items.insert(contentsOf: nextSlice, at: range.lowerBound)
            return range.lowerBound + nextSlice.count + (movingCount - movingCount)
        }
        return nil
    }

    /// Inserts a new sibling item right after the subtree of `index` and returns its new index.
    public static func addSibling(after index: Int, text: String = "", in items: inout [OutlineItem]) -> Int {
        guard items.indices.contains(index),
              let range = subtreeRange(forIndex: index, in: items)
        else {
            items.append(OutlineItem(indentLevel: 0, text: text))
            return items.count - 1
        }
        let level = items[index].indentLevel
        let insertAt = range.upperBound + 1
        items.insert(OutlineItem(indentLevel: level, text: text, isTask: items[index].isTask), at: insertAt)
        return insertAt
    }

    /// Inserts a new child item immediately beneath `index` and returns its new index.
    public static func addChild(under index: Int, text: String = "", in items: inout [OutlineItem]) -> Int {
        guard items.indices.contains(index) else {
            items.append(OutlineItem(indentLevel: 0, text: text))
            return items.count - 1
        }
        let childLevel = items[index].indentLevel + 1
        let insertAt = index + 1
        items.insert(OutlineItem(indentLevel: childLevel, text: text, isTask: items[index].isTask), at: insertAt)
        return insertAt
    }

    /// Toggles task checkbox state on an item.
    public static func toggleTask(at index: Int, in items: inout [OutlineItem]) {
        guard items.indices.contains(index) else { return }
        if !items[index].isTask {
            items[index].isTask = true
            items[index].isCompleted = false
        } else {
            items[index].isCompleted.toggle()
        }
    }

    /// Converts a plain bullet to a task checkbox or removes the checkbox back to a plain bullet.
    public static func toggleTaskMode(at index: Int, in items: inout [OutlineItem]) {
        guard items.indices.contains(index) else { return }
        if items[index].isTask {
            items[index].isTask = false
            items[index].isCompleted = false
        } else {
            items[index].isTask = true
            items[index].isCompleted = false
        }
    }

    /// Returns `true` when `line` is a Markdown bullet, task, or ordered list item.
    public static func isListLine(_ line: String) -> Bool {
        parseListLine(line) != nil
    }

    /// Extracts all contiguous Markdown and HTML (`<ul>`/`<ol>`) list blocks in `markdown`, skipping frontmatter and code fences.
    public static func extractLists(from markdown: String) -> [EditableMarkdownList] {
        let lines = markdown.components(separatedBy: .newlines)
        guard !lines.isEmpty else { return [] }

        var lists: [EditableMarkdownList] = []
        var idx = 0
        var inFrontmatter = false
        var inCodeFence = false

        if lines[0].trimmingCharacters(in: .whitespaces) == "---" {
            inFrontmatter = true
            idx = 1
        }

        var currentItems: [OutlineItem] = []
        var currentStart: Int?

        func flushCurrent(endLine: Int) {
            if let start = currentStart, !currentItems.isEmpty {
                lists.append(EditableMarkdownList(items: currentItems, startLine: start, endLine: endLine))
            }
            currentItems.removeAll()
            currentStart = nil
        }

        while idx < lines.count {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if inFrontmatter {
                if trimmed == "---" || trimmed == "..." {
                    inFrontmatter = false
                }
                idx += 1
                continue
            }

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushCurrent(endLine: idx - 1)
                inCodeFence.toggle()
                idx += 1
                continue
            }

            if inCodeFence {
                idx += 1
                continue
            }

            // Detect top-level HTML <ul> or <ol> list block
            let lowerTrimmed = trimmed.lowercased()
            if currentStart == nil && (lowerTrimmed.hasPrefix("<ul") || lowerTrimmed.hasPrefix("<ol")) {
                let tagName = lowerTrimmed.hasPrefix("<ol") ? "ol" : "ul"
                let boundaryCharIdx = trimmed.index(trimmed.startIndex, offsetBy: 3)
                let validStart = boundaryCharIdx >= trimmed.endIndex || trimmed[boundaryCharIdx] == ">" || trimmed[boundaryCharIdx].isWhitespace
                if validStart {
                    var depth = 0
                    var cursor = idx
                    var collected: [String] = []
                    while cursor < lines.count {
                        let candidate = lines[cursor]
                        collected.append(candidate)
                        depth += htmlListTagDelta(in: candidate)
                        if depth <= 0 {
                            break
                        }
                        cursor += 1
                    }
                    let htmlSnippet = collected.joined(separator: "\n")
                    let parsedItems = parseHTMLListBlock(htmlSnippet)
                    if !parsedItems.isEmpty {
                        lists.append(EditableMarkdownList(
                            items: parsedItems,
                            startLine: idx,
                            endLine: min(cursor, lines.count - 1),
                            outputFormat: .html,
                            isOrderedHTML: tagName == "ol"
                        ))
                        idx = min(cursor + 1, lines.count)
                        continue
                    }
                }
            }

            if let item = parseListLine(line) {
                if currentStart == nil {
                    currentStart = idx
                }
                currentItems.append(item)
            } else {
                flushCurrent(endLine: idx - 1)
            }

            idx += 1
        }

        flushCurrent(endLine: lines.count - 1)
        return lists
    }

    private static func htmlListTagDelta(in line: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)<(/?)(ul|ol)\b[^>]*>"#) else { return 0 }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        var delta = 0
        for match in regex.matches(in: line, range: nsRange) {
            guard match.numberOfRanges >= 2, let slashRange = Range(match.range(at: 1), in: line) else { continue }
            delta += line[slashRange].isEmpty ? 1 : -1
        }
        return delta
    }

    private static func parseHTMLListBlock(_ html: String) -> [OutlineItem] {
        let nodes = HTMLDocumentParser.parseFragment(html)
        var items: [OutlineItem] = []

        func walkListElement(_ listNode: HTMLTagNode, depth: Int) {
            for child in listNode.children {
                guard case .element(let li) = child, li.tag == "li" else { continue }
                var inlineParts: [String] = []
                var nestedLists: [HTMLTagNode] = []
                var isTask = false
                var isCompleted = false

                for liChild in li.children {
                    switch liChild {
                    case .comment:
                        continue
                    case .text(let s):
                        inlineParts.append(s)
                    case .element(let el):
                        if el.tag == "ul" || el.tag == "ol" {
                            nestedLists.append(el)
                        } else if el.tag == "input" && el.attribute("type")?.lowercased() == "checkbox" {
                            isTask = true
                            let checkedVal = el.attribute("checked")?.lowercased()
                            isCompleted = el.attribute("checked") != nil && checkedVal != "false"
                        } else {
                            inlineParts.append(el.plainText)
                        }
                    }
                }

                let text = inlineParts.joined()
                    .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                items.append(OutlineItem(indentLevel: depth, text: text, isTask: isTask, isCompleted: isCompleted))

                for nested in nestedLists {
                    walkListElement(nested, depth: depth + 1)
                }
            }
        }

        for node in nodes {
            if case .element(let el) = node, el.tag == "ul" || el.tag == "ol" {
                walkListElement(el, depth: 0)
            }
        }
        return items
    }

    /// Serializes outline items as nested HTML `<ul>` / `<ol>` markup.
    public static func serializeHTML(_ items: [OutlineItem], ordered: Bool = false) -> String {
        let safeItems = items.isEmpty ? [OutlineItem(indentLevel: 0, text: "")] : items
        let rootTag = ordered ? "ol" : "ul"
        let minLevel = safeItems.map(\.indentLevel).min() ?? 0
        var lines: [String] = ["<\(rootTag)>"]

        func emitItem(_ item: OutlineItem, indent: String) -> String {
            let escaped = HTMLDocumentParser.escapeHTML(item.text)
            if item.isTask {
                let checkedAttr = item.isCompleted ? " checked" : ""
                return "\(indent)<li><input type=\"checkbox\"\(checkedAttr)> \(escaped)"
            }
            return "\(indent)<li>\(escaped)"
        }

        var openLevels: [Int] = [0]
        var hasOpenLIAtDepth: [Bool] = [false]

        for item in safeItems {
            let level = max(0, item.indentLevel - minLevel)

            while openLevels.count - 1 > level {
                if hasOpenLIAtDepth.last == true {
                    lines[lines.count - 1] += "</li>"
                }
                hasOpenLIAtDepth.removeLast()
                openLevels.removeLast()
                let closeIndent = String(repeating: "  ", count: openLevels.count)
                lines.append("\(closeIndent)</\(rootTag)>")
                if hasOpenLIAtDepth.last == true {
                    lines.append("\(closeIndent)</li>")
                    hasOpenLIAtDepth[hasOpenLIAtDepth.count - 1] = false
                }
            }

            if openLevels.count - 1 == level {
                if hasOpenLIAtDepth.last == true {
                    lines[lines.count - 1] += "</li>"
                    hasOpenLIAtDepth[hasOpenLIAtDepth.count - 1] = false
                }
            } else {
                while openLevels.count - 1 < level {
                    if hasOpenLIAtDepth.last != true {
                        let parentIndent = String(repeating: "  ", count: openLevels.count)
                        lines.append("\(parentIndent)<li>")
                        hasOpenLIAtDepth[hasOpenLIAtDepth.count - 1] = true
                    }
                    let subIndent = String(repeating: "  ", count: openLevels.count)
                    lines.append("\(subIndent)<\(rootTag)>")
                    openLevels.append(openLevels.count)
                    hasOpenLIAtDepth.append(false)
                }
            }

            let liIndent = String(repeating: "  ", count: openLevels.count)
            lines.append(emitItem(item, indent: liIndent))
            hasOpenLIAtDepth[hasOpenLIAtDepth.count - 1] = true
        }

        while openLevels.count > 1 {
            if hasOpenLIAtDepth.last == true {
                lines[lines.count - 1] += "</li>"
            }
            hasOpenLIAtDepth.removeLast()
            openLevels.removeLast()
            let closeIndent = String(repeating: "  ", count: openLevels.count)
            lines.append("\(closeIndent)</\(rootTag)>")
            if hasOpenLIAtDepth.last == true {
                lines.append("\(closeIndent)</li>")
                hasOpenLIAtDepth[hasOpenLIAtDepth.count - 1] = false
            }
        }

        if hasOpenLIAtDepth.last == true {
            lines[lines.count - 1] += "</li>"
        }
        lines.append("</\(rootTag)>")
        return lines.joined(separator: "\n")
    }

    /// Extracts the Markdown or HTML list enclosing `cursorLine`, or returns `nil` if the cursor is not on a list.
    public static func extractList(from markdown: String, atLine cursorLine: Int?) -> EditableMarkdownList? {
        guard let cursorLine else { return nil }
        return extractLists(from: markdown).first { ($0.startLine...$0.endLine).contains(cursorLine) }
    }

    /// Replaces only `startLine...endLine` in `markdown` with serialized outline items, returning updated Markdown and the new range.
    public static func replaceList(
        in markdown: String,
        startLine: Int,
        endLine: Int,
        with items: [OutlineItem],
        outputFormat: OutlinerTablesOutputFormat = .markdown,
        orderedHTML: Bool = false
    ) -> (updatedMarkdown: String, newRange: ClosedRange<Int>) {
        var lines = markdown.isEmpty ? [] : markdown.components(separatedBy: .newlines)
        let normalizedItems = items.isEmpty ? [OutlineItem(indentLevel: 0, text: "")] : items
        let bulletLines: [String] = outputFormat == .html
            ? serializeHTML(normalizedItems, ordered: orderedHTML).components(separatedBy: .newlines)
            : serializeLines(normalizedItems)

        guard !lines.isEmpty, startLine >= 0, startLine <= endLine, endLine < lines.count else {
            let inserted = insertList(
                in: markdown,
                atLine: nil,
                items: items,
                outputFormat: outputFormat,
                orderedHTML: orderedHTML
            )
            return (inserted.updatedMarkdown, inserted.range)
        }

        lines.replaceSubrange(startLine...endLine, with: bulletLines)
        let newEnd = startLine + bulletLines.count - 1
        return (lines.joined(separator: "\n"), startLine...newEnd)
    }

    /// Inserts a new bullet or HTML list at `cursorLine` (or appends at the end if `cursorLine` is `nil`) without altering surrounding blocks.
    public static func insertList(
        in markdown: String,
        atLine cursorLine: Int?,
        items: [OutlineItem] = [OutlineItem(indentLevel: 0, text: "")],
        outputFormat: OutlinerTablesOutputFormat = .markdown,
        orderedHTML: Bool = false
    ) -> (updatedMarkdown: String, range: ClosedRange<Int>) {
        let normalizedItems = items.isEmpty ? [OutlineItem(indentLevel: 0, text: "")] : items
        let bulletLines: [String] = outputFormat == .html
            ? serializeHTML(normalizedItems, ordered: orderedHTML).components(separatedBy: .newlines)
            : serializeLines(normalizedItems)
        if markdown.isEmpty {
            let joined = bulletLines.joined(separator: "\n") + "\n"
            return (joined, 0...(bulletLines.count - 1))
        }

        var lines = markdown.components(separatedBy: .newlines)
        let clampedCursor = cursorLine.map { max(0, min($0, lines.count)) } ?? lines.count

        if clampedCursor < lines.count {
            if lines[clampedCursor].trimmingCharacters(in: .whitespaces).isEmpty {
                var payload = bulletLines
                if clampedCursor + 1 < lines.count && isListLine(lines[clampedCursor + 1]) {
                    payload.append("")
                }
                lines.replaceSubrange(clampedCursor...clampedCursor, with: payload)
                let range = clampedCursor...(clampedCursor + bulletLines.count - 1)
                return (lines.joined(separator: "\n"), range)
            } else {
                let insertIdx = clampedCursor + 1
                var payload = [""]
                payload.append(contentsOf: bulletLines)
                lines.insert(contentsOf: payload, at: insertIdx)
                let start = insertIdx + 1
                let range = start...(start + bulletLines.count - 1)
                return (lines.joined(separator: "\n"), range)
            }
        } else {
            var start = lines.count
            if let last = lines.last, !last.trimmingCharacters(in: .whitespaces).isEmpty {
                lines.append("")
                start += 1
            } else if lines.last == "" {
                // Reuse trailing newline slot so we do not add unnecessary blank lines.
                start = max(0, lines.count - 1)
                lines.removeLast()
            }
            lines.append(contentsOf: bulletLines)
            let range = start...(start + bulletLines.count - 1)
            return (lines.joined(separator: "\n") + "\n", range)
        }
    }

    /// Parses a single Markdown list line into an `OutlineItem`, or returns `nil` for non-list lines.
    public static func parseListLine(_ rawLine: String) -> OutlineItem? {
        var spaces = 0
        var index = rawLine.startIndex
        while index < rawLine.endIndex {
            let ch = rawLine[index]
            if ch == " " {
                spaces += 1
                index = rawLine.index(after: index)
            } else if ch == "\t" {
                spaces += 2
                index = rawLine.index(after: index)
            } else {
                break
            }
        }

        let indent = spaces / 2
        let remainder = String(rawLine[index...])

        if remainder.hasPrefix("- [ ] ") || remainder.hasPrefix("* [ ] ") || remainder.hasPrefix("+ [ ] ") {
            return OutlineItem(indentLevel: indent, text: String(remainder.dropFirst(6)), isTask: true, isCompleted: false)
        }
        if remainder.hasPrefix("- [x] ") || remainder.hasPrefix("- [X] ")
            || remainder.hasPrefix("* [x] ") || remainder.hasPrefix("* [X] ")
            || remainder.hasPrefix("+ [x] ") || remainder.hasPrefix("+ [X] ")
        {
            return OutlineItem(indentLevel: indent, text: String(remainder.dropFirst(6)), isTask: true, isCompleted: true)
        }
        if remainder.hasPrefix("- ") || remainder.hasPrefix("* ") || remainder.hasPrefix("+ ") {
            return OutlineItem(indentLevel: indent, text: String(remainder.dropFirst(2)), isTask: false, isCompleted: false)
        }
        if let dotIdx = remainder.firstIndex(of: "."),
           dotIdx > remainder.startIndex,
           Int(String(remainder[..<dotIdx])) != nil
        {
            let afterDot = remainder.index(after: dotIdx)
            if afterDot < remainder.endIndex && remainder[afterDot] == " " {
                let textStart = remainder.index(after: afterDot)
                return OutlineItem(indentLevel: indent, text: String(remainder[textStart...]), isTask: false, isCompleted: false)
            }
        }
        return nil
    }

    private static func serializeLines(_ items: [OutlineItem]) -> [String] {
        items.map { item -> String in
            let indent = String(repeating: "  ", count: max(0, item.indentLevel))
            if item.isTask {
                let mark = item.isCompleted ? "[x]" : "[ ]"
                return "\(indent)- \(mark) \(item.text)"
            }
            return "\(indent)- \(item.text)"
        }
    }

    private static func splitFrontmatter(_ markdown: String) -> (String, String)? {
        let lines = markdown.components(separatedBy: .newlines)
        guard let first = lines.first,
              first.trimmingCharacters(in: .whitespaces) == "---"
        else { return nil }
        for idx in 1..<lines.count {
            if lines[idx].trimmingCharacters(in: .whitespaces) == "---" {
                return (lines[1..<idx].joined(separator: "\n"), lines[(idx + 1)...].joined(separator: "\n"))
            }
        }
        return nil
    }
}

// MARK: - Advanced Tables & Formula Engine

/// Editable model for a Markdown pipe table or flat HTML `<table>` inside a note.
public nonisolated struct EditableMarkdownTable: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var headers: [String]
    public var alignments: [TableColumnAlignment]
    public var rows: [[String]]
    public var startLine: Int
    public var endLine: Int
    public var outputFormat: OutlinerTablesOutputFormat

    public init(
        id: UUID = UUID(),
        headers: [String],
        alignments: [TableColumnAlignment],
        rows: [[String]],
        startLine: Int = 0,
        endLine: Int = 0,
        outputFormat: OutlinerTablesOutputFormat = .markdown
    ) {
        self.id = id
        self.headers = headers
        self.alignments = alignments
        self.rows = rows
        self.startLine = startLine
        self.endLine = endLine
        self.outputFormat = outputFormat
    }
}

/// Markdown & HTML table extraction, editing, serialization, and spreadsheet formula evaluator.
public nonisolated enum AdvancedTablesEngine {
    /// Extracts all GFM pipe tables and simple (non-merged) HTML `<table>` blocks from `markdown`, skipping fenced code blocks.
    public static func extractAllTables(from markdown: String) -> [EditableMarkdownTable] {
        let lines = markdown.components(separatedBy: .newlines)
        guard !lines.isEmpty else { return [] }

        var tables: [EditableMarkdownTable] = []
        var idx = 0
        var insideCodeFence = false

        while idx < lines.count {
            let headerLine = lines[idx].trimmingCharacters(in: .whitespaces)
            if headerLine.hasPrefix("```") || headerLine.hasPrefix("~~~") {
                insideCodeFence.toggle()
                idx += 1
                continue
            }
            if insideCodeFence {
                idx += 1
                continue
            }

            // Detect HTML <table>...</table> block
            let lowerLine = headerLine.lowercased()
            if lowerLine.hasPrefix("<table") {
                let afterTag = headerLine.dropFirst(6).first
                if afterTag == nil || afterTag == ">" || afterTag?.isWhitespace == true {
                    var depth = 0
                    var cursor = idx
                    var collected: [String] = []
                    while cursor < lines.count {
                        let candidate = lines[cursor]
                        collected.append(candidate)
                        depth += htmlTableTagDelta(in: candidate)
                        if depth <= 0 {
                            break
                        }
                        cursor += 1
                    }
                    let endLine = min(cursor, lines.count - 1)
                    if let htmlTable = parseSimpleHTMLTable(collected.joined(separator: "\n"), startLine: idx, endLine: endLine) {
                        tables.append(htmlTable)
                    }
                    idx = endLine + 1
                    continue
                }
            }

            guard idx + 1 < lines.count else {
                idx += 1
                continue
            }
            let separatorLine = lines[idx + 1].trimmingCharacters(in: .whitespaces)
            guard headerLine.contains("|"), isAlignmentSeparatorLine(separatorLine) else {
                idx += 1
                continue
            }

            let headers = splitTableRow(headerLine)
            guard !headers.isEmpty else {
                idx += 1
                continue
            }

            let parsedAlignments = splitTableRow(separatorLine).map(parseAlignment)
            let alignments = padAlignments(parsedAlignments, count: headers.count)

            var rows: [[String]] = []
            var endLine = idx + 1
            var cursor = idx + 2
            while cursor < lines.count {
                let rowLine = lines[cursor].trimmingCharacters(in: .whitespaces)
                guard rowLine.contains("|"), !rowLine.isEmpty else { break }
                var cells = splitTableRow(rowLine)
                while cells.count < headers.count { cells.append("") }
                if cells.count > headers.count { cells = Array(cells.prefix(headers.count)) }
                rows.append(cells)
                endLine = cursor
                cursor += 1
            }

            tables.append(EditableMarkdownTable(
                headers: headers,
                alignments: alignments,
                rows: rows,
                startLine: idx,
                endLine: endLine,
                outputFormat: .markdown
            ))
            idx = endLine + 1
        }
        return tables
    }

    private static func htmlTableTagDelta(in line: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)<(/?)table\b[^>]*>"#) else { return 0 }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        var delta = 0
        for match in regex.matches(in: line, range: nsRange) {
            guard match.numberOfRanges >= 2, let slashRange = Range(match.range(at: 1), in: line) else { continue }
            delta += line[slashRange].isEmpty ? 1 : -1
        }
        return delta
    }

    private static func parseSimpleHTMLTable(_ html: String, startLine: Int, endLine: Int) -> EditableMarkdownTable? {
        let nodes = HTMLDocumentParser.parseFragment(html)
        guard let tableNode = nodes.compactMap({ node -> HTMLTagNode? in
            if case .element(let el) = node, el.tag == "table" { return el }
            return nil
        }).first else { return nil }

        // Preserve complex tables (colspan/rowspan) untouched by flat table editor.
        let allCells = tableNode.descendants(named: "th") + tableNode.descendants(named: "td")
        for cell in allCells {
            if let cs = Int(cell.attribute("colspan") ?? ""), cs > 1 { return nil }
            if let rs = Int(cell.attribute("rowspan") ?? ""), rs > 1 { return nil }
        }

        let trElements = tableNode.descendants(named: "tr")
        guard !trElements.isEmpty else { return nil }

        var headerCells: [String] = []
        var alignments: [TableColumnAlignment] = []
        var bodyRows: [[String]] = []

        for (rowIdx, tr) in trElements.enumerated() {
            let cells = tr.children.compactMap { child -> HTMLTagNode? in
                guard case .element(let el) = child, el.tag == "th" || el.tag == "td" else { return nil }
                return el
            }
            guard !cells.isEmpty else { continue }
            let rowTexts = cells.map {
                $0.plainText
                    .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let rowAligns = cells.map { cell -> TableColumnAlignment in
                let rawAlign = (cell.attribute("align") ?? "").lowercased()
                let styleAlign = (cell.attribute("style") ?? "").lowercased()
                if rawAlign == "center" || styleAlign.contains("text-align: center") || styleAlign.contains("text-align:center") {
                    return .center
                }
                if rawAlign == "right" || styleAlign.contains("text-align: right") || styleAlign.contains("text-align:right") {
                    return .right
                }
                if rawAlign == "left" || styleAlign.contains("text-align: left") || styleAlign.contains("text-align:left") {
                    return .left
                }
                return .none
            }

            if rowIdx == 0 {
                headerCells = rowTexts
                alignments = rowAligns
            } else {
                bodyRows.append(rowTexts)
                for (cIdx, a) in rowAligns.enumerated() where cIdx < alignments.count && alignments[cIdx] == .none && a != .none {
                    alignments[cIdx] = a
                }
            }
        }

        guard !headerCells.isEmpty else { return nil }
        let colCount = max(headerCells.count, bodyRows.map(\.count).max() ?? 0)
        while headerCells.count < colCount { headerCells.append("Column \(headerCells.count + 1)") }
        alignments = padAlignments(alignments, count: colCount)
        let normalizedRows = bodyRows.map { row in
            row.count == colCount ? row : row + Array(repeating: "", count: max(0, colCount - row.count))
        }

        return EditableMarkdownTable(
            headers: headerCells,
            alignments: alignments,
            rows: normalizedRows,
            startLine: startLine,
            endLine: endLine,
            outputFormat: .html
        )
    }

    /// Extracts the first pipe-delimited GFM table from a Markdown string.
    public static func extractFirstTable(from markdown: String) -> EditableMarkdownTable? {
        extractAllTables(from: markdown).first
    }

    /// Extracts the table enclosing `cursorLine`, or returns `nil` when the cursor is not on a table.
    public static func extractTable(from markdown: String, atLine cursorLine: Int?) -> EditableMarkdownTable? {
        guard let cursorLine else { return nil }
        return extractAllTables(from: markdown).first { ($0.startLine...$0.endLine).contains(cursorLine) }
    }

    /// Replaces `targetRange` in `markdown` with `table`, or inserts a new table at `insertAtLine` when `targetRange` is `nil`.
    public static func replaceTable(
        in markdown: String,
        targetRange: ClosedRange<Int>?,
        insertAtLine: Int?,
        with table: EditableMarkdownTable
    ) -> String {
        let tableLines = serialize(table).components(separatedBy: .newlines)
        if markdown.isEmpty {
            return tableLines.joined(separator: "\n") + "\n"
        }

        var lines = markdown.components(separatedBy: .newlines)
        if let range = targetRange,
           range.lowerBound >= 0,
           range.upperBound < lines.count,
           range.lowerBound <= range.upperBound
        {
            lines.replaceSubrange(range, with: tableLines)
            return lines.joined(separator: "\n")
        }

        let clampedCursor = insertAtLine.map { max(0, min($0, lines.count)) } ?? lines.count
        if clampedCursor < lines.count {
            if lines[clampedCursor].trimmingCharacters(in: .whitespaces).isEmpty {
                lines.replaceSubrange(clampedCursor...clampedCursor, with: tableLines)
            } else {
                var payload = [""]
                payload.append(contentsOf: tableLines)
                payload.append("")
                lines.insert(contentsOf: payload, at: clampedCursor + 1)
            }
            return lines.joined(separator: "\n")
        } else {
            let separator = markdown.hasSuffix("\n") ? "" : "\n"
            return markdown + separator + "\n" + tableLines.joined(separator: "\n") + "\n"
        }
    }

    /// Replaces the first table inside `markdown` with the serialized `table` (or appends it if none existed).
    public static func replaceFirstTable(in markdown: String, with table: EditableMarkdownTable) -> String {
        let existingRange = extractFirstTable(from: markdown).map { $0.startLine...$0.endLine }
        return replaceTable(in: markdown, targetRange: existingRange, insertAtLine: nil, with: table)
    }

    /// Serializes an `EditableMarkdownTable` into either padded GFM pipe syntax or native HTML `<table>`.
    public static func serialize(_ table: EditableMarkdownTable) -> String {
        if table.outputFormat == .html {
            return serializeHTML(table)
        }
        let colCount = max(1, table.headers.count)
        let headers = (0..<colCount).map { $0 < table.headers.count ? table.headers[$0] : "Column \($0 + 1)" }
        let alignments = padAlignments(table.alignments, count: colCount)

        var output: [String] = []
        output.append("| " + headers.joined(separator: " | ") + " |")
        let sepCells = alignments.map { align -> String in
            switch align {
            case .left: return ":---"
            case .center: return ":---:"
            case .right: return "---:"
            case .none: return "---"
            }
        }
        output.append("| " + sepCells.joined(separator: " | ") + " |")

        for row in table.rows {
            let cells = (0..<colCount).map { $0 < row.count ? row[$0] : "" }
            output.append("| " + cells.joined(separator: " | ") + " |")
        }
        return output.joined(separator: "\n")
    }

    /// Serializes an `EditableMarkdownTable` into formatted HTML `<table>` markup.
    public static func serializeHTML(_ table: EditableMarkdownTable) -> String {
        let colCount = max(1, table.headers.count)
        let headers = (0..<colCount).map { $0 < table.headers.count ? table.headers[$0] : "Column \($0 + 1)" }
        let alignments = padAlignments(table.alignments, count: colCount)

        func styleAttr(for align: TableColumnAlignment) -> String {
            switch align {
            case .center: return " style=\"text-align: center\""
            case .right: return " style=\"text-align: right\""
            case .left, .none: return ""
            }
        }

        var lines: [String] = [
            "<table>",
            "  <thead>",
            "    <tr>"
        ]
        for (idx, header) in headers.enumerated() {
            lines.append("      <th\(styleAttr(for: alignments[idx]))>\(HTMLDocumentParser.escapeHTML(header))</th>")
        }
        lines.append("    </tr>")
        lines.append("  </thead>")

        if !table.rows.isEmpty {
            lines.append("  <tbody>")
            for row in table.rows {
                lines.append("    <tr>")
                for idx in 0..<colCount {
                    let cellText = idx < row.count ? row[idx] : ""
                    lines.append("      <td\(styleAttr(for: alignments[idx]))>\(HTMLDocumentParser.escapeHTML(cellText))</td>")
                }
                lines.append("    </tr>")
            }
            lines.append("  </tbody>")
        }

        lines.append("</table>")
        return lines.joined(separator: "\n")
    }

    /// Evaluates spreadsheet formulas (`=B1*C1`, `=SUM(D1:D3)`, `=AVG(ABOVE)`, `=ROUND(AVG(B1:B3), 1)`, etc.).
    /// Supports `+`, `-`, `*`, `/`, `^`, parentheses, cell ranges (`B1:D3`, `ABOVE`, `LEFT`), and chained cell dependencies.
    /// Returns `rawValue` unchanged if it does not start with `=` or cannot be evaluated (e.g. division by zero or cycles).
    public static func evaluateCell(
        _ rawValue: String,
        rowIndex: Int,
        colIndex: Int,
        rows: [[String]]
    ) -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("=") else { return rawValue }

        let expr = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
        guard !expr.isEmpty else { return rawValue }

        var cache: [String: Double?] = [:]
        var visiting: Set<String> = ["\(rowIndex):\(colIndex)"]
        guard let result = evaluateFormulaExpression(
            expr,
            rowIndex: rowIndex,
            colIndex: colIndex,
            rows: rows,
            cache: &cache,
            visiting: &visiting
        ), result.isFinite else {
            return rawValue
        }

        return formatNumber(result)
    }

    // MARK: - Recursive-Descent Formula Evaluator

    private enum FormulaToken: Equatable {
        case number(Double)
        case identifier(String)
        case op(Character)
        case lParen
        case rParen
        case comma
        case colon
    }

    private struct FormulaEvaluator {
        let tokens: [FormulaToken]
        let rowIndex: Int
        let colIndex: Int
        let rows: [[String]]
        var pos: Int = 0
        var cache: [String: Double?]
        var visiting: Set<String>

        var current: FormulaToken? {
            pos < tokens.count ? tokens[pos] : nil
        }

        mutating func peek(offset: Int) -> FormulaToken? {
            let idx = pos + offset
            return idx >= 0 && idx < tokens.count ? tokens[idx] : nil
        }

        mutating func advance() {
            pos += 1
        }

        mutating func parseExpression() -> Double? {
            guard var lhs = parseTerm() else { return nil }
            while let tok = current, case .op(let ch) = tok, (ch == "+" || ch == "-") {
                advance()
                guard let rhs = parseTerm() else { return nil }
                lhs = ch == "+" ? (lhs + rhs) : (lhs - rhs)
            }
            return lhs.isFinite ? lhs : nil
        }

        mutating func parseTerm() -> Double? {
            guard var lhs = parsePower() else { return nil }
            while let tok = current, case .op(let ch) = tok, (ch == "*" || ch == "/") {
                advance()
                guard let rhs = parsePower() else { return nil }
                if ch == "/" {
                    guard abs(rhs) > 1e-15 else { return nil }
                    lhs /= rhs
                } else {
                    lhs *= rhs
                }
            }
            return lhs.isFinite ? lhs : nil
        }

        mutating func parsePower() -> Double? {
            guard let base = parseUnary() else { return nil }
            if let tok = current, case .op("^") = tok {
                advance()
                guard let exp = parsePower() else { return nil }
                let val = pow(base, exp)
                return val.isFinite ? val : nil
            }
            return base
        }

        mutating func parseUnary() -> Double? {
            if let tok = current, case .op(let ch) = tok, (ch == "+" || ch == "-") {
                advance()
                guard let inner = parseUnary() else { return nil }
                return ch == "-" ? -inner : inner
            }
            return parsePrimary()
        }

        mutating func parsePrimary() -> Double? {
            guard let tok = current else { return nil }
            switch tok {
            case .number(let n):
                advance()
                return n

            case .lParen:
                advance()
                guard let inner = parseExpression(), current == .rParen else { return nil }
                advance()
                return inner

            case .identifier(let ident):
                let upper = ident.uppercased()
                if peek(offset: 1) == .lParen {
                    advance() // identifier
                    advance() // '('
                    return parseFunctionCall(name: upper)
                }
                advance()
                guard let ref = parseCellRef(upper) else { return nil }
                return resolveCellNumeric(row: ref.row, col: ref.col)

            default:
                return nil
            }
        }

        mutating func parseFunctionCall(name: String) -> Double? {
            var values: [Double] = []
            if current != .rParen {
                while true {
                    if !parseFunctionArgument(into: &values) {
                        return nil
                    }
                    if current == .comma {
                        advance()
                    } else {
                        break
                    }
                }
            }
            guard current == .rParen else { return nil }
            advance()

            switch name {
            case "COUNT":
                return Double(values.count)
            case "SUM":
                guard !values.isEmpty else { return nil }
                return values.reduce(0, +)
            case "AVG", "AVERAGE":
                guard !values.isEmpty else { return nil }
                return values.reduce(0, +) / Double(values.count)
            case "MIN":
                return values.min()
            case "MAX":
                return values.max()
            case "PRODUCT", "PROD":
                guard !values.isEmpty else { return nil }
                return values.reduce(1, *)
            case "ABS":
                guard values.count == 1 else { return nil }
                return abs(values[0])
            case "ROUND":
                guard (1...2).contains(values.count) else { return nil }
                let digits = values.count == 2 ? max(0, min(6, Int(values[1].rounded()))) : 0
                let factor = pow(10.0, Double(digits))
                return (values[0] * factor).rounded() / factor
            default:
                return nil
            }
        }

        mutating func parseFunctionArgument(into out: inout [Double]) -> Bool {
            guard let tok = current else { return false }

            // `ABOVE`
            if case .identifier(let ident) = tok,
               ident.uppercased() == "ABOVE",
               (peek(offset: 1) == .rParen || peek(offset: 1) == .comma) {
                advance()
                guard rowIndex > 0 else { return true }
                for r in 0..<rowIndex where r < rows.count && colIndex < rows[r].count {
                    if let val = resolveCellNumeric(row: r, col: colIndex) {
                        out.append(val)
                    }
                }
                return true
            }

            // `LEFT`
            if case .identifier(let ident) = tok,
               ident.uppercased() == "LEFT",
               (peek(offset: 1) == .rParen || peek(offset: 1) == .comma) {
                advance()
                guard rowIndex < rows.count, colIndex > 0 else { return true }
                for c in 0..<colIndex where c < rows[rowIndex].count {
                    if let val = resolveCellNumeric(row: rowIndex, col: c) {
                        out.append(val)
                    }
                }
                return true
            }

            // Rectangular range `B1:D3`
            if case .identifier(let startIdent) = tok,
               peek(offset: 1) == .colon,
               case .identifier(let endIdent)? = peek(offset: 2),
               (peek(offset: 3) == .rParen || peek(offset: 3) == .comma),
               let start = parseCellRef(startIdent),
               let end = parseCellRef(endIdent) {
                advance() // startIdent
                advance() // colon
                advance() // endIdent
                let minRow = max(0, min(start.row, end.row))
                let maxRow = min(rows.count - 1, max(start.row, end.row))
                let minCol = max(0, min(start.col, end.col))
                let maxCol = max(start.col, end.col)
                if minRow <= maxRow {
                    for r in minRow...maxRow {
                        for c in minCol...maxCol where c < rows[r].count {
                            if let val = resolveCellNumeric(row: r, col: c) {
                                out.append(val)
                            }
                        }
                    }
                }
                return true
            }

            // Single expression argument (e.g. `B1*C1`, `42`, `AVG(B1:B3)`)
            guard let evaluated = parseExpression() else { return false }
            out.append(evaluated)
            return true
        }

        mutating func resolveCellNumeric(row: Int, col: Int) -> Double? {
            guard row >= 0, row < rows.count, col >= 0, col < rows[row].count else {
                return nil
            }
            let key = "\(row):\(col)"
            if let cached = cache[key] {
                return cached
            }
            let raw = rows[row][col].trimmingCharacters(in: .whitespaces)
            if raw.hasPrefix("=") {
                guard !visiting.contains(key) else {
                    return nil
                }
                visiting.insert(key)
                let nestedExpr = String(raw.dropFirst()).trimmingCharacters(in: .whitespaces)
                let val = nestedExpr.isEmpty ? nil : evaluateFormulaExpression(
                    nestedExpr,
                    rowIndex: row,
                    colIndex: col,
                    rows: rows,
                    cache: &cache,
                    visiting: &visiting
                )
                visiting.remove(key)
                cache[key] = val
                return val
            }
            let numeric = parseNumeric(raw)
            cache[key] = numeric
            return numeric
        }
    }

    private static func evaluateFormulaExpression(
        _ expr: String,
        rowIndex: Int,
        colIndex: Int,
        rows: [[String]],
        cache: inout [String: Double?],
        visiting: inout Set<String>
    ) -> Double? {
        guard let tokens = tokenizeFormula(expr), !tokens.isEmpty else { return nil }
        var evaluator = FormulaEvaluator(
            tokens: tokens,
            rowIndex: rowIndex,
            colIndex: colIndex,
            rows: rows,
            cache: cache,
            visiting: visiting
        )
        let value = evaluator.parseExpression()
        cache = evaluator.cache
        visiting = evaluator.visiting
        guard evaluator.pos == tokens.count, let value, value.isFinite else {
            return nil
        }
        return value
    }

    private static func tokenizeFormula(_ expr: String) -> [FormulaToken]? {
        var tokens: [FormulaToken] = []
        var idx = expr.startIndex

        while idx < expr.endIndex {
            let ch = expr[idx]
            if ch.isWhitespace {
                idx = expr.index(after: idx)
                continue
            }

            if ch.isNumber || ch == "." {
                var end = idx
                var sawDot = false
                while end < expr.endIndex {
                    let c = expr[end]
                    if c.isNumber {
                        end = expr.index(after: end)
                    } else if c == "." && !sawDot {
                        sawDot = true
                        end = expr.index(after: end)
                    } else {
                        break
                    }
                }
                guard let num = Double(String(expr[idx..<end])) else { return nil }
                tokens.append(.number(num))
                idx = end
                continue
            }

            if ch.isLetter || ch == "_" {
                var end = idx
                while end < expr.endIndex && (expr[end].isLetter || expr[end].isNumber || expr[end] == "_") {
                    end = expr.index(after: end)
                }
                tokens.append(.identifier(String(expr[idx..<end])))
                idx = end
                continue
            }

            switch ch {
            case "+", "-", "*", "/", "^":
                tokens.append(.op(ch))
            case "(":
                tokens.append(.lParen)
            case ")":
                tokens.append(.rParen)
            case ",":
                tokens.append(.comma)
            case ":":
                tokens.append(.colon)
            default:
                return nil
            }
            idx = expr.index(after: idx)
        }
        return tokens
    }

    private static func parseCellRef(_ ref: String) -> (col: Int, row: Int)? {
        let trimmed = ref.trimmingCharacters(in: .whitespaces).uppercased()
        var letters = ""
        var digits = ""
        for ch in trimmed {
            if ch >= "A" && ch <= "Z" && digits.isEmpty {
                letters.append(ch)
            } else if ch >= "0" && ch <= "9" {
                digits.append(ch)
            } else {
                return nil
            }
        }
        guard !letters.isEmpty, let row1Based = Int(digits), row1Based >= 1 else { return nil }
        var col = 0
        for ch in letters.unicodeScalars {
            col = col * 26 + Int(ch.value - UnicodeScalar("A").value) + 1
        }
        return (col - 1, row1Based - 1)
    }

    private static func parseNumeric(_ cell: String) -> Double? {
        let cleaned = cell
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: "\u{202F}", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: "£", with: "")
            .replacingOccurrences(of: "₽", with: "")
            .replacingOccurrences(of: "%", with: "")
        guard !cleaned.isEmpty else { return nil }
        return Double(cleaned)
    }

    private static func formatNumber(_ value: Double) -> String {
        if value.rounded() == value && abs(value) < 1e12 {
            return String(Int(value))
        }
        return String(format: "%.2f", value)
            .replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isAlignmentSeparatorLine(_ line: String) -> Bool {
        guard line.contains("|") && line.contains("-") else { return false }
        let allowed = CharacterSet(charactersIn: "|-: \t")
        return line.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func parseAlignment(_ token: String) -> TableColumnAlignment {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        let left = trimmed.hasPrefix(":")
        let right = trimmed.hasSuffix(":")
        if left && right { return .center }
        if right { return .right }
        if left { return .left }
        return .none
    }

    private static func padAlignments(_ alignments: [TableColumnAlignment], count: Int) -> [TableColumnAlignment] {
        var result = alignments
        while result.count < count { result.append(.none) }
        if result.count > count { result = Array(result.prefix(count)) }
        return result
    }
}
