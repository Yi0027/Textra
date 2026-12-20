//
//  PeriodicNotesEngine.swift
//  Textra
//
//  Platform-independent Calendar & Periodic Notes engine supporting
//  Daily, Weekly, Monthly, Quarterly, and Yearly notes.
//

import Foundation

/// Supported periodic note granularities.
public nonisolated enum PeriodicGranularity: String, CaseIterable, Identifiable, Sendable {
    case daily
    case weekly
    case monthly
    case quarterly
    case yearly

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        case .quarterly: return "Quarterly"
        case .yearly: return "Yearly"
        }
    }
}

/// Resolved path and default starter content for a periodic note.
public nonisolated struct PeriodicNoteSpec: Equatable, Sendable {
    public let relativePath: String
    public let title: String
    public let templateContent: String
}

/// Computes periodic note paths, starter templates, and monthly calendar activity dots.
public nonisolated enum PeriodicNotesEngine {

    public static func spec(
        for date: Date,
        granularity: PeriodicGranularity,
        dailyFolder: String,
        periodicRootFolder: String = "Periodic"
    ) -> PeriodicNoteSpec {
        let cal = Calendar(identifier: .iso8601)
        let cleanDaily = dailyFolder.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPeriodic = periodicRootFolder.trimmingCharacters(in: .whitespacesAndNewlines)
        let rootPrefix = cleanPeriodic.isEmpty ? "" : "\(cleanPeriodic)/"

        switch granularity {
        case .daily:
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            let title = f.string(from: date)
            let relPath = cleanDaily.isEmpty ? "\(title).md" : "\(cleanDaily)/\(title).md"
            let content = """
            ---
            date: \(title)
            tags: [daily]
            ---

            # \(title)

            ## Focus
            - [ ] 

            ## Notes
            """
            return PeriodicNoteSpec(relativePath: relPath, title: title, templateContent: content)

        case .weekly:
            let weekOfYear = cal.component(.weekOfYear, from: date)
            let yearForWeek = cal.component(.yearForWeekOfYear, from: date)
            let title = String(format: "%04d-W%02d", yearForWeek, weekOfYear)
            let relPath = "\(rootPrefix)Weekly/\(title).md"
            let content = """
            ---
            week: \(title)
            tags: [periodic/weekly]
            ---

            # Week \(title)

            ## Goals
            - [ ] 

            ## Review
            """
            return PeriodicNoteSpec(relativePath: relPath, title: title, templateContent: content)

        case .monthly:
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM"
            let title = f.string(from: date)
            let relPath = "\(rootPrefix)Monthly/\(title).md"
            let content = """
            ---
            month: \(title)
            tags: [periodic/monthly]
            ---

            # Month \(title)

            ## Priorities
            - [ ] 

            ## Highlights
            """
            return PeriodicNoteSpec(relativePath: relPath, title: title, templateContent: content)

        case .quarterly:
            let year = Calendar.current.component(.year, from: date)
            let month = Calendar.current.component(.month, from: date)
            let quarter = ((month - 1) / 3) + 1
            let title = "\(year)-Q\(quarter)"
            let relPath = "\(rootPrefix)Quarterly/\(title).md"
            let content = """
            ---
            quarter: \(title)
            tags: [periodic/quarterly]
            ---

            # Quarter \(title)

            ## Milestones
            - [ ] 

            ## Reflection
            """
            return PeriodicNoteSpec(relativePath: relPath, title: title, templateContent: content)

        case .yearly:
            let year = Calendar.current.component(.year, from: date)
            let title = "\(year)"
            let relPath = "\(rootPrefix)Yearly/\(title).md"
            let content = """
            ---
            year: \(title)
            tags: [periodic/yearly]
            ---

            # Year \(title)

            ## Annual Themes
            - [ ] 

            ## Retrospective
            """
            return PeriodicNoteSpec(relativePath: relPath, title: title, templateContent: content)
        }
    }

    /// Returns the set of day-of-month numbers (1...31) in `monthDate` that already have a Daily Note.
    public static func daysWithNotes(
        inMonth monthDate: Date,
        entries: [IndexedNoteEntry],
        dailyFolder: String
    ) -> Set<Int> {
        let cal = Calendar.current
        let targetYear = cal.component(.year, from: monthDate)
        let targetMonth = cal.component(.month, from: monthDate)
        let prefix = String(format: "%04d-%02d-", targetYear, targetMonth)

        var days: Set<Int> = []
        for entry in entries {
            let matchesFolder = dailyFolder.isEmpty
                || entry.relativePath.hasPrefix("\(dailyFolder)/")
                || entry.title.hasPrefix(prefix)
            if matchesFolder && entry.title.hasPrefix(prefix) {
                let suffix = String(entry.title.dropFirst(prefix.count))
                if let dayNum = Int(suffix.prefix(2)), (1...31).contains(dayNum) {
                    days.insert(dayNum)
                }
            }
        }
        return days
    }
}
