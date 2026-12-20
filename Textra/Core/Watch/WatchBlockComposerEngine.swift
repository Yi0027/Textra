//
//  WatchBlockComposerEngine.swift
//  Textra
//
//  Pure-Foundation block- and word-level Markdown composer tailored for Apple Watch
//  dictation with a bottom mini-toolbar (Headings, Bold, Italic, Strikethrough, Task).
//

import Foundation

/// Block-level formatting mode inside the Watch dictation composer.
public nonisolated enum WatchBlockStyle: Equatable, Hashable, Codable, Sendable {
    case body
    case heading1
    case heading2
    case heading3
    case task(completed: Bool)

    public var isHeading: Bool {
        switch self {
        case .heading1, .heading2, .heading3: return true
        default: return false
        }
    }

    public var headingLevel: Int? {
        switch self {
        case .heading1: return 1
        case .heading2: return 2
        case .heading3: return 3
        default: return nil
        }
    }

    public var isTask: Bool {
        if case .task = self { return true }
        return false
    }

    public var markdownPrefix: String {
        switch self {
        case .body: return ""
        case .heading1: return "# "
        case .heading2: return "## "
        case .heading3: return "### "
        case .task(let completed): return completed ? "- [x] " : "- [ ] "
        }
    }

    public var toolbarBadgeLabel: String {
        switch self {
        case .heading1: return "H1"
        case .heading2: return "H2"
        case .heading3: return "H3"
        default: return "H"
        }
    }
}

/// Inline emphasis flags applicable to an entire block or individual words.
public nonisolated struct WatchInlineFormatFlags: OptionSet, Hashable, Codable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let bold = WatchInlineFormatFlags(rawValue: 1 << 0)
    public static let italic = WatchInlineFormatFlags(rawValue: 1 << 1)
    public static let strikethrough = WatchInlineFormatFlags(rawValue: 1 << 2)
}

/// A single word token inside a dictated composer block.
public nonisolated struct WatchComposerWord: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var text: String
    public var flags: WatchInlineFormatFlags

    public init(id: UUID = UUID(), text: String, flags: WatchInlineFormatFlags = []) {
        self.id = id
        self.text = text
        self.flags = flags
    }
}

/// One dictated paragraph/block with block style and per-word inline styles.
public nonisolated struct WatchComposerBlock: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var style: WatchBlockStyle
    public var blockFlags: WatchInlineFormatFlags
    public var words: [WatchComposerWord]

    public init(
        id: UUID = UUID(),
        style: WatchBlockStyle = .body,
        blockFlags: WatchInlineFormatFlags = [],
        words: [WatchComposerWord] = []
    ) {
        self.id = id
        self.style = style
        self.blockFlags = blockFlags
        self.words = words
    }

    /// Plain readable text without Markdown syntax tokens.
    public var plainText: String {
        words.map(\.text).joined(separator: " ")
    }

    /// Returns effective inline formatting flags for a specific word in the block.
    public func effectiveFlags(for word: WatchComposerWord) -> WatchInlineFormatFlags {
        blockFlags.union(word.flags)
    }
}

/// Pure-Swift engine managing dictated blocks, word selection, and Markdown export.
public nonisolated struct WatchBlockComposer: Equatable, Sendable {
    public var blocks: [WatchComposerBlock]

    public init(blocks: [WatchComposerBlock] = []) {
        self.blocks = blocks
    }

    public var isEmpty: Bool {
        blocks.allSatisfy { $0.words.isEmpty }
    }

    /// Appends a dictated phrase as a new block (or appends to `blockID` when provided) and returns its block ID.
    @discardableResult
    public mutating func appendDictatedText(_ rawText: String, into blockID: UUID? = nil) -> UUID? {
        let tokens = rawText
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }

        let newWords = tokens.map { WatchComposerWord(text: $0) }
        if let blockID, let idx = blocks.firstIndex(where: { $0.id == blockID }) {
            blocks[idx].words.append(contentsOf: newWords)
            return blockID
        }

        let newBlock = WatchComposerBlock(words: newWords)
        blocks.append(newBlock)
        return newBlock.id
    }

    /// Cycles heading level for the target block: Body -> H1 -> H2 -> H3 -> Body.
    public mutating func cycleHeading(blockID: UUID) {
        guard let idx = blocks.firstIndex(where: { $0.id == blockID }) else { return }
        switch blocks[idx].style {
        case .body, .task:
            blocks[idx].style = .heading1
        case .heading1:
            blocks[idx].style = .heading2
        case .heading2:
            blocks[idx].style = .heading3
        case .heading3:
            blocks[idx].style = .body
        }
    }

    /// Toggles task checkbox prefix (`- [ ] `) for the target block.
    public mutating func toggleTask(blockID: UUID) {
        guard let idx = blocks.firstIndex(where: { $0.id == blockID }) else { return }
        switch blocks[idx].style {
        case .task:
            blocks[idx].style = .body
        default:
            blocks[idx].style = .task(completed: false)
        }
    }

    /// Toggles bold/italic/strikethrough on selected words if any, otherwise across the whole block.
    public mutating func toggleFormat(
        _ flag: WatchInlineFormatFlags,
        blockID: UUID,
        selectedWordIDs: Set<UUID>
    ) {
        guard let idx = blocks.firstIndex(where: { $0.id == blockID }) else { return }
        let blockWordIDs = Set(blocks[idx].words.map(\.id))
        let targetWordIDs = selectedWordIDs.intersection(blockWordIDs)

        if targetWordIDs.isEmpty {
            let currentlyEnabled = blocks[idx].blockFlags.contains(flag)
            if currentlyEnabled {
                blocks[idx].blockFlags.remove(flag)
            } else {
                blocks[idx].blockFlags.insert(flag)
            }
            for wordIdx in blocks[idx].words.indices {
                blocks[idx].words[wordIdx].flags.remove(flag)
            }
        } else {
            // If block-level flag was active, materialize it into individual words before toggling selection.
            if blocks[idx].blockFlags.contains(flag) {
                blocks[idx].blockFlags.remove(flag)
                for wordIdx in blocks[idx].words.indices {
                    blocks[idx].words[wordIdx].flags.insert(flag)
                }
            }
            let selectedAllHaveFlag = blocks[idx].words
                .filter { targetWordIDs.contains($0.id) }
                .allSatisfy { $0.flags.contains(flag) }

            for wordIdx in blocks[idx].words.indices where targetWordIDs.contains(blocks[idx].words[wordIdx].id) {
                if selectedAllHaveFlag {
                    blocks[idx].words[wordIdx].flags.remove(flag)
                } else {
                    blocks[idx].words[wordIdx].flags.insert(flag)
                }
            }
        }
    }

    /// Deletes a block from the composer.
    public mutating func removeBlock(id: UUID) {
        blocks.removeAll { $0.id == id }
    }

    /// Serializes all non-empty blocks into clean Markdown, merging adjacent runs with matching flags.
    public func renderMarkdown() -> String {
        let renderedBlocks = blocks.compactMap { renderBlock($0) }
        return renderedBlocks.joined(separator: "\n\n")
    }

    /// Derives a safe note filename from the first heading or first phrase.
    public func suggestedTitle(fallbackDate: Date = Date()) -> String {
        let preferredBlock = blocks.first(where: { $0.style.isHeading && !$0.words.isEmpty })
            ?? blocks.first(where: { !$0.words.isEmpty })

        if let block = preferredBlock {
            let raw = block.plainText
            let cleaned = raw
                .replacingOccurrences(of: "/", with: " ")
                .replacingOccurrences(of: ":", with: " ")
                .replacingOccurrences(of: "\\", with: " ")
                .replacingOccurrences(of: "|", with: " ")
                .replacingOccurrences(of: "#", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if !cleaned.isEmpty {
                if cleaned.count <= 40 {
                    return cleaned
                }
                let prefix = String(cleaned.prefix(40))
                if let lastSpace = prefix.lastIndex(of: " ") {
                    let wordBounded = String(prefix[..<lastSpace]).trimmingCharacters(in: .whitespaces)
                    if !wordBounded.isEmpty {
                        return wordBounded
                    }
                }
                return prefix
            }
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm"
        return "Watch Note \(formatter.string(from: fallbackDate))"
    }

    private func renderBlock(_ block: WatchComposerBlock) -> String? {
        guard !block.words.isEmpty else { return nil }

        struct Run {
            var flags: WatchInlineFormatFlags
            var words: [String]
        }

        var runs: [Run] = []
        for word in block.words {
            let effective = block.effectiveFlags(for: word)
            if var last = runs.last, last.flags == effective {
                last.words.append(word.text)
                runs[runs.count - 1] = last
            } else {
                runs.append(Run(flags: effective, words: [word.text]))
            }
        }

        let inlineBody = runs.map { run -> String in
            let joined = run.words.joined(separator: " ")
            return wrap(joined, with: run.flags)
        }.joined(separator: " ")

        return block.style.markdownPrefix + inlineBody
    }

    private func wrap(_ text: String, with flags: WatchInlineFormatFlags) -> String {
        var result = text
        if flags.contains(.bold) && flags.contains(.italic) {
            result = "***\(result)***"
        } else if flags.contains(.bold) {
            result = "**\(result)**"
        } else if flags.contains(.italic) {
            result = "*\(result)*"
        }
        if flags.contains(.strikethrough) {
            result = "~~\(result)~~"
        }
        return result
    }
}
