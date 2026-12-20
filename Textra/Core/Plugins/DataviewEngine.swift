//
//  DataviewEngine.swift
//  Textra
//
//  Platform-independent Dataview & Bases engine supporting inline fields (key:: value),
//  TABLE/LIST/TASK query evaluation, and Folder Database views.
//

import Foundation

public nonisolated enum DataviewQueryKind: Equatable, Sendable {
    case table(columns: [(expression: String, alias: String)])
    case list(expression: String?)
    case task

    public static func == (lhs: DataviewQueryKind, rhs: DataviewQueryKind) -> Bool {
        switch (lhs, rhs) {
        case (.task, .task):
            return true
        case (.list(let l), .list(let r)):
            return l == r
        case (.table(let lc), .table(let rc)):
            return lc.count == rc.count && zip(lc, rc).allSatisfy { $0.expression == $1.expression && $0.alias == $1.alias }
        default:
            return false
        }
    }
}

public nonisolated struct DataviewQuery: Equatable, Sendable {
    public let kind: DataviewQueryKind
    public let fromClause: String?
    public let whereClause: String?
    public let sortField: String?
    public let sortDescending: Bool
    public let limit: Int?
}

public nonisolated struct DataviewTableRow: Identifiable, Hashable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public let title: String
    public let cells: [String]
}

public nonisolated struct DataviewListRow: Identifiable, Hashable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public let title: String
    public let extraValue: String?
}

public nonisolated enum DataviewResult: Equatable, Sendable {
    case table(headers: [String], rows: [DataviewTableRow])
    case list(items: [DataviewListRow])
    case tasks(items: [VaultTask])
}

/// Row model for the Folder Database ("Bases") table and card gallery views.
public nonisolated struct BaseNoteRow: Identifiable, Hashable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public let title: String
    public let folder: String
    public let tags: [String]
    public let properties: [String: String]
}

/// Pure-Swift Dataview & Bases query engine.
public nonisolated enum DataviewEngine {

    /// Extracts `key:: value`, `[key:: value]`, and `(key:: value)` inline fields from raw Markdown and HTML blocks.
    public static func extractInlineFields(from rawText: String) -> [String: String] {
        let lines = rawText.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var fields: [String: String] = [:]
        var inCodeFence = false
        var inFrontmatter = false
        var activeRawHTMLTag: String?

        let bracketRegex = try? NSRegularExpression(pattern: #"[\[\(]([A-Za-z0-9_-]+)::\s*([^\]\)]+)[\]\)]"#)
        let keyRegex = try? NSRegularExpression(pattern: #"^[A-Za-z0-9_-]+$"#)
        let stripTagsRegex = try? NSRegularExpression(pattern: #"<[^>]+>"#)

        func cleanValue(_ raw: String) -> String {
            var val = raw
            if let stripTagsRegex {
                let range = NSRange(val.startIndex..<val.endIndex, in: val)
                val = stripTagsRegex.stringByReplacingMatches(in: val, range: range, withTemplate: "")
            }
            return HTMLDocumentParser.decodeEntities(val)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if idx == 0 && trimmed == "---" {
                inFrontmatter = true
                continue
            }
            if inFrontmatter {
                if trimmed == "---" || trimmed == "..." { inFrontmatter = false }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence { continue }

            if let rawTag = activeRawHTMLTag {
                if line.range(of: "</\(rawTag)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
                    activeRawHTMLTag = nil
                }
                continue
            }
            if let opened = ["script", "style", "pre", "svg"].first(where: { tag in
                line.range(of: "<\(tag)\\b", options: [.regularExpression, .caseInsensitive]) != nil
                    && line.range(of: "</\(tag)\\b", options: [.regularExpression, .caseInsensitive]) == nil
            }) {
                activeRawHTMLTag = opened
                continue
            }
            if line.range(of: #"(?i)<(?:style|script|pre|svg)\b"#, options: .regularExpression) != nil {
                continue
            }

            // 1. Bracketed inline fields: [key:: value] or (key:: value)
            if let bracketRegex {
                let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
                for match in bracketRegex.matches(in: line, range: nsRange) where match.numberOfRanges == 3 {
                    if let kRange = Range(match.range(at: 1), in: line),
                       let vRange = Range(match.range(at: 2), in: line) {
                        let key = String(line[kRange]).trimmingCharacters(in: .whitespaces)
                        let val = cleanValue(String(line[vRange]))
                        if !val.isEmpty {
                            fields[key] = val
                        }
                    }
                }
            }

            // 2. Standalone line field: `key:: value` (also supports HTML-wrapped `<p>key:: value</p>` / `<li>...`)
            var candidate = trimmed
            if candidate.contains("<") {
                candidate = cleanValue(candidate)
            }
            if candidate.hasPrefix("- ") { candidate = String(candidate.dropFirst(2)) }
            if !candidate.contains("["), let sep = candidate.range(of: "::") {
                let key = String(candidate[..<sep.lowerBound]).trimmingCharacters(in: .whitespaces)
                let val = cleanValue(String(candidate[sep.upperBound...]))
                let keyRange = NSRange(key.startIndex..<key.endIndex, in: key)
                if !key.isEmpty,
                   let keyRegex,
                   keyRegex.firstMatch(in: key, range: keyRange) != nil,
                   !val.isEmpty {
                    fields[key] = val
                }
            }
        }

        return fields
    }

    /// Combines YAML frontmatter, pre-extracted inline fields, and `file.*` metadata for a note.
    public static func allFields(for entry: IndexedNoteEntry) -> [String: String] {
        var map = entry.inlineFields
        for prop in entry.frontmatter {
            if map[prop.key] == nil {
                map[prop.key] = prop.value
            }
        }
        let folder = (entry.relativePath as NSString).deletingLastPathComponent
        map["file.name"] = entry.title
        map["file.path"] = entry.relativePath
        map["file.folder"] = folder.isEmpty ? "/" : folder
        map["file.tags"] = entry.tags.map { "#\($0)" }.joined(separator: ", ")
        return map
    }

    /// Parses a ` ```dataview ` query string into a structured `DataviewQuery` (supports both multi-line and single-line queries).
    public static func parseQuery(_ source: String) -> DataviewQuery? {
        let expandedSource = splitInlineClauses(source)
        let lines = expandedSource
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("//") }

        guard let header = lines.first else { return nil }
        let upperHeader = header.uppercased()

        let kind: DataviewQueryKind
        if upperHeader.hasPrefix("TABLE") {
            let rawCols = String(header.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if rawCols.isEmpty {
                kind = .table(columns: [])
            } else {
                let cols = rawCols.components(separatedBy: ",").map { part -> (String, String) in
                    let trimmedPart = part.trimmingCharacters(in: .whitespaces)
                    if let asRange = trimmedPart.range(of: " AS ", options: .caseInsensitive) {
                        let expr = String(trimmedPart[..<asRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                        let alias = String(trimmedPart[asRange.upperBound...])
                            .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                        return (expr, alias)
                    }
                    return (trimmedPart, trimmedPart)
                }
                kind = .table(columns: cols)
            }
        } else if upperHeader.hasPrefix("LIST") {
            let expr = String(header.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            kind = .list(expression: expr.isEmpty ? nil : expr)
        } else if upperHeader.hasPrefix("TASK") {
            kind = .task
        } else {
            return nil
        }

        var fromClause: String?
        var whereClause: String?
        var sortField: String?
        var sortDesc = false
        var limit: Int?

        for line in lines.dropFirst() {
            let upper = line.uppercased()
            if upper.hasPrefix("FROM ") {
                fromClause = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else if upper.hasPrefix("WHERE ") {
                whereClause = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if upper.hasPrefix("SORT ") {
                let rawSort = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                let parts = rawSort.split(separator: " ").map(String.init)
                sortField = parts.first
                sortDesc = parts.last?.uppercased() == "DESC"
            } else if upper.hasPrefix("LIMIT ") {
                let rawLimit = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                limit = Int(rawLimit)
            }
        }

        return DataviewQuery(
            kind: kind,
            fromClause: fromClause,
            whereClause: whereClause,
            sortField: sortField,
            sortDescending: sortDesc,
            limit: limit
        )
    }

    private static func splitInlineClauses(_ source: String) -> String {
        let rawLines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let clauseKeywords = ["FROM", "WHERE", "SORT", "LIMIT"]
        var outputLines: [String] = []

        for line in rawLines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("//") {
                outputLines.append(line)
                continue
            }

            var current = ""
            var inDoubleQuote = false
            var inSingleQuote = false
            var idx = line.startIndex

            while idx < line.endIndex {
                let ch = line[idx]
                if ch == "\"" && !inSingleQuote {
                    inDoubleQuote.toggle()
                    current.append(ch)
                    idx = line.index(after: idx)
                    continue
                }
                if ch == "'" && !inDoubleQuote {
                    inSingleQuote.toggle()
                    current.append(ch)
                    idx = line.index(after: idx)
                    continue
                }

                if !inDoubleQuote && !inSingleQuote,
                   !current.trimmingCharacters(in: .whitespaces).isEmpty,
                   let lastChar = current.last, lastChar.isWhitespace {
                    var matchedKeyword: String?
                    for kw in clauseKeywords {
                        let remaining = line[idx...]
                        if remaining.count > kw.count,
                           remaining.prefix(kw.count).uppercased() == kw {
                            let afterKwIdx = line.index(idx, offsetBy: kw.count)
                            if line[afterKwIdx].isWhitespace {
                                matchedKeyword = kw
                                break
                            }
                        }
                    }
                    if let kw = matchedKeyword {
                        outputLines.append(current.trimmingCharacters(in: .whitespaces))
                        current = kw
                        idx = line.index(idx, offsetBy: kw.count)
                        continue
                    }
                }

                current.append(ch)
                idx = line.index(after: idx)
            }

            let remainder = current.trimmingCharacters(in: .whitespaces)
            if !remainder.isEmpty {
                outputLines.append(remainder)
            }
        }

        return outputLines.joined(separator: "\n")
    }

    /// Evaluates a parsed `DataviewQuery` against indexed vault entries.
    public static func evaluate(_ query: DataviewQuery, entries: [IndexedNoteEntry]) -> DataviewResult {
        let matchingEntries = entries.filter { matchesFrom($0, fromClause: query.fromClause) }

        if case .task = query.kind {
            var tasks = TasksEngine.extractTasks(from: matchingEntries)
            if let whereClause = query.whereClause {
                tasks = tasks.filter { matchesTaskWhere($0, clause: whereClause) }
            }
            if let limit = query.limit, limit >= 0 {
                tasks = Array(tasks.prefix(limit))
            }
            return .tasks(items: tasks)
        }

        var enriched: [(entry: IndexedNoteEntry, fields: [String: String])] = matchingEntries.map {
            ($0, allFields(for: $0))
        }

        if let whereClause = query.whereClause {
            enriched = enriched.filter { matchesWhere(fields: $0.fields, clause: whereClause) }
        }

        if let sortField = query.sortField {
            enriched.sort { lhs, rhs in
                let lv = resolveField(sortField, in: lhs.fields) ?? ""
                let rv = resolveField(sortField, in: rhs.fields) ?? ""
                let cmp = lv.localizedStandardCompare(rv)
                return query.sortDescending ? (cmp == .orderedDescending) : (cmp == .orderedAscending)
            }
        } else {
            enriched.sort { $0.entry.title.localizedCaseInsensitiveCompare($1.entry.title) == .orderedAscending }
        }

        if let limit = query.limit, limit >= 0 {
            enriched = Array(enriched.prefix(limit))
        }

        switch query.kind {
        case .table(let columns):
            let headers = ["Note"] + columns.map(\.alias)
            let rows = enriched.map { item in
                let cells = columns.map { col in
                    resolveField(col.expression, in: item.fields) ?? "—"
                }
                return DataviewTableRow(relativePath: item.entry.relativePath, title: item.entry.title, cells: cells)
            }
            return .table(headers: headers, rows: rows)

        case .list(let expr):
            let items = enriched.map { item in
                let extra = expr.flatMap { resolveField($0, in: item.fields) }
                return DataviewListRow(relativePath: item.entry.relativePath, title: item.entry.title, extraValue: extra)
            }
            return .list(items: items)

        case .task:
            return .tasks(items: [])
        }
    }

    /// Builds a folder-scoped or vault-wide database table for BasesView.
    public static func buildBaseRows(
        folderFilter: String?,
        entries: [IndexedNoteEntry]
    ) -> (columns: [String], rows: [BaseNoteRow]) {
        let filtered = entries.filter { entry in
            guard let folderFilter, !folderFilter.isEmpty else { return true }
            let folder = (entry.relativePath as NSString).deletingLastPathComponent
            return folder == folderFilter || folder.hasPrefix("\(folderFilter)/")
        }

        var propertyKeys: Set<String> = []
        var rows: [BaseNoteRow] = []

        for entry in filtered.sorted(by: { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }) {
            let fields = allFields(for: entry)
            for key in fields.keys where !key.hasPrefix("file.") {
                propertyKeys.insert(key)
            }
            let folder = (entry.relativePath as NSString).deletingLastPathComponent
            rows.append(BaseNoteRow(
                relativePath: entry.relativePath,
                title: entry.title,
                folder: folder.isEmpty ? "/" : folder,
                tags: entry.tags,
                properties: fields
            ))
        }

        return (propertyKeys.sorted(), rows)
    }

    // MARK: - Clause Evaluators

    private static func matchesFrom(_ entry: IndexedNoteEntry, fromClause: String?) -> Bool {
        guard let fromClause, !fromClause.isEmpty else { return true }
        let trimmed = fromClause.trimmingCharacters(in: .whitespaces)

        if trimmed.hasPrefix("#") {
            let targetTag = String(trimmed.dropFirst()).lowercased()
            return entry.tags.contains { tag in
                let lower = tag.lowercased()
                return lower == targetTag || lower.hasPrefix("\(targetTag)/")
            }
        }

        let folderTarget = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if folderTarget.isEmpty { return true }
        let entryFolder = (entry.relativePath as NSString).deletingLastPathComponent
        return entryFolder == folderTarget || entryFolder.hasPrefix("\(folderTarget)/")
    }

    private static func matchesWhere(fields: [String: String], clause: String) -> Bool {
        // Support OR-separated groups containing AND-separated predicates
        let orParts = clause.components(separatedBy: " OR ")
        return orParts.contains { orPart in
            let andParts = orPart.components(separatedBy: " AND ")
            return andParts.allSatisfy { evaluatePredicate($0.trimmingCharacters(in: .whitespaces), fields: fields) }
        }
    }

    private static func evaluatePredicate(_ pred: String, fields: [String: String]) -> Bool {
        let ops = ["!=", ">=", "<=", "=", ">", "<"]
        for op in ops {
            if let range = pred.range(of: op) {
                let lhsKey = String(pred[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let rhsVal = String(pred[range.upperBound...])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                let lhsVal = resolveField(lhsKey, in: fields) ?? ""

                switch op {
                case "=":
                    return lhsVal.caseInsensitiveCompare(rhsVal) == .orderedSame
                case "!=":
                    return lhsVal.caseInsensitiveCompare(rhsVal) != .orderedSame
                case ">":
                    return compareValues(lhsVal, rhsVal) == .orderedDescending
                case "<":
                    return compareValues(lhsVal, rhsVal) == .orderedAscending
                case ">=":
                    let cmp = compareValues(lhsVal, rhsVal)
                    return cmp == .orderedDescending || cmp == .orderedSame
                case "<=":
                    let cmp = compareValues(lhsVal, rhsVal)
                    return cmp == .orderedAscending || cmp == .orderedSame
                default:
                    return false
                }
            }
        }

        if let containsRange = pred.range(of: " contains ", options: .caseInsensitive) {
            let lhsKey = String(pred[..<containsRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            let rhsVal = String(pred[containsRange.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            let lhsVal = resolveField(lhsKey, in: fields) ?? ""
            return lhsVal.localizedCaseInsensitiveContains(rhsVal)
        }

        // Bare truthy field check
        let val = resolveField(pred, in: fields) ?? ""
        return !val.isEmpty && val.lowercased() != "false"
    }

    private static func matchesTaskWhere(_ task: VaultTask, clause: String) -> Bool {
        let lower = clause.lowercased()
        if lower.contains("!completed") { return !task.isCompleted }
        if lower.contains("completed") { return task.isCompleted }
        return true
    }

    private static func resolveField(_ key: String, in fields: [String: String]) -> String? {
        if let exact = fields[key] { return exact }
        return fields.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })?.value
    }

    private static func compareValues(_ a: String, _ b: String) -> ComparisonResult {
        if let da = Double(a), let db = Double(b) {
            if da < db { return .orderedAscending }
            if da > db { return .orderedDescending }
            return .orderedSame
        }
        return a.localizedStandardCompare(b)
    }
}
