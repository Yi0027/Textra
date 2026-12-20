import Foundation
import Observation

/// Recall grade used by the SuperMemo SM-2 spaced repetition algorithm.
public nonisolated enum SM2Rating: String, CaseIterable, Codable, Sendable {
    case again
    case hard
    case good
    case easy

    public var qualityScore: Int {
        switch self {
        case .again: return 1
        case .hard: return 3
        case .good: return 4
        case .easy: return 5
        }
    }

    public var displayTitle: String {
        switch self {
        case .again: return "Again"
        case .hard: return "Hard"
        case .good: return "Good"
        case .easy: return "Easy"
        }
    }
}

/// Persisted SM-2 scheduling state for a single flashcard.
public nonisolated struct SM2ReviewState: Codable, Equatable, Sendable {
    public let cardID: String
    public var repetitions: Int
    public var intervalDays: Int
    public var easeFactor: Double
    public var nextReviewDate: Date
    public var lastReviewedDate: Date?

    public init(
        cardID: String,
        repetitions: Int = 0,
        intervalDays: Int = 0,
        easeFactor: Double = 2.5,
        nextReviewDate: Date = Date.distantPast,
        lastReviewedDate: Date? = nil
    ) {
        self.cardID = cardID
        self.repetitions = repetitions
        self.intervalDays = intervalDays
        self.easeFactor = easeFactor
        self.nextReviewDate = nextReviewDate
        self.lastReviewedDate = lastReviewedDate
    }
}

/// Content mode for a scheduled flashcard.
public nonisolated enum FlashcardKind: Equatable, Hashable, Sendable {
    case standardQA
    case cloze(clozedPrompt: String, revealedAnswer: String, groupIndex: Int)
    case imageOcclusion(sketchRelativePath: String, targetElementID: UUID, occlusionIndex: Int, hideAll: Bool)
}

/// Extracted flashcard parsed from a Markdown note or `.textrasketch` image occlusion board.
public nonisolated struct FlashcardItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let sourcePath: String
    public let sourceTitle: String
    public let deckTag: String
    public let question: String
    public let answer: String
    public let isBidirectional: Bool
    public let kind: FlashcardKind

    public init(
        id: String,
        sourcePath: String,
        sourceTitle: String,
        deckTag: String,
        question: String,
        answer: String,
        isBidirectional: Bool = false,
        kind: FlashcardKind = .standardQA
    ) {
        self.id = id
        self.sourcePath = sourcePath
        self.sourceTitle = sourceTitle
        self.deckTag = deckTag
        self.question = question
        self.answer = answer
        self.isBidirectional = isBidirectional
        self.kind = kind
    }
}

/// Extracts Markdown flashcards and schedules reviews using SuperMemo SM-2.
public nonisolated enum SpacedRepetitionEngine {
    private static let flashcardTags: Set<String> = ["flashcards", "cards", "srs"]

    /// Scans indexed vault entries for pre-extracted `#flashcards` / `#cards` / `#srs` cards.
    public static func extractCards(from entries: [IndexedNoteEntry]) -> [FlashcardItem] {
        let cards = entries.flatMap(\.flashcards)

        return cards.sorted { lhs, rhs in
            if lhs.sourceTitle != rhs.sourceTitle {
                return lhs.sourceTitle.localizedCaseInsensitiveCompare(rhs.sourceTitle) == .orderedAscending
            }
            return lhs.question.localizedCaseInsensitiveCompare(rhs.question) == .orderedAscending
        }
    }

    /// Extracts flashcards from a note's raw text during indexing when flashcard markers are present.
    public static func extractCardsFromEntry(
        rawText: String,
        relativePath: String,
        title: String,
        tags: [String]
    ) -> [FlashcardItem] {
        let normalizedTags = tags.map { $0.lowercased() }
        let matchedSubDeck = normalizedTags.first { tag in
            flashcardTags.contains { root in tag.hasPrefix("\(root)/") }
        }
        let matchedRoot = normalizedTags.first { flashcardTags.contains($0) }
        let matchedTag = matchedSubDeck ?? matchedRoot
        let lowercased = rawText.lowercased()
        let hasInlineMarker = lowercased.contains("#flashcards") || lowercased.contains("#cards") || lowercased.contains("#srs")
        guard matchedTag != nil || hasInlineMarker else { return [] }

        let deckTag = matchedTag ?? "flashcards"
        return extractCardsFromMarkdown(
            rawText,
            sourcePath: relativePath,
            sourceTitle: title,
            deckTag: deckTag
        )
    }

    /// Parses flashcards out of a single Markdown document.
    public static func extractCardsFromMarkdown(
        _ markdown: String,
        sourcePath: String,
        sourceTitle: String,
        deckTag: String = "flashcards"
    ) -> [FlashcardItem] {
        let lines = markdown.components(separatedBy: .newlines)
        var cards: [FlashcardItem] = []
        var idx = 0
        var inFrontmatter = false
        var inCodeFence = false
        var activeRawHTMLTag: String?

        if let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" {
            inFrontmatter = true
            idx = 1
        }

        let htmlTagStripRegex = try? NSRegularExpression(pattern: #"<[^>]+>"#)

        func stripHTML(_ text: String) -> String {
            var value = text
            if let htmlTagStripRegex {
                let nsRange = NSRange(value.startIndex..<value.endIndex, in: value)
                value = htmlTagStripRegex.stringByReplacingMatches(in: value, range: nsRange, withTemplate: "")
            }
            return HTMLDocumentParser.decodeEntities(value).trimmingCharacters(in: .whitespaces)
        }

        while idx < lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)

            if inFrontmatter {
                if trimmed == "---" { inFrontmatter = false }
                idx += 1
                continue
            }

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inCodeFence.toggle()
                idx += 1
                continue
            }
            if inCodeFence || trimmed.hasPrefix("#") {
                idx += 1
                continue
            }

            if let rawTag = activeRawHTMLTag {
                if trimmed.range(of: "</\(rawTag)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
                    activeRawHTMLTag = nil
                }
                idx += 1
                continue
            }
            if let openedRaw = ["style", "script", "svg", "pre"].first(where: { tag in
                trimmed.range(of: "<\(tag)\\b", options: [.regularExpression, .caseInsensitive]) != nil
                    && trimmed.range(of: "</\(tag)\\b", options: [.regularExpression, .caseInsensitive]) == nil
            }) {
                activeRawHTMLTag = openedRaw
                idx += 1
                continue
            }
            if trimmed.range(of: #"(?i)<(?:style|script|svg|pre)\b"#, options: .regularExpression) != nil {
                idx += 1
                continue
            }

            let candidateLine = trimmed.contains("<") ? stripHTML(trimmed) : trimmed
            if candidateLine.isEmpty || candidateLine.hasPrefix("#") {
                idx += 1
                continue
            }

            // Cloze deletions (`{{c1::answer}}`) also contain `::`, so check Cloze before `:::` and `::`.
            let clozeCards = extractClozeCards(
                from: candidateLine,
                sourcePath: sourcePath,
                sourceTitle: sourceTitle,
                deckTag: deckTag
            )
            if !clozeCards.isEmpty {
                cards.append(contentsOf: clozeCards)
                idx += 1
                continue
            }

            // Bidirectional `:::` must be checked before `::` (outside inline code backticks).
            if let range = findSeparatorOutsideBackticks(":::", in: candidateLine) {
                let front = String(candidateLine[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let back = String(candidateLine[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !front.isEmpty && !back.isEmpty {
                    cards.append(FlashcardItem(
                        id: stableCardID(path: sourcePath, question: front, suffix: "fwd"),
                        sourcePath: sourcePath,
                        sourceTitle: sourceTitle,
                        deckTag: deckTag,
                        question: front,
                        answer: back,
                        isBidirectional: true
                    ))
                    cards.append(FlashcardItem(
                        id: stableCardID(path: sourcePath, question: back, suffix: "rev"),
                        sourcePath: sourcePath,
                        sourceTitle: sourceTitle,
                        deckTag: deckTag,
                        question: back,
                        answer: front,
                        isBidirectional: true
                    ))
                }
                idx += 1
                continue
            }

            // Single-line `::` outside inline code backticks.
            if let range = findSeparatorOutsideBackticks("::", in: candidateLine) {
                let front = String(candidateLine[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let back = String(candidateLine[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !front.isEmpty && !back.isEmpty {
                    cards.append(FlashcardItem(
                        id: stableCardID(path: sourcePath, question: front, suffix: "s"),
                        sourcePath: sourcePath,
                        sourceTitle: sourceTitle,
                        deckTag: deckTag,
                        question: front,
                        answer: back
                    ))
                }
                idx += 1
                continue
            }

            // Multi-line `Question\n?\nAnswer`.
            if idx + 2 < lines.count,
               lines[idx + 1].trimmingCharacters(in: .whitespaces) == "?",
               !candidateLine.isEmpty,
               !candidateLine.hasPrefix("#")
            {
                let question = candidateLine
                var answerLines: [String] = []
                var cursor = idx + 2
                while cursor < lines.count {
                    let ansLine = lines[cursor]
                    let ansTrimmed = ansLine.trimmingCharacters(in: .whitespaces)
                    if ansTrimmed.isEmpty || ansTrimmed == "---" || ansTrimmed.hasPrefix("#") {
                        break
                    }
                    let cleanedAns = ansTrimmed.contains("<") ? stripHTML(ansTrimmed) : ansTrimmed
                    if !cleanedAns.isEmpty {
                        answerLines.append(cleanedAns)
                    }
                    cursor += 1
                }
                let answer = answerLines.joined(separator: "\n")
                if !answer.isEmpty {
                    cards.append(FlashcardItem(
                        id: stableCardID(path: sourcePath, question: question, suffix: "m"),
                        sourcePath: sourcePath,
                        sourceTitle: sourceTitle,
                        deckTag: deckTag,
                        question: question,
                        answer: answer
                    ))
                }
                idx = cursor
                continue
            }

            idx += 1
        }

        return cards
    }

    /// Extracts Image Occlusion flashcards from `.textrasketch` files containing `.occlusion` masks.
    public static func extractOcclusionCards(
        from sketches: [(relativePath: String, title: String, document: SketchDocument)]
    ) -> [FlashcardItem] {
        var result: [FlashcardItem] = []
        for sketch in sketches {
            let masks = sketch.document.elements
                .filter { $0.kind == .occlusion }
                .enumerated()
                .sorted { lhs, rhs in
                    let lIdx = lhs.element.occlusionIndex ?? (lhs.offset + 1)
                    let rIdx = rhs.element.occlusionIndex ?? (rhs.offset + 1)
                    return lIdx < rIdx
                }
            let hideAll = sketch.document.occlusionHideAll ?? true
            let deck = sketch.document.deckTag ?? "flashcards"

            for (offset, pair) in masks.enumerated() {
                let el = pair.element
                let maskNumber = el.occlusionIndex ?? (offset + 1)
                let hintSuffix = el.occlusionHint.flatMap { $0.isEmpty ? nil : " (\($0))" } ?? ""
                let question = "Reveal Occlusion #\(maskNumber)\(hintSuffix) in \(sketch.title)"
                let answer = el.occlusionHint?.isEmpty == false ? el.occlusionHint! : "Occlusion #\(maskNumber)"
                result.append(FlashcardItem(
                    id: "occlusion::\(sketch.relativePath)::\(el.id.uuidString)",
                    sourcePath: sketch.relativePath,
                    sourceTitle: sketch.title,
                    deckTag: deck,
                    question: question,
                    answer: answer,
                    isBidirectional: false,
                    kind: .imageOcclusion(
                        sketchRelativePath: sketch.relativePath,
                        targetElementID: el.id,
                        occlusionIndex: maskNumber,
                        hideAll: hideAll
                    )
                ))
            }
        }
        return result
    }

    /// Normalizes a deck tag to a valid Spaced Repetition root or `#flashcards/...` sub-deck name (without leading `#`).
    public static func normalizedDeckTag(_ deckTag: String) -> String {
        let cleaned = deckTag.trimmingCharacters(in: CharacterSet(charactersIn: "# \t\n")).lowercased()
        if cleaned.isEmpty || flashcardTags.contains(cleaned) {
            return cleaned.isEmpty ? "flashcards" : cleaned
        }
        if flashcardTags.contains(where: { cleaned.hasPrefix("\($0)/") }) {
            return cleaned
        }
        return "flashcards/\(cleaned)"
    }

    /// Appends a formatted flashcard line/block to Markdown and guarantees the deck tag `#flashcards` is present.
    public static func appendFlashcard(
        to existingMarkdown: String,
        cardSyntax: String,
        deckTag: String = "flashcards"
    ) -> String {
        let trimmedCard = cardSyntax.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCard.isEmpty else { return existingMarkdown }

        var body = existingMarkdown
        let lower = body.lowercased()
        let tagToken = normalizedDeckTag(deckTag)

        let hasTag: Bool
        if flashcardTags.contains(tagToken) {
            hasTag = lower.contains("#flashcards") || lower.contains("#cards") || lower.contains("#srs")
        } else {
            hasTag = lower.contains("#\(tagToken)")
        }

        if !hasTag {
            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                body = "#\(tagToken)\n\n"
            } else {
                let sep = body.hasSuffix("\n") ? "\n" : "\n\n"
                body += "\(sep)#\(tagToken)\n\n"
            }
        } else {
            if !body.isEmpty && !body.hasSuffix("\n") {
                body += "\n"
            }
            if !body.isEmpty && !body.hasSuffix("\n\n") {
                body += "\n"
            }
        }

        return body + trimmedCard + "\n"
    }

    private struct ClozeSpan {
        let range: Range<String.Index>
        let group: Int
        let answer: String
        let hint: String?
    }

    private static func extractClozeCards(
        from line: String,
        sourcePath: String,
        sourceTitle: String,
        deckTag: String
    ) -> [FlashcardItem] {
        guard line.contains("{{c"), line.contains("::") else { return [] }
        guard let regex = try? NSRegularExpression(pattern: #"\{\{c(\d+)::([^:}]+)(?:::([^}]+))?\}\}"#) else {
            return []
        }
        let nsLine = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
        guard !matches.isEmpty else { return [] }

        // Compute backtick-protected ranges so code examples like `{{c1::x}}` are ignored.
        var spans: [ClozeSpan] = []
        for match in matches {
            guard !isInsideBackticks(location: match.range.location, in: line),
                  let fullRange = Range(match.range, in: line),
                  let groupRange = Range(match.range(at: 1), in: line),
                  let ansRange = Range(match.range(at: 2), in: line),
                  let groupIdx = Int(line[groupRange]) else {
                continue
            }
            let answer = String(line[ansRange])
            var hint: String?
            if match.range(at: 3).location != NSNotFound,
               let hintRange = Range(match.range(at: 3), in: line) {
                hint = String(line[hintRange])
            }
            spans.append(ClozeSpan(range: fullRange, group: groupIdx, answer: answer, hint: hint))
        }
        guard !spans.isEmpty else { return [] }

        let groups = Array(Set(spans.map(\.group))).sorted()
        var cards: [FlashcardItem] = []

        for group in groups {
            var prompt = ""
            var revealed = ""
            var groupAnswers: [String] = []
            var cursor = line.startIndex

            for span in spans {
                prompt += line[cursor..<span.range.lowerBound]
                revealed += line[cursor..<span.range.lowerBound]
                if span.group == group {
                    let placeholder = span.hint.map { "[\($0)]" } ?? "[...]"
                    prompt += placeholder
                    revealed += "[\(span.answer)]"
                    groupAnswers.append(span.answer)
                } else {
                    prompt += span.answer
                    revealed += span.answer
                }
                cursor = span.range.upperBound
            }
            prompt += line[cursor...]
            revealed += line[cursor...]

            let answerText = groupAnswers.joined(separator: " • ")
            cards.append(FlashcardItem(
                id: stableCardID(path: sourcePath, question: "\(group):\(prompt)", suffix: "c"),
                sourcePath: sourcePath,
                sourceTitle: sourceTitle,
                deckTag: deckTag,
                question: prompt,
                answer: answerText,
                isBidirectional: false,
                kind: .cloze(clozedPrompt: prompt, revealedAnswer: revealed, groupIndex: group)
            ))
        }
        return cards
    }

    private static func isInsideBackticks(location: Int, in text: String) -> Bool {
        var inside = false
        var offset = 0
        for ch in text {
            if offset >= location { break }
            if ch == "`" { inside.toggle() }
            offset += ch.utf16.count
        }
        return inside
    }

    private static func findSeparatorOutsideBackticks(_ separator: String, in text: String) -> Range<String.Index>? {
        var insideBackticks = false
        var idx = text.startIndex
        while idx < text.endIndex {
            if text[idx] == "`" {
                insideBackticks.toggle()
                idx = text.index(after: idx)
                continue
            }
            if !insideBackticks, text[idx...].hasPrefix(separator) {
                let end = text.index(idx, offsetBy: separator.count)
                return idx..<end
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    /// Computes the next SM-2 scheduling state for a card rating.
    public static func review(
        state: SM2ReviewState,
        rating: SM2Rating,
        now: Date = Date()
    ) -> SM2ReviewState {
        let q = rating.qualityScore
        var repetitions = state.repetitions
        var interval = state.intervalDays
        var ef = state.easeFactor

        // SuperMemo SM-2 ease factor update formula.
        let delta = 0.1 - Double(5 - q) * (0.08 + Double(5 - q) * 0.02)
        ef = max(1.3, ef + delta)

        if q < 3 {
            repetitions = 0
            interval = 1
        } else {
            switch repetitions {
            case 0:
                interval = 1
            case 1:
                interval = 6
            default:
                interval = max(1, Int((Double(interval) * ef).rounded()))
            }
            if rating == .easy && repetitions == 0 {
                interval = 4
            } else if rating == .hard && repetitions >= 2 {
                interval = max(1, Int((Double(state.intervalDays) * 1.2).rounded()))
            }
            repetitions += 1
        }

        let nextDate = Calendar.current.date(byAdding: .day, value: interval, to: now) ?? now
        return SM2ReviewState(
            cardID: state.cardID,
            repetitions: repetitions,
            intervalDays: interval,
            easeFactor: ef,
            nextReviewDate: nextDate,
            lastReviewedDate: now
        )
    }

    /// Returns the number of days the given rating would schedule from `state`.
    public static func previewIntervalDays(for state: SM2ReviewState, rating: SM2Rating) -> Int {
        review(state: state, rating: rating, now: Date()).intervalDays
    }

    private static func stableCardID(path: String, question: String, suffix: String) -> String {
        "\(path)::\(suffix)::\(question)"
    }
}

/// Observable store persisting SM-2 flashcard review histories in an external JSON file.
@Observable
public final class SpacedRepetitionStore {
    public private(set) var statesByCardID: [String: SM2ReviewState]
    private let storageURL: URL

    public init(storageURL: URL? = nil) {
        let resolvedURL: URL
        if let storageURL {
            resolvedURL = storageURL
        } else {
            let fm = FileManager.default
            let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            let dir = base.appendingPathComponent("Textra", isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            resolvedURL = dir.appendingPathComponent("flashcards_progress.json")
        }
        self.storageURL = resolvedURL

        if let data = try? Data(contentsOf: resolvedURL),
           let decoded = try? JSONDecoder().decode([String: SM2ReviewState].self, from: data)
        {
            self.statesByCardID = decoded
        } else {
            self.statesByCardID = [:]
        }
    }

    /// Returns existing state or creates a fresh default state due immediately.
    public func state(for card: FlashcardItem) -> SM2ReviewState {
        statesByCardID[card.id] ?? SM2ReviewState(cardID: card.id)
    }

    /// Filters extracted vault flashcards down to those currently due for review.
    public func dueCards(from entries: [IndexedNoteEntry], now: Date = Date()) -> [FlashcardItem] {
        let all = SpacedRepetitionEngine.extractCards(from: entries)
        return dueCards(from: all, now: now)
    }

    /// Filters any arbitrary flashcard list (Markdown + Cloze + Image Occlusion) down to currently due cards.
    public func dueCards(from cards: [FlashcardItem], now: Date = Date()) -> [FlashcardItem] {
        cards.filter { card in
            let cardState = state(for: card)
            return cardState.nextReviewDate <= now
        }
    }

    /// Applies an SM-2 rating to `card` and persists the updated review state.
    @discardableResult
    public func recordReview(card: FlashcardItem, rating: SM2Rating, now: Date = Date()) -> SM2ReviewState {
        let current = state(for: card)
        let updated = SpacedRepetitionEngine.review(state: current, rating: rating, now: now)
        statesByCardID[card.id] = updated
        persist()
        return updated
    }

    /// Clears all saved SM-2 scheduling histories.
    public func resetAll() {
        statesByCardID = [:]
        try? FileManager.default.removeItem(at: storageURL)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(statesByCardID) {
            try? data.write(to: storageURL, options: [.atomic])
        }
    }
}
