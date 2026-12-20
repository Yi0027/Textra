import Foundation

/// A single card inside a Markdown-backed Kanban column.
public nonisolated struct KanbanCard: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var isCompleted: Bool
    public var linkedNote: String?
    public var tags: [String]

    public init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        linkedNote: String? = nil,
        tags: [String] = []
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.linkedNote = linkedNote
        self.tags = tags
    }
}

/// A column inside a Kanban board, mapped to an H2 Markdown heading.
public nonisolated struct KanbanColumn: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var cards: [KanbanCard]

    public init(id: UUID = UUID(), title: String, cards: [KanbanCard] = []) {
        self.id = id
        self.title = title
        self.cards = cards
    }
}

/// Parsed representation of an Obsidian-compatible `kanban-plugin: board` Markdown file.
public nonisolated struct KanbanBoard: Equatable, Codable, Sendable {
    public var columns: [KanbanColumn]
    public var rawFrontmatter: String?

    public init(columns: [KanbanColumn] = [], rawFrontmatter: String? = nil) {
        self.columns = columns
        self.rawFrontmatter = rawFrontmatter
    }
}

/// Stateless parser, serializer, and mutator for Markdown-backed Kanban boards.
public nonisolated enum KanbanEngine {
    /// Returns true when the Markdown document declares `kanban-plugin: board` in YAML frontmatter.
    public static func isKanbanDocument(_ markdown: String) -> Bool {
        guard let (frontmatter, _) = splitFrontmatter(markdown) else { return false }
        let lines = frontmatter.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces).lowercased()
            if trimmed == "kanban-plugin: board"
                || trimmed == "kanban-plugin: \"board\""
                || trimmed == "kanban-plugin: 'board'"
                || trimmed == "kanban: true"
            {
                return true
            }
        }
        return false
    }

    /// Parses a Kanban Markdown document into columns and cards.
    public static func parse(_ markdown: String) -> KanbanBoard {
        let (frontmatter, body) = splitFrontmatter(markdown) ?? (nil, markdown)
        let lines = body.components(separatedBy: .newlines)

        var columns: [KanbanColumn] = []
        var currentColumnIndex: Int?

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("## ") {
                let heading = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                guard !heading.isEmpty else { continue }
                // Skip Obsidian Kanban's inline settings comment heading if present.
                if heading.hasPrefix("%%") { continue }
                let colID = stableUUID(seed: "col:\(columns.count):\(heading)")
                columns.append(KanbanColumn(id: colID, title: heading))
                currentColumnIndex = columns.count - 1
                continue
            }

            if let parsedCard = parseCardLine(trimmed) {
                if currentColumnIndex == nil {
                    let colID = stableUUID(seed: "col:\(columns.count):To Do")
                    columns.append(KanbanColumn(id: colID, title: "To Do"))
                    currentColumnIndex = columns.count - 1
                }
                if let colIndex = currentColumnIndex {
                    let cardIdx = columns[colIndex].cards.count
                    let cardID = stableUUID(seed: "card:\(colIndex):\(cardIdx):\(parsedCard.title)")
                    let stableCard = KanbanCard(
                        id: cardID,
                        title: parsedCard.title,
                        isCompleted: parsedCard.isCompleted,
                        linkedNote: parsedCard.linkedNote,
                        tags: parsedCard.tags
                    )
                    columns[colIndex].cards.append(stableCard)
                }
            }
        }

        if columns.isEmpty {
            columns = [
                KanbanColumn(title: "To Do"),
                KanbanColumn(title: "In Progress"),
                KanbanColumn(title: "Done"),
            ]
        }

        return KanbanBoard(columns: columns, rawFrontmatter: frontmatter)
    }

    /// Serializes a KanbanBoard back into clean Markdown preserving YAML frontmatter.
    public static func serialize(_ board: KanbanBoard) -> String {
        var chunks: [String] = []
        if let fm = board.rawFrontmatter, !fm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let normalizedFM = fm.trimmingCharacters(in: .newlines)
            chunks.append("---\n\(normalizedFM)\n---")
        } else {
            chunks.append("---\nkanban-plugin: board\n---")
        }

        for column in board.columns {
            var colLines: [String] = ["## \(column.title)"]
            for card in column.cards {
                let checkbox = card.isCompleted ? "[x]" : "[ ]"
                colLines.append("- \(checkbox) \(card.title)")
            }
            chunks.append(colLines.joined(separator: "\n"))
        }

        return chunks.joined(separator: "\n\n") + "\n"
    }

    /// Moves a card by ID to another (or same) column at an optional insertion index.
    public static func moveCard(
        cardID: UUID,
        toColumnID targetColumnID: UUID,
        atIndex targetIndex: Int? = nil,
        in board: inout KanbanBoard
    ) {
        var extracted: KanbanCard?
        var sourceColIndex: Int?
        var sourceCardIndex: Int?

        for cIdx in board.columns.indices {
            if let kIdx = board.columns[cIdx].cards.firstIndex(where: { $0.id == cardID }) {
                extracted = board.columns[cIdx].cards[kIdx]
                sourceColIndex = cIdx
                sourceCardIndex = kIdx
                break
            }
        }

        guard let card = extracted,
              let srcCol = sourceColIndex,
              let srcCard = sourceCardIndex,
              let destCol = board.columns.firstIndex(where: { $0.id == targetColumnID })
        else { return }

        board.columns[srcCol].cards.remove(at: srcCard)
        var insertion = targetIndex ?? board.columns[destCol].cards.count
        if srcCol == destCol, let targetIdx = targetIndex, srcCard < targetIdx {
            insertion = max(0, targetIdx - 1)
        }
        insertion = min(max(0, insertion), board.columns[destCol].cards.count)
        board.columns[destCol].cards.insert(card, at: insertion)
    }

    /// Appends a new card to the specified column.
    public static func addCard(title: String, toColumnID columnID: UUID, in board: inout KanbanBoard) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let colIndex = board.columns.firstIndex(where: { $0.id == columnID })
        else { return }

        let meta = extractMetadata(from: trimmed)
        let card = KanbanCard(
            title: trimmed,
            isCompleted: false,
            linkedNote: meta.linkedNote,
            tags: meta.tags
        )
        board.columns[colIndex].cards.append(card)
    }

    /// Toggles the completion checkbox of a card.
    public static func toggleCard(cardID: UUID, in board: inout KanbanBoard) {
        for cIdx in board.columns.indices {
            if let kIdx = board.columns[cIdx].cards.firstIndex(where: { $0.id == cardID }) {
                board.columns[cIdx].cards[kIdx].isCompleted.toggle()
                return
            }
        }
    }

    /// Updates a card's title and re-extracts any wikilink/tag metadata.
    public static func updateCardTitle(cardID: UUID, title: String, in board: inout KanbanBoard) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let meta = extractMetadata(from: trimmed)
        for cIdx in board.columns.indices {
            if let kIdx = board.columns[cIdx].cards.firstIndex(where: { $0.id == cardID }) {
                board.columns[cIdx].cards[kIdx].title = trimmed
                board.columns[cIdx].cards[kIdx].linkedNote = meta.linkedNote
                board.columns[cIdx].cards[kIdx].tags = meta.tags
                return
            }
        }
    }

    /// Removes a card from whichever column contains it.
    public static func deleteCard(cardID: UUID, in board: inout KanbanBoard) {
        for cIdx in board.columns.indices {
            if let kIdx = board.columns[cIdx].cards.firstIndex(where: { $0.id == cardID }) {
                board.columns[cIdx].cards.remove(at: kIdx)
                return
            }
        }
    }

    /// Appends a new column with the given title.
    public static func addColumn(title: String, in board: inout KanbanBoard) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        board.columns.append(KanbanColumn(title: trimmed))
    }

    /// Renames an existing column.
    public static func renameColumn(columnID: UUID, title: String, in board: inout KanbanBoard) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = board.columns.firstIndex(where: { $0.id == columnID })
        else { return }
        board.columns[idx].title = trimmed
    }

    /// Deletes a column from the board.
    public static func deleteColumn(columnID: UUID, in board: inout KanbanBoard) {
        board.columns.removeAll { $0.id == columnID }
    }

    // MARK: - Helpers

    private static func splitFrontmatter(_ markdown: String) -> (String, String)? {
        let lines = markdown.components(separatedBy: .newlines)
        guard let first = lines.first,
              first.trimmingCharacters(in: .whitespaces) == "---"
        else { return nil }

        for idx in 1..<lines.count {
            if lines[idx].trimmingCharacters(in: .whitespaces) == "---" {
                let fm = lines[1..<idx].joined(separator: "\n")
                let body = lines[(idx + 1)...].joined(separator: "\n")
                return (fm, body)
            }
        }
        return nil
    }

    private static func parseCardLine(_ trimmed: String) -> KanbanCard? {
        let prefixes = ["- [ ] ", "- [x] ", "- [X] ", "* [ ] ", "* [x] ", "* [X] ", "- ", "* "]
        for prefix in prefixes {
            if trimmed.hasPrefix(prefix) {
                let text = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { return nil }
                let completed = prefix.contains("[x]") || prefix.contains("[X]")
                let meta = extractMetadata(from: text)
                return KanbanCard(
                    title: text,
                    isCompleted: completed,
                    linkedNote: meta.linkedNote,
                    tags: meta.tags
                )
            }
        }
        return nil
    }

    /// Splits a raw card title into the rich-rendered body and consecutive trailing `#tag` tokens.
    /// The raw `card.title` must remain unchanged for inline editing and lossless serialization.
    public static func splitDisplayBodyAndTrailingTags(from rawTitle: String) -> (displayBody: String, trailingTags: [String]) {
        let matches = scanTagTokens(in: rawTitle)
        var cutIndex = rawTitle.endIndex
        while cutIndex > rawTitle.startIndex {
            let prev = rawTitle.index(before: cutIndex)
            if rawTitle[prev].isWhitespace {
                cutIndex = prev
            } else {
                break
            }
        }

        var reversedTrailing: [String] = []
        for match in matches.reversed() {
            guard match.range.upperBound == cutIndex else { break }
            reversedTrailing.append(match.tag)
            cutIndex = match.range.lowerBound
            while cutIndex > rawTitle.startIndex {
                let prev = rawTitle.index(before: cutIndex)
                if rawTitle[prev].isWhitespace {
                    cutIndex = prev
                } else {
                    break
                }
            }
        }

        let displayBody = String(rawTitle[..<cutIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        let trailingTags = deduplicateTags(reversedTrailing.reversed())
        return (displayBody, trailingTags)
    }

    private static func extractMetadata(from text: String) -> (linkedNote: String?, tags: [String]) {
        var linkedNote: String?
        if let start = text.range(of: "[["),
           let end = text.range(of: "]]", range: start.upperBound..<text.endIndex)
        {
            let rawLink = String(text[start.upperBound..<end.lowerBound])
            let notePart = rawLink.split(separator: "|", maxSplits: 1).first.map(String.init) ?? rawLink
            let clean = notePart.split(separator: "#", maxSplits: 1).first.map(String.init) ?? notePart
            if !clean.trimmingCharacters(in: .whitespaces).isEmpty {
                linkedNote = clean.trimmingCharacters(in: .whitespaces)
            }
        }

        let tags = deduplicateTags(scanTagTokens(in: text).map(\.tag))
        return (linkedNote, tags)
    }

    private static func scanTagTokens(in text: String) -> [(tag: String, range: Range<String.Index>)] {
        var matches: [(tag: String, range: Range<String.Index>)] = []
        var idx = text.startIndex

        while idx < text.endIndex {
            // Skip wikilinks `[[...]]` so headings like `[[Note#Section]]` are not parsed as tags.
            if text[idx...].hasPrefix("[["),
               let closeRange = text.range(of: "]]", range: text.index(idx, offsetBy: 2)..<text.endIndex)
            {
                idx = closeRange.upperBound
                continue
            }

            // Skip inline code spans `` `...` ``.
            if text[idx] == "`" {
                var tickEnd = text.index(after: idx)
                while tickEnd < text.endIndex && text[tickEnd] == "`" {
                    tickEnd = text.index(after: tickEnd)
                }
                let fence = String(text[idx..<tickEnd])
                if let closeRange = text.range(of: fence, range: tickEnd..<text.endIndex) {
                    idx = closeRange.upperBound
                    continue
                }
            }

            let isBoundaryBefore = idx == text.startIndex || text[text.index(before: idx)].isWhitespace
            if text[idx] == "#", isBoundaryBefore {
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
                    let candidate = String(text[tagStart..<scan])
                    if isValidTagName(candidate) {
                        matches.append((candidate, idx..<scan))
                        idx = scan
                        continue
                    }
                }
            }

            idx = text.index(after: idx)
        }

        return matches
    }

    private static func isValidTagName(_ candidate: String) -> Bool {
        guard !candidate.isEmpty,
              !candidate.hasPrefix("/"),
              !candidate.hasSuffix("/")
        else { return false }
        return candidate.contains { $0.isLetter || $0 == "_" }
    }

    private static func deduplicateTags<S: Sequence>(_ tags: S) -> [String] where S.Element == String {
        var seen: Set<String> = []
        var ordered: [String] = []
        for tag in tags {
            let key = tag.lowercased()
            if seen.insert(key).inserted {
                ordered.append(tag)
            }
        }
        return ordered
    }

    private static func stableUUID(seed: String) -> UUID {
        var h1: UInt64 = 14_695_981_039_346_656_037
        var h2: UInt64 = 10_995_116_282_11
        for byte in seed.utf8 {
            h1 ^= UInt64(byte)
            h1 &*= 1_099_511_628_211
            h2 ^= UInt64(byte &+ 37)
            h2 &*= 1_099_511_628_211
        }
        var bytes = withUnsafeBytes(of: h1.bigEndian) { Array($0) }
            + withUnsafeBytes(of: h2.bigEndian) { Array($0) }
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let uuidTuple: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        return UUID(uuid: uuidTuple)
    }
}
