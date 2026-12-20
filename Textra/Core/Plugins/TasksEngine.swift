//
//  TasksEngine.swift
//  Textra
//
//  Platform-independent Tasks Manager engine supporting emoji & Dataview task metadata
//  (due/scheduled/start/done dates, priorities, recurrence), querying, and recurrence generation.
//

import Foundation

/// Priority levels matching Obsidian Tasks conventions.
public nonisolated enum TaskPriority: Int, Codable, Comparable, CaseIterable, Sendable {
    case high = 3
    case medium = 2
    case normal = 1
    case low = 0

    public static func < (lhs: TaskPriority, rhs: TaskPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var displayTitle: String {
        switch self {
        case .high: return "High"
        case .medium: return "Medium"
        case .normal: return "Normal"
        case .low: return "Low"
        }
    }

    public var emojiMarker: String {
        switch self {
        case .high: return "⏫"
        case .medium: return "🔼"
        case .normal: return ""
        case .low: return "🔽"
        }
    }
}

/// Recurrence cadence for repeating tasks.
public nonisolated enum RecurrenceUnit: String, Codable, Hashable, Sendable {
    case day
    case week
    case month
    case year
}

public nonisolated struct TaskRecurrence: Hashable, Sendable {
    public let interval: Int
    public let unit: RecurrenceUnit
    public let rawText: String

    public init(interval: Int, unit: RecurrenceUnit, rawText: String) {
        self.interval = max(1, interval)
        self.unit = unit
        self.rawText = rawText
    }

    /// Computes the next occurrence date starting from `baseDate`.
    public func nextDate(from baseDate: Date, calendar: Calendar = .current) -> Date {
        switch unit {
        case .day:
            return calendar.date(byAdding: .day, value: interval, to: baseDate) ?? baseDate
        case .week:
            return calendar.date(byAdding: .day, value: interval * 7, to: baseDate) ?? baseDate
        case .month:
            return calendar.date(byAdding: .month, value: interval, to: baseDate) ?? baseDate
        case .year:
            return calendar.date(byAdding: .year, value: interval, to: baseDate) ?? baseDate
        }
    }
}

/// Parsed task item extracted from a Markdown checklist line.
public nonisolated struct VaultTask: Identifiable, Hashable, Sendable {
    public var id: String { "\(relativePath):\(lineNumber)" }
    public let relativePath: String
    public let noteTitle: String
    public let lineNumber: Int
    public let rawLine: String
    public let cleanText: String
    public let isCompleted: Bool
    public let dueDate: Date?
    public let scheduledDate: Date?
    public let startDate: Date?
    public let doneDate: Date?
    public let priority: TaskPriority
    public let recurrence: TaskRecurrence?
    public let tags: [String]
}

/// Parses, queries, and toggles Markdown tasks across the entire vault.
public nonisolated enum TasksEngine {

    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Extracts all Markdown task items across indexed notes (ignoring fenced code blocks).
    public static func extractTasks(from entries: [IndexedNoteEntry]) -> [VaultTask] {
        var all: [VaultTask] = []
        for entry in entries {
            all.append(contentsOf: extractTasks(from: entry))
        }
        return all.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted
            }
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            switch (lhs.dueDate, rhs.dueDate) {
            case (.some(let d1), .some(let d2)):
                if d1 != d2 { return d1 < d2 }
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                break
            }
            return lhs.noteTitle.localizedCaseInsensitiveCompare(rhs.noteTitle) == .orderedAscending
        }
    }

    /// Returns pre-extracted tasks for a single indexed note.
    public static func extractTasks(from entry: IndexedNoteEntry) -> [VaultTask] {
        entry.tasks
    }

    /// Extracts all tasks from raw Markdown text at index time.
    public static func extractTasks(
        fromRawText rawText: String,
        relativePath: String,
        noteTitle: String
    ) -> [VaultTask] {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")

        var results: [VaultTask] = []
        var inCodeFence = false
        var activeRawHTMLTag: String?

        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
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
            if let openedRaw = firstUnclosedRawHTMLTag(in: line) {
                activeRawHTMLTag = openedRaw
                continue
            }

            guard let parsed = parseTaskLine(trimmed) else { continue }
            results.append(VaultTask(
                relativePath: relativePath,
                noteTitle: noteTitle,
                lineNumber: idx + 1,
                rawLine: line,
                cleanText: parsed.cleanText,
                isCompleted: parsed.isCompleted,
                dueDate: parsed.dueDate,
                scheduledDate: parsed.scheduledDate,
                startDate: parsed.startDate,
                doneDate: parsed.doneDate,
                priority: parsed.priority,
                recurrence: parsed.recurrence,
                tags: parsed.tags
            ))
        }

        return results
    }

    /// Toggles a task's completion status in raw Markdown text, updating `✅ YYYY-MM-DD`
    /// and generating the next recurring occurrence below the line when applicable.
    public static func toggleTask(_ task: VaultTask, in rawText: String, today: Date = Date()) -> String {
        var lines = rawText.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let idx = task.lineNumber - 1
        guard lines.indices.contains(idx) else { return rawText }

        var line = lines[idx]
        let todayStr = isoFormatter.string(from: today)
        let isHTMLCheckbox = isHTMLCheckboxTaskLine(line)

        if task.isCompleted {
            if isHTMLCheckbox {
                line = setHTMLCheckboxChecked(in: line, checked: false)
            } else if let range = line.range(of: "- [x]") ?? line.range(of: "- [X]") {
                line.replaceSubrange(range, with: "- [ ]")
            } else if let range = line.range(of: "* [x]") ?? line.range(of: "* [X]") {
                line.replaceSubrange(range, with: "* [ ]")
            }
            line = removePattern(#"\s*✅\s*\d{4}-\d{2}-\d{2}"#, from: line)
            lines[idx] = line
        } else {
            if isHTMLCheckbox {
                line = setHTMLCheckboxChecked(in: line, checked: true)
            } else if let range = line.range(of: "- [ ]") {
                line.replaceSubrange(range, with: "- [x]")
            } else if let range = line.range(of: "* [ ]") {
                line.replaceSubrange(range, with: "* [x]")
            }

            if line.range(of: #"✅\s*\d{4}-\d{2}-\d{2}"#, options: .regularExpression) == nil {
                if isHTMLCheckbox {
                    line = insertHTMLDoneDate(todayStr, into: line)
                } else {
                    line += " ✅ \(todayStr)"
                }
            }
            lines[idx] = line

            // Spawn next recurring task immediately below if a recurrence rule is present.
            if let recurrence = task.recurrence {
                let baseDate = task.dueDate ?? today
                let nextDue = recurrence.nextDate(from: baseDate)
                let nextDueStr = isoFormatter.string(from: nextDue)

                var nextLine = lines[idx]
                if isHTMLCheckbox {
                    nextLine = setHTMLCheckboxChecked(in: nextLine, checked: false)
                } else if let range = nextLine.range(of: "- [x]") ?? nextLine.range(of: "- [X]") {
                    nextLine.replaceSubrange(range, with: "- [ ]")
                } else if let range = nextLine.range(of: "* [x]") ?? nextLine.range(of: "* [X]") {
                    nextLine.replaceSubrange(range, with: "* [ ]")
                }
                nextLine = removePattern(#"\s*✅\s*\d{4}-\d{2}-\d{2}"#, from: nextLine)

                if let dueRange = nextLine.range(of: #"📅\s*\d{4}-\d{2}-\d{2}"#, options: .regularExpression) {
                    nextLine.replaceSubrange(dueRange, with: "📅 \(nextDueStr)")
                } else if let dvDueRange = nextLine.range(of: #"\[due::\s*\d{4}-\d{2}-\d{2}\]"#, options: .regularExpression) {
                    nextLine.replaceSubrange(dvDueRange, with: "[due:: \(nextDueStr)]")
                } else if isHTMLCheckbox {
                    nextLine = insertHTMLTextBeforeClosingTag(" 📅 \(nextDueStr)", into: nextLine)
                } else {
                    nextLine += " 📅 \(nextDueStr)"
                }

                lines.insert(nextLine, at: idx + 1)
            }
        }

        return lines.joined(separator: "\n")
    }

    /// Formats a new task line with optional due date, priority, and recurrence.
    public static func formatTaskLine(
        title: String,
        dueDate: Date? = nil,
        priority: TaskPriority = .normal,
        recurrence: String? = nil
    ) -> String {
        var parts = ["- [ ] \(title.trimmingCharacters(in: .whitespacesAndNewlines))"]
        if priority != .normal {
            parts.append(priority.emojiMarker)
        }
        if let rec = recurrence?.trimmingCharacters(in: .whitespacesAndNewlines), !rec.isEmpty {
            parts.append("🔁 \(rec)")
        }
        if let dueDate {
            parts.append("📅 \(isoFormatter.string(from: dueDate))")
        }
        return parts.joined(separator: " ")
    }

    /// Evaluates a ` ```tasks ` query block against the vault's tasks.
    public static func evaluateQuery(_ querySource: String, tasks: [VaultTask], today: Date = Date()) -> [VaultTask] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: today)
        let lines = querySource
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var filtered = tasks
        var limit: Int?
        var sortBy: String?

        for line in lines {
            let lower = line.lowercased()
            if lower == "not done" {
                filtered = filtered.filter { !$0.isCompleted }
            } else if lower == "done" {
                filtered = filtered.filter { $0.isCompleted }
            } else if lower == "has due date" {
                filtered = filtered.filter { $0.dueDate != nil }
            } else if lower == "no due date" {
                filtered = filtered.filter { $0.dueDate == nil }
            } else if lower == "due today" {
                filtered = filtered.filter { task in
                    guard let due = task.dueDate else { return false }
                    return cal.isDate(due, inSameDayAs: todayStart)
                }
            } else if lower == "due before today" {
                filtered = filtered.filter { task in
                    guard let due = task.dueDate else { return false }
                    return cal.startOfDay(for: due) < todayStart
                }
            } else if lower == "due after today" {
                filtered = filtered.filter { task in
                    guard let due = task.dueDate else { return false }
                    return cal.startOfDay(for: due) > todayStart
                }
            } else if lower.hasPrefix("priority is ") {
                let target = String(lower.dropFirst("priority is ".count)).trimmingCharacters(in: .whitespaces)
                filtered = filtered.filter { $0.priority.displayTitle.lowercased() == target }
            } else if lower.hasPrefix("path includes ") {
                let needle = String(line.dropFirst("path includes ".count)).trimmingCharacters(in: .whitespaces)
                filtered = filtered.filter { $0.relativePath.localizedCaseInsensitiveContains(needle) }
            } else if lower.hasPrefix("tag includes ") {
                let needle = String(line.dropFirst("tag includes ".count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "# "))
                filtered = filtered.filter { task in
                    task.tags.contains { $0.localizedCaseInsensitiveContains(needle) }
                }
            } else if lower.hasPrefix("sort by ") {
                sortBy = String(lower.dropFirst("sort by ".count)).trimmingCharacters(in: .whitespaces)
            } else if lower.hasPrefix("limit ") {
                let numStr = String(lower.dropFirst("limit ".count)).trimmingCharacters(in: .whitespaces)
                limit = Int(numStr)
            }
        }

        if let sortBy {
            if sortBy.hasPrefix("due") {
                let desc = sortBy.contains("reverse") || sortBy.contains("desc")
                filtered.sort { lhs, rhs in
                    switch (lhs.dueDate, rhs.dueDate) {
                    case (.some(let d1), .some(let d2)):
                        return desc ? d1 > d2 : d1 < d2
                    case (.some, .none): return true
                    case (.none, .some): return false
                    case (.none, .none): return lhs.noteTitle < rhs.noteTitle
                    }
                }
            } else if sortBy.hasPrefix("priority") {
                filtered.sort { $0.priority > $1.priority }
            }
        }

        if let limit, limit >= 0 {
            return Array(filtered.prefix(limit))
        }
        return filtered
    }

    public static func formatDate(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }

    // MARK: - Private Line Parser

    private struct ParsedTaskLine {
        let isCompleted: Bool
        let cleanText: String
        let dueDate: Date?
        let scheduledDate: Date?
        let startDate: Date?
        let doneDate: Date?
        let priority: TaskPriority
        let recurrence: TaskRecurrence?
        let tags: [String]
    }

    private static let htmlCheckboxInputRegex = try? NSRegularExpression(
        pattern: #"(?i)<input\b(?=[^>]*\btype\s*=\s*(?:"checkbox"|'checkbox'|checkbox\b))[^>]*>"#
    )

    private static func isHTMLCheckboxTaskLine(_ line: String) -> Bool {
        guard let regex = htmlCheckboxInputRegex else { return false }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        return regex.firstMatch(in: line, range: nsRange) != nil
    }

    private static func firstUnclosedRawHTMLTag(in line: String) -> String? {
        for tag in ["script", "style", "pre", "svg"] {
            if line.range(of: "<\(tag)\\b", options: [.regularExpression, .caseInsensitive]) != nil,
               line.range(of: "</\(tag)\\b", options: [.regularExpression, .caseInsensitive]) == nil {
                return tag
            }
        }
        return nil
    }

    private static func setHTMLCheckboxChecked(in line: String, checked: Bool) -> String {
        guard let regex = htmlCheckboxInputRegex else { return line }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: nsRange),
              let tagRange = Range(match.range, in: line) else { return line }

        var tag = String(line[tagRange])
        if checked {
            tag = removePattern(#"\s+checked(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>/]+))?"#, from: tag)
            if tag.hasSuffix("/>") {
                tag.insert(contentsOf: " checked", at: tag.index(tag.endIndex, offsetBy: -2))
            } else if tag.hasSuffix(">") {
                tag.insert(contentsOf: " checked", at: tag.index(before: tag.endIndex))
            }
        } else {
            tag = removePattern(#"\s+checked(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>/]+))?"#, from: tag)
        }
        var updated = line
        updated.replaceSubrange(tagRange, with: tag)
        return updated
    }

    private static func insertHTMLDoneDate(_ todayStr: String, into line: String) -> String {
        insertHTMLTextBeforeClosingTag(" ✅ \(todayStr)", into: line)
    }

    private static func insertHTMLTextBeforeClosingTag(_ suffix: String, into line: String) -> String {
        if let closeRange = line.range(of: #"(?i)\s*</(?:label|li|p|div)>\s*$"#, options: .regularExpression) {
            var updated = line
            updated.insert(contentsOf: suffix, at: closeRange.lowerBound)
            return updated
        }
        return line + suffix
    }

    private static func parseTaskLine(_ trimmed: String) -> ParsedTaskLine? {
        let isCompleted: Bool
        var body: String
        if trimmed.hasPrefix("- [ ]") || trimmed.hasPrefix("* [ ]") {
            isCompleted = false
            body = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        } else if trimmed.hasPrefix("- [x]") || trimmed.hasPrefix("- [X]")
                    || trimmed.hasPrefix("* [x]") || trimmed.hasPrefix("* [X]") {
            isCompleted = true
            body = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        } else if let regex = htmlCheckboxInputRegex,
                  let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
                  let tagRange = Range(match.range, in: trimmed) {
            let inputTag = String(trimmed[tagRange])
            let hasChecked = inputTag.range(of: #"(?i)\bchecked\b(?:\s*=\s*(?:"false"|'false'|false))?"#, options: .regularExpression)
            if let checkedMatch = hasChecked {
                let token = String(inputTag[checkedMatch]).lowercased()
                isCompleted = !token.contains("false")
            } else {
                isCompleted = false
            }
            var remainder = trimmed
            remainder.removeSubrange(tagRange)
            remainder = removePattern(#"<[^>]+>"#, from: remainder)
            body = HTMLDocumentParser.decodeEntities(remainder)
                .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return nil }
        } else {
            return nil
        }

        let dueDate = extractDate(pattern: #"📅\s*(\d{4}-\d{2}-\d{2})"#, in: body)
            ?? extractDate(pattern: #"\[due::\s*(\d{4}-\d{2}-\d{2})\]"#, in: body)
        let scheduledDate = extractDate(pattern: #"⏳\s*(\d{4}-\d{2}-\d{2})"#, in: body)
            ?? extractDate(pattern: #"\[scheduled::\s*(\d{4}-\d{2}-\d{2})\]"#, in: body)
        let startDate = extractDate(pattern: #"🛫\s*(\d{4}-\d{2}-\d{2})"#, in: body)
            ?? extractDate(pattern: #"\[start::\s*(\d{4}-\d{2}-\d{2})\]"#, in: body)
        let doneDate = extractDate(pattern: #"✅\s*(\d{4}-\d{2}-\d{2})"#, in: body)
            ?? extractDate(pattern: #"\[completion::\s*(\d{4}-\d{2}-\d{2})\]"#, in: body)

        var priority: TaskPriority = .normal
        if body.contains("⏫") || body.localizedCaseInsensitiveContains("[priority:: high]") {
            priority = .high
        } else if body.contains("🔼") || body.localizedCaseInsensitiveContains("[priority:: medium]") {
            priority = .medium
        } else if body.contains("🔽") || body.localizedCaseInsensitiveContains("[priority:: low]") {
            priority = .low
        }

        let recurrence = extractRecurrence(in: body)
        let tags = extractTags(in: body)

        // Strip metadata tokens for clean display text
        var clean = body
        let stripPatterns = [
            #"📅\s*\d{4}-\d{2}-\d{2}"#,
            #"⏳\s*\d{4}-\d{2}-\d{2}"#,
            #"🛫\s*\d{4}-\d{2}-\d{2}"#,
            #"✅\s*\d{4}-\d{2}-\d{2}"#,
            #"🔁\s*every\s+\d*\s*(?:day|days|week|weeks|month|months|year|years)"#,
            #"\[(?:due|scheduled|start|completion|priority|repeat)::[^\]]+\]"#,
            #"⏫|🔼|🔽"#
        ]
        for pat in stripPatterns {
            clean = removePattern(pat, from: clean)
        }
        clean = clean
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return ParsedTaskLine(
            isCompleted: isCompleted,
            cleanText: clean.isEmpty ? body : clean,
            dueDate: dueDate,
            scheduledDate: scheduledDate,
            startDate: startDate,
            doneDate: doneDate,
            priority: priority,
            recurrence: recurrence,
            tags: tags
        )
    }

    private static func extractDate(pattern: String, in text: String) -> Date? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              match.numberOfRanges >= 2,
              let swiftRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return isoFormatter.date(from: String(text[swiftRange]))
    }

    private static func extractRecurrence(in text: String) -> TaskRecurrence? {
        let pattern = #"(?:🔁|\[repeat::)\s*(every\s+(\d+\s+)?(day|days|week|weeks|month|months|year|years))(?:\])?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              match.numberOfRanges >= 4,
              let rawRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 3), in: text) else {
            return nil
        }
        let raw = String(text[rawRange]).trimmingCharacters(in: .whitespaces)
        var interval = 1
        if match.range(at: 2).location != NSNotFound,
           let numRange = Range(match.range(at: 2), in: text),
           let parsedNum = Int(text[numRange].trimmingCharacters(in: .whitespaces)) {
            interval = parsedNum
        }

        let unitWord = text[unitRange].lowercased()
        let unit: RecurrenceUnit
        if unitWord.hasPrefix("day") { unit = .day }
        else if unitWord.hasPrefix("week") { unit = .week }
        else if unitWord.hasPrefix("month") { unit = .month }
        else { unit = .year }

        return TaskRecurrence(interval: interval, unit: unit, rawText: raw)
    }

    private static func extractTags(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"(?:^|\s)#([A-Za-z][A-Za-z0-9_/-]*)"#) else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: nsRange).compactMap { match in
            guard match.numberOfRanges >= 2, let r = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[r])
        }
    }

    private static func removePattern(_ pattern: String, from text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: nsRange, withTemplate: "")
    }
}
