//
//  VaultLinkIndex.swift
//  Textra
//
//  Platform-independent knowledge index backed by SQLite3 FTS5 for wikilinks,
//  backlinks, unlinked mentions, nested tags, outline headings, and Omnisearch ranking.
//

import Foundation
import Observation

/// Snapshot of indexed metadata for a single Markdown file without keeping the full body text in RAM.
public nonisolated struct IndexedNoteEntry: Sendable {
    public let relativePath: String
    public let title: String
    public let isEncrypted: Bool
    public let aliases: [String]
    public let headings: [HeadingItem]
    public let wikilinks: [WikilinkReference]
    public let tags: [String]
    public let frontmatter: [YAMLProperty]
    public let inlineFields: [String: String]
    public let tasks: [VaultTask]
    public let flashcards: [FlashcardItem]

    public init(
        relativePath: String,
        title: String,
        isEncrypted: Bool = false,
        aliases: [String] = [],
        headings: [HeadingItem] = [],
        wikilinks: [WikilinkReference] = [],
        tags: [String] = [],
        frontmatter: [YAMLProperty] = [],
        inlineFields: [String: String] = [:],
        tasks: [VaultTask] = [],
        flashcards: [FlashcardItem] = []
    ) {
        self.relativePath = relativePath
        self.title = title
        self.isEncrypted = isEncrypted
        self.aliases = aliases
        self.headings = headings
        self.wikilinks = wikilinks
        self.tags = tags
        self.frontmatter = frontmatter
        self.inlineFields = inlineFields
        self.tasks = tasks
        self.flashcards = flashcards
    }
}

/// Hierarchical node representing a nested `#parent/child` tag tree.
public nonisolated struct TagTreeNode: Identifiable, Hashable, Sendable {
    public var id: String { fullPath }
    public let name: String
    public let fullPath: String
    public let noteCount: Int
    public let directPaths: [String]
    public let children: [TagTreeNode]

    public init(
        name: String,
        fullPath: String,
        noteCount: Int,
        directPaths: [String],
        children: [TagTreeNode]
    ) {
        self.name = name
        self.fullPath = fullPath
        self.noteCount = noteCount
        self.directPaths = directPaths
        self.children = children
    }
}

/// Maintains the live link graph, outlines, nested tags, and SQLite3 FTS5 search index.
@Observable
public final class VaultLinkIndex {
    public private(set) var entriesByPath: [String: IndexedNoteEntry] = [:]
    nonisolated private let ftsIndex = SQLiteFTSIndex(databaseURL: nil)
    private let rawBodyCache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 24
        return cache
    }()

    public init() {}

    /// Points the FTS5 index at a persistent SQLite database file inside the app's cache folder.
    public func configureSearchDatabase(url: URL?) {
        rawBodyCache.removeAllObjects()
        ftsIndex.configure(databaseURL: url)
    }

    /// Rebuilds the in-memory metadata map and disk-backed FTS5 body store from `[relativePath: rawMarkdownText]`.
    public func rebuild(from notes: [String: String], syntax: SyntaxExtensionSettings) {
        rawBodyCache.removeAllObjects()
        var updated: [String: IndexedNoteEntry] = [:]
        updated.reserveCapacity(notes.count)
        var ftsPayload: [(entry: IndexedNoteEntry, rawText: String)] = []
        ftsPayload.reserveCapacity(notes.count)

        for (relativePath, rawText) in notes {
            let entry = makeEntry(relativePath: relativePath, rawText: rawText, syntax: syntax)
            updated[relativePath] = entry
            if entry.isEncrypted {
                ftsIndex.deleteEmbedding(relativePath: relativePath)
            } else {
                ftsPayload.append((entry: entry, rawText: rawText))
            }
        }
        entriesByPath = updated
        ftsIndex.rebuild(entries: ftsPayload)
    }

    /// Updates or inserts a single note inside the metadata index and FTS5 table.
    public func updateNote(relativePath: String, rawText: String, syntax: SyntaxExtensionSettings) {
        let entry = makeEntry(relativePath: relativePath, rawText: rawText, syntax: syntax)
        entriesByPath[relativePath] = entry
        if entry.isEncrypted {
            rawBodyCache.removeObject(forKey: relativePath as NSString)
            ftsIndex.delete(relativePath: relativePath)
            ftsIndex.deleteEmbedding(relativePath: relativePath)
        } else {
            rawBodyCache.setObject(rawText as NSString, forKey: relativePath as NSString)
            ftsIndex.upsert(entry: entry, rawText: rawText)
        }
    }

    /// Removes a deleted note from the metadata index and FTS5 table.
    public func removeNote(relativePath: String) {
        rawBodyCache.removeObject(forKey: relativePath as NSString)
        entriesByPath.removeValue(forKey: relativePath)
        ftsIndex.delete(relativePath: relativePath)
    }

    /// Stores or replaces an on-device semantic embedding vector for a note.
    nonisolated public func upsertEmbedding(_ embedding: StoredNoteEmbedding) {
        ftsIndex.upsertEmbedding(embedding)
    }

    /// Reads a cached note embedding vector if present.
    nonisolated public func fetchEmbedding(relativePath: String) -> StoredNoteEmbedding? {
        ftsIndex.fetchEmbedding(relativePath: relativePath)
    }

    /// Returns all cached note embeddings stored in the active SQLite database.
    nonisolated public func fetchAllEmbeddings() -> [StoredNoteEmbedding] {
        ftsIndex.fetchAllEmbeddings()
    }

    /// Clears all cached semantic embeddings from SQLite.
    nonisolated public func clearAllEmbeddings() {
        ftsIndex.clearAllEmbeddings()
    }

    /// Returns the raw text of an indexed note on demand from a bounded cache or SQLite.
    public func rawText(for relativePath: String, cacheResult: Bool = true) -> String? {
        let cacheKey = relativePath as NSString
        if let cached = rawBodyCache.object(forKey: cacheKey) {
            return cached as String
        }
        guard let fetched = ftsIndex.fetchBody(relativePath: relativePath) else {
            return nil
        }
        if cacheResult {
            rawBodyCache.setObject(fetched as NSString, forKey: cacheKey)
        }
        return fetched
    }

    /// Resolves a wikilink target (`"My Note"`, `"Folder/My Note"`, or an alias) to a vault relative path.
    public func resolveWikilink(_ rawTarget: String) -> String? {
        let cleaned = rawTarget
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".md", with: "", options: [.caseInsensitive, .anchored, .backwards])
        guard !cleaned.isEmpty else { return nil }

        let lowered = cleaned.lowercased()

        // 1. Exact relative path match (with or without .md).
        if let exact = entriesByPath.keys.first(where: {
            let noExt = $0.hasSuffix(".md") ? String($0.dropLast(3)) : $0
            return $0.lowercased() == lowered || noExt.lowercased() == lowered
        }) {
            return exact
        }

        // 2. Title match (note filename without extension).
        if let byTitle = entriesByPath.values.first(where: { $0.title.lowercased() == lowered }) {
            return byTitle.relativePath
        }

        // 3. YAML frontmatter alias match.
        if let byAlias = entriesByPath.values.first(where: { entry in
            entry.aliases.contains(where: { $0.lowercased() == lowered })
        }) {
            return byAlias.relativePath
        }

        return nil
    }

    /// Returns all outgoing wikilinks from a given note.
    public func outgoingLinks(for relativePath: String) -> [WikilinkReference] {
        entriesByPath[relativePath]?.wikilinks ?? []
    }

    /// Returns headings for the Outline panel.
    public func outline(for relativePath: String) -> [HeadingItem] {
        entriesByPath[relativePath]?.headings ?? []
    }

    /// Returns YAML properties for the Properties Inspector.
    public func frontmatter(for relativePath: String) -> [YAMLProperty] {
        entriesByPath[relativePath]?.frontmatter ?? []
    }

    /// Computes both linked backlinks and unlinked plain-text mentions pointing to `targetRelativePath`.
    public func backlinks(for targetRelativePath: String) -> [BacklinkMatch] {
        guard let targetEntry = entriesByPath[targetRelativePath] else { return [] }
        let candidateNames = ([targetEntry.title] + targetEntry.aliases)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }

        var mentionCandidatePaths: Set<String> = []
        var requiresFullMentionScan = false
        for name in candidateNames {
            let hasSearchableTokens = !name
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .allSatisfy { $0.isEmpty }
            if !hasSearchableTokens {
                requiresFullMentionScan = true
                break
            }
            for hit in ftsIndex.query([name], limit: 2000) {
                mentionCandidatePaths.insert(hit.relativePath)
            }
        }

        var matches: [BacklinkMatch] = []

        for (sourcePath, sourceEntry) in entriesByPath where sourcePath != targetRelativePath {
            let matchingLinks = sourceEntry.wikilinks.filter {
                !$0.target.isEmpty && resolveWikilink($0.target) == targetRelativePath
            }
            let isMentionCandidate = requiresFullMentionScan || mentionCandidatePaths.contains(sourcePath)
            guard !matchingLinks.isEmpty || isMentionCandidate else { continue }

            let body = rawText(for: sourcePath) ?? ""
            let lines = body.components(separatedBy: "\n")

            var linkedLines: Set<Int> = []
            for link in matchingLinks {
                linkedLines.insert(link.lineNumber)
                let snippet = lineSnippet(lines: lines, lineNumber: link.lineNumber)
                matches.append(BacklinkMatch(
                    sourceRelativePath: sourcePath,
                    sourceTitle: sourceEntry.title,
                    lineNumber: link.lineNumber,
                    snippet: snippet,
                    isUnlinkedMention: false
                ))
            }

            if isMentionCandidate {
                for (idx, line) in lines.enumerated() {
                    let lineNumber = idx + 1
                    if linkedLines.contains(lineNumber) { continue }
                    let foundMention = candidateNames.contains { name in
                        line.range(of: name, options: [.caseInsensitive]) != nil
                    }
                    if foundMention {
                        matches.append(BacklinkMatch(
                            sourceRelativePath: sourcePath,
                            sourceTitle: sourceEntry.title,
                            lineNumber: lineNumber,
                            snippet: line.trimmingCharacters(in: .whitespaces),
                            isUnlinkedMention: true
                        ))
                    }
                }
            }
        }

        return matches.sorted { lhs, rhs in
            if lhs.isUnlinkedMention != rhs.isUnlinkedMention {
                return !lhs.isUnlinkedMention
            }
            return lhs.sourceTitle.localizedCaseInsensitiveCompare(rhs.sourceTitle) == .orderedAscending
        }
    }

    /// Aggregates all flat tags across the vault with occurrence counts.
    public func allTags() -> [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for entry in entriesByPath.values {
            for tag in entry.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts.map { (tag: $0.key, count: $0.value) }
            .sorted { $0.count == $1.count ? $0.tag < $1.tag : $0.count > $1.count }
    }

    /// Builds a nested hierarchical tree for `#parent/child/leaf` tags.
    public func nestedTagTree() -> [TagTreeNode] {
        final class MutableNode {
            let name: String
            let fullPath: String
            var directPaths: Set<String> = []
            var allPaths: Set<String> = []
            var children: [String: MutableNode] = [:]

            init(name: String, fullPath: String) {
                self.name = name
                self.fullPath = fullPath
            }
        }

        var roots: [String: MutableNode] = [:]

        for entry in entriesByPath.values {
            for tag in entry.tags {
                let parts = tag.split(separator: "/").map(String.init).filter { !$0.isEmpty }
                guard !parts.isEmpty else { continue }

                var currentMap = roots
                var pathAcc = ""
                var lastNode: MutableNode?

                for (idx, part) in parts.enumerated() {
                    pathAcc = pathAcc.isEmpty ? part : "\(pathAcc)/\(part)"
                    let node = currentMap[part] ?? MutableNode(name: part, fullPath: pathAcc)
                    node.allPaths.insert(entry.relativePath)
                    if idx == parts.count - 1 {
                        node.directPaths.insert(entry.relativePath)
                    }

                    if idx == 0 {
                        roots[part] = node
                    } else if let parent = lastNode {
                        parent.children[part] = node
                    }
                    lastNode = node
                    currentMap = node.children
                }
            }
        }

        func freeze(_ node: MutableNode) -> TagTreeNode {
            let sortedChildren = node.children.values
                .map(freeze)
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            return TagTreeNode(
                name: node.name,
                fullPath: node.fullPath,
                noteCount: node.allPaths.count,
                directPaths: node.directPaths.sorted(),
                children: sortedChildren
            )
        }

        return roots.values
            .map(freeze)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Searches notes using SQLite3 FTS5 BM25 + Omnisearch weighted scoring and operators
    /// (`tag:`, `path:`, `prop:key`, `prop:key=value`, `regex:pattern`, or `isRegex`).
    public func search(
        query: String,
        isRegex: Bool = false,
        caseSensitive: Bool = false,
        useOmnisearchRanking: Bool = true,
        includeEncryptedTitles: Bool = false
    ) -> [VaultSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return entriesByPath.values
                .filter { includeEncryptedTitles || !$0.isEncrypted }
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
                .map { VaultSearchResult(relativePath: $0.relativePath, title: $0.title, lineNumber: 1, snippet: $0.relativePath, matchScore: 10) }
        }

        if isRegex {
            return searchWithRegex(pattern: trimmed, caseSensitive: caseSensitive)
        }

        var requiredTags: [String] = []
        var requiredPath: String?
        var requiredProps: [(key: String, value: String?)] = []
        var regexPattern: String?
        var textTerms: [String] = []

        for token in trimmed.components(separatedBy: .whitespaces) where !token.isEmpty {
            let lower = token.lowercased()
            if lower.hasPrefix("tag:") {
                let tag = String(token.dropFirst(4)).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                if !tag.isEmpty { requiredTags.append(tag.lowercased()) }
            } else if lower.hasPrefix("path:") {
                let p = String(token.dropFirst(5))
                if !p.isEmpty { requiredPath = p.lowercased() }
            } else if lower.hasPrefix("prop:") {
                let body = String(token.dropFirst(5))
                if let eqIdx = body.firstIndex(of: "=") {
                    let k = String(body[..<eqIdx]).trimmingCharacters(in: .whitespaces).lowercased()
                    let v = String(body[body.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces).lowercased()
                    if !k.isEmpty { requiredProps.append((k, v.isEmpty ? nil : v)) }
                } else if !body.isEmpty {
                    requiredProps.append((body.lowercased(), nil))
                }
            } else if lower.hasPrefix("regex:") {
                let pat = String(token.dropFirst(6))
                if !pat.isEmpty { regexPattern = pat }
            } else {
                textTerms.append(token)
            }
        }

        let compiledRegex: NSRegularExpression?
        if let regexPattern {
            var opts: NSRegularExpression.Options = []
            if !caseSensitive { opts.insert(.caseInsensitive) }
            compiledRegex = try? NSRegularExpression(pattern: regexPattern, options: opts)
        } else {
            compiledRegex = nil
        }

        // Gather SQLite3 FTS5 BM25 scores for free-text terms.
        let ftsScores: [String: Double]
        if !textTerms.isEmpty {
            let hits = ftsIndex.query(textTerms)
            ftsScores = Dictionary(hits.map { ($0.relativePath, $0.score) }, uniquingKeysWith: { max($0, $1) })
        } else {
            ftsScores = [:]
        }

        var results: [VaultSearchResult] = []

        for entry in entriesByPath.values {
            if entry.isEncrypted {
                guard includeEncryptedTitles,
                      requiredTags.isEmpty,
                      requiredProps.isEmpty,
                      compiledRegex == nil else {
                    continue
                }
                if let requiredPath, !entry.relativePath.lowercased().contains(requiredPath) {
                    continue
                }
                if textTerms.isEmpty {
                    results.append(VaultSearchResult(
                        relativePath: entry.relativePath,
                        title: entry.title,
                        lineNumber: 1,
                        snippet: entry.relativePath,
                        matchScore: 40
                    ))
                    continue
                }
                let titleCompare = caseSensitive ? entry.title : entry.title.lowercased()
                let matchesTitle = textTerms.allSatisfy { rawTerm in
                    let term = caseSensitive ? rawTerm : rawTerm.lowercased()
                    return titleCompare.contains(term) || (!caseSensitive && fuzzyMatch(term, in: titleCompare))
                }
                if matchesTitle {
                    var score = 40
                    for rawTerm in textTerms {
                        let term = caseSensitive ? rawTerm : rawTerm.lowercased()
                        if titleCompare == term { score += 120 }
                        else if titleCompare.hasPrefix(term) { score += 70 }
                        else if titleCompare.contains(term) { score += 40 }
                    }
                    results.append(VaultSearchResult(
                        relativePath: entry.relativePath,
                        title: entry.title,
                        lineNumber: 1,
                        snippet: "Encrypted Note",
                        matchScore: score
                    ))
                }
                continue
            }

            if let requiredPath, !entry.relativePath.lowercased().contains(requiredPath) {
                continue
            }
            if !requiredTags.isEmpty {
                let entryTagsLower = Set(entry.tags.map { $0.lowercased() })
                let matchesAllTags = requiredTags.allSatisfy { req in
                    entryTagsLower.contains { $0 == req || $0.hasPrefix("\(req)/") }
                }
                if !matchesAllTags { continue }
            }
            if !requiredProps.isEmpty {
                let matchesAllProps = requiredProps.allSatisfy { req in
                    entry.frontmatter.contains { prop in
                        let keyMatch = prop.key.lowercased() == req.key
                        guard keyMatch else { return false }
                        if let expectedVal = req.value {
                            return prop.value.lowercased().contains(expectedVal)
                        }
                        return true
                    }
                }
                if !matchesAllProps { continue }
            }

            if let compiledRegex {
                let entryRawText = rawText(for: entry.relativePath, cacheResult: false) ?? ""
                let range = NSRange(entryRawText.startIndex..<entryRawText.endIndex, in: entryRawText)
                guard let firstMatch = compiledRegex.firstMatch(in: entryRawText, range: range),
                      let swiftRange = Range(firstMatch.range, in: entryRawText) else {
                    continue
                }
                let prefix = entryRawText[..<swiftRange.lowerBound]
                let lineNumber = prefix.filter { $0 == "\n" }.count + 1
                let lines = entryRawText.components(separatedBy: "\n")
                let snippet = lineSnippet(lines: lines, lineNumber: lineNumber)
                results.append(VaultSearchResult(
                    relativePath: entry.relativePath,
                    title: entry.title,
                    lineNumber: lineNumber,
                    snippet: snippet,
                    matchScore: 80
                ))
                continue
            }

            if textTerms.isEmpty {
                results.append(VaultSearchResult(
                    relativePath: entry.relativePath,
                    title: entry.title,
                    lineNumber: 1,
                    snippet: entry.relativePath,
                    matchScore: 50
                ))
                continue
            }

            let titleCompare = caseSensitive ? entry.title : entry.title.lowercased()
            let entryRawText = rawText(for: entry.relativePath, cacheResult: false) ?? ""
            let contentCompare = caseSensitive ? entryRawText : entryRawText.lowercased()
            let aliasesCompare = entry.aliases.map { caseSensitive ? $0 : $0.lowercased() }
            let headingsCompare = entry.headings.map { caseSensitive ? $0.title : $0.title.lowercased() }
            let tagsCompare = entry.tags.map { caseSensitive ? $0 : $0.lowercased() }
            let ftsScore = ftsScores[entry.relativePath] ?? 0

            let matchesAllTerms = textTerms.allSatisfy { rawTerm in
                let term = caseSensitive ? rawTerm : rawTerm.lowercased()
                if titleCompare.contains(term) || contentCompare.contains(term) { return true }
                if ftsScore > 0 { return true }
                if !caseSensitive && fuzzyMatch(term, in: titleCompare) { return true }
                return false
            }
            guard matchesAllTerms else { continue }

            var score = Int(ftsScore.rounded())
            if useOmnisearchRanking {
                for rawTerm in textTerms {
                    let term = caseSensitive ? rawTerm : rawTerm.lowercased()
                    if titleCompare == term { score += 200 }
                    else if titleCompare.hasPrefix(term) { score += 130 }
                    else if titleCompare.contains(term) { score += 80 }
                    else if !caseSensitive && fuzzyMatch(term, in: titleCompare) { score += 35 }

                    if aliasesCompare.contains(where: { $0.contains(term) }) { score += 60 }
                    if headingsCompare.contains(where: { $0.contains(term) }) { score += 45 }
                    if tagsCompare.contains(where: { $0.contains(term) }) { score += 40 }
                    if contentCompare.contains(term) { score += 20 }
                }
            } else {
                score += 20
            }

            let lines = entryRawText.components(separatedBy: "\n")
            var matchedLine = 1
            var snippet = entry.relativePath
            if let firstRaw = textTerms.first {
                let firstTerm = caseSensitive ? firstRaw : firstRaw.lowercased()
                if let lineIdx = lines.firstIndex(where: {
                    let target = caseSensitive ? $0 : $0.lowercased()
                    return target.contains(firstTerm)
                }) {
                    matchedLine = lineIdx + 1
                    snippet = lines[lineIdx].trimmingCharacters(in: .whitespaces)
                }
            }

            results.append(VaultSearchResult(
                relativePath: entry.relativePath,
                title: entry.title,
                lineNumber: matchedLine,
                snippet: snippet,
                matchScore: score
            ))
        }

        return results.sorted { lhs, rhs in
            if lhs.matchScore != rhs.matchScore {
                return lhs.matchScore > rhs.matchScore
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private func searchWithRegex(pattern: String, caseSensitive: Bool) -> [VaultSearchResult] {
        var opts: NSRegularExpression.Options = []
        if !caseSensitive { opts.insert(.caseInsensitive) }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: opts) else {
            return []
        }

        var results: [VaultSearchResult] = []
        for entry in entriesByPath.values where !entry.isEncrypted {
            let entryRawText = rawText(for: entry.relativePath, cacheResult: false) ?? ""
            let nsRange = NSRange(entryRawText.startIndex..<entryRawText.endIndex, in: entryRawText)
            let matches = regex.matches(in: entryRawText, range: nsRange)
            guard let first = matches.first,
                  let swiftRange = Range(first.range, in: entryRawText) else { continue }
            let lineNumber = entryRawText[..<swiftRange.lowerBound].filter { $0 == "\n" }.count + 1
            let lines = entryRawText.components(separatedBy: "\n")
            results.append(VaultSearchResult(
                relativePath: entry.relativePath,
                title: entry.title,
                lineNumber: lineNumber,
                snippet: lineSnippet(lines: lines, lineNumber: lineNumber),
                matchScore: 50 + min(matches.count * 5, 50)
            ))
        }
        return results.sorted { $0.matchScore > $1.matchScore }
    }

    // MARK: - Helpers

    private func makeEntry(relativePath: String, rawText: String, syntax: SyntaxExtensionSettings) -> IndexedNoteEntry {
        let filename = (relativePath as NSString).lastPathComponent
        let title = filename.lowercased().hasSuffix(".md") ? String(filename.dropLast(3)) : filename
        if NoteEncryptionEngine.isEncryptedMarkdown(rawText) {
            return IndexedNoteEntry(
                relativePath: relativePath,
                title: title,
                isEncrypted: true
            )
        }
        let parsed = MarkdownParser.parse(rawText, syntax: syntax)
        let inlineFields = DataviewEngine.extractInlineFields(from: rawText)
        let tasks = TasksEngine.extractTasks(fromRawText: rawText, relativePath: relativePath, noteTitle: title)
        let flashcards = SpacedRepetitionEngine.extractCardsFromEntry(
            rawText: rawText,
            relativePath: relativePath,
            title: title,
            tags: parsed.tags
        )
        return IndexedNoteEntry(
            relativePath: relativePath,
            title: title,
            isEncrypted: false,
            aliases: parsed.aliases,
            headings: parsed.headings,
            wikilinks: parsed.wikilinks,
            tags: parsed.tags,
            frontmatter: parsed.frontmatter,
            inlineFields: inlineFields,
            tasks: tasks,
            flashcards: flashcards
        )
    }

    private func lineSnippet(lines: [String], lineNumber: Int) -> String {
        let idx = lineNumber - 1
        guard lines.indices.contains(idx) else { return "" }
        return lines[idx].trimmingCharacters(in: .whitespaces)
    }

    private func fuzzyMatch(_ needle: String, in haystack: String) -> Bool {
        var needleIdx = needle.startIndex
        for ch in haystack where needleIdx < needle.endIndex {
            if ch == needle[needleIdx] {
                needleIdx = needle.index(after: needleIdx)
            }
        }
        return needleIdx == needle.endIndex
    }
}
