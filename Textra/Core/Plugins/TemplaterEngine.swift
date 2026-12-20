//
//  TemplaterEngine.swift
//  Textra
//
//  Platform-independent Templater engine supporting dynamic dates, file metadata,
//  interactive prompt extraction, cursor placement markers, and folder auto-apply rules.
//

import Foundation

/// Interactive prompt detected inside a template (`<% tp.system.prompt("Q", "Default") %>`).
public nonisolated struct TemplatePromptRequest: Identifiable, Hashable, Sendable {
    public var id: String { rawToken }
    public let rawToken: String
    public let promptText: String
    public let defaultValue: String
}

/// Rendered template output and optional cursor offset from `<% tp.file.cursor() %>`.
public nonisolated struct TemplaterRenderResult: Equatable, Sendable {
    public let renderedText: String
    public let cursorOffset: Int?
}

/// Mapping between a vault folder and a template applied automatically on New Note.
public nonisolated struct FolderTemplateRule: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var folderPath: String
    public var templateRelativePath: String

    public init(id: UUID = UUID(), folderPath: String, templateRelativePath: String) {
        self.id = id
        self.folderPath = folderPath
        self.templateRelativePath = templateRelativePath
    }
}

/// Evaluates Obsidian Templater-style `<% ... %>` expressions in pure Swift.
public nonisolated enum TemplaterEngine {

    /// Finds all `<% tp.system.prompt(...) %>` requests inside a template.
    public static func extractPrompts(from template: String) -> [TemplatePromptRequest] {
        let pattern = #"<%\s*tp\.system\.prompt\(\s*\"([^\"]*)\"\s*(?:,\s*\"([^\"]*)\"\s*)?\)\s*%>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(template.startIndex..<template.endIndex, in: template)

        var requests: [TemplatePromptRequest] = []
        var seenTokens: Set<String> = []

        for match in regex.matches(in: template, range: nsRange) {
            guard let fullRange = Range(match.range(at: 0), in: template),
                  let promptRange = Range(match.range(at: 1), in: template) else { continue }
            let rawToken = String(template[fullRange])
            if !seenTokens.insert(rawToken).inserted { continue }

            let promptText = String(template[promptRange])
            let defaultValue: String
            if match.numberOfRanges >= 3,
               match.range(at: 2).location != NSNotFound,
               let defRange = Range(match.range(at: 2), in: template) {
                defaultValue = String(template[defRange])
            } else {
                defaultValue = ""
            }
            requests.append(TemplatePromptRequest(
                rawToken: rawToken,
                promptText: promptText,
                defaultValue: defaultValue
            ))
        }

        return requests
    }

    /// Renders a template with dynamic date math, file context, prompt answers, and cursor detection.
    public static func render(
        _ template: String,
        noteTitle: String,
        folderPath: String,
        promptAnswers: [String: String] = [:],
        now: Date = Date()
    ) -> TemplaterRenderResult {
        var output = template

        // 1. Replace prompt calls first
        for req in extractPrompts(from: template) {
            let answer = promptAnswers[req.rawToken] ?? req.defaultValue
            output = output.replacingOccurrences(of: req.rawToken, with: answer)
        }

        // 2. File variables
        output = replaceRegex(#"<%\s*tp\.file\.title\s*%>"#, in: output, with: noteTitle)
        output = replaceRegex(#"<%\s*tp\.file\.folder\s*%>"#, in: output, with: folderPath.isEmpty ? "/" : folderPath)

        // 3. tp.file.creation_date("format")
        output = replaceMatches(in: output, pattern: #"<%\s*tp\.file\.creation_date\(\s*(?:\"([^\"]*)\")?\s*\)\s*%>"#) { groups in
            let fmt = groups.first.flatMap { $0.isEmpty ? nil : $0 } ?? "yyyy-MM-dd HH:mm"
            return formatDate(now, format: fmt)
        }

        // 4. tp.date.now("format", offsetDays)
        output = replaceMatches(in: output, pattern: #"<%\s*tp\.date\.now\(\s*(?:\"([^\"]*)\")?(?:\s*,\s*(-?\d+))?\s*\)\s*%>"#) { groups in
            let fmt = groups.first.flatMap { $0.isEmpty ? nil : $0 } ?? "yyyy-MM-dd"
            let offset = groups.count > 1 ? (Int(groups[1]) ?? 0) : 0
            let target = Calendar.current.date(byAdding: .day, value: offset, to: now) ?? now
            return formatDate(target, format: fmt)
        }

        // 5. tp.date.tomorrow("format") & tp.date.yesterday("format")
        output = replaceMatches(in: output, pattern: #"<%\s*tp\.date\.tomorrow\(\s*(?:\"([^\"]*)\")?\s*\)\s*%>"#) { groups in
            let fmt = groups.first.flatMap { $0.isEmpty ? nil : $0 } ?? "yyyy-MM-dd"
            let target = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
            return formatDate(target, format: fmt)
        }
        output = replaceMatches(in: output, pattern: #"<%\s*tp\.date\.yesterday\(\s*(?:\"([^\"]*)\")?\s*\)\s*%>"#) { groups in
            let fmt = groups.first.flatMap { $0.isEmpty ? nil : $0 } ?? "yyyy-MM-dd"
            let target = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now
            return formatDate(target, format: fmt)
        }

        // 6. Cursor marker <% tp.file.cursor() %>
        var cursorOffset: Int?
        if let cursorRegex = try? NSRegularExpression(pattern: #"<%\s*tp\.file\.cursor\(\)\s*%>"#),
           let match = cursorRegex.firstMatch(in: output, range: NSRange(output.startIndex..<output.endIndex, in: output)),
           let swiftRange = Range(match.range, in: output) {
            cursorOffset = output.distance(from: output.startIndex, to: swiftRange.lowerBound)
            output.removeSubrange(swiftRange)
        }

        return TemplaterRenderResult(renderedText: output, cursorOffset: cursorOffset)
    }

    /// Finds a matching folder auto-template rule for `folderPath`.
    public static func matchingTemplate(
        forFolder folderPath: String?,
        rules: [FolderTemplateRule]
    ) -> FolderTemplateRule? {
        let cleanFolder = (folderPath ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return rules.first { rule in
            let ruleFolder = rule.folderPath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            return ruleFolder == cleanFolder
        }
    }

    // MARK: - Helpers

    private static func formatDate(_ date: Date, format: String) -> String {
        // Normalize Moment.js tokens (YYYY, DD) into Foundation DateFormatter tokens cleanly.
        let normalized = format
            .replacingOccurrences(of: "YYYY", with: "yyyy")
            .replacingOccurrences(of: "DD", with: "dd")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = normalized
        return f.string(from: date)
    }

    private static func replaceRegex(_ pattern: String, in text: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(
            in: text,
            range: nsRange,
            withTemplate: NSRegularExpression.escapedTemplate(for: replacement)
        )
    }

    private static func replaceMatches(
        in text: String,
        pattern: String,
        transform: ([String]) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var result = text
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
        for match in matches.reversed() {
            guard let fullRange = Range(match.range(at: 0), in: result) else { continue }
            var groups: [String] = []
            for idx in 1..<match.numberOfRanges {
                if match.range(at: idx).location != NSNotFound,
                   let r = Range(match.range(at: idx), in: result) {
                    groups.append(String(result[r]))
                } else {
                    groups.append("")
                }
            }
            let replacement = transform(groups)
            result.replaceSubrange(fullRange, with: replacement)
        }
        return result
    }
}
