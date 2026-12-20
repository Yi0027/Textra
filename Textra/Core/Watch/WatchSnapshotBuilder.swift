//
//  WatchSnapshotBuilder.swift
//  Textra
//
//  Builds filtered, privacy-safe WatchVaultManifest snapshots on iPhone and
//  reconciles incoming Apple Watch task toggles and dictated notes.
//

import Foundation
import CryptoKit

/// Lightweight input record representing a visible vault Markdown note for Watch sync.
public nonisolated struct WatchSnapshotInputNote: Sendable {
    public let relativePath: String
    public let title: String
    public let modifiedAt: Date
    public let isBookmarked: Bool
    public let isDailyNote: Bool
    public let rawMarkdown: String
    public let imagePaths: [String]

    public init(
        relativePath: String,
        title: String,
        modifiedAt: Date,
        isBookmarked: Bool,
        isDailyNote: Bool,
        rawMarkdown: String,
        imagePaths: [String] = []
    ) {
        self.relativePath = relativePath
        self.title = title
        self.modifiedAt = modifiedAt
        self.isBookmarked = isBookmarked
        self.isDailyNote = isDailyNote
        self.rawMarkdown = rawMarkdown
        self.imagePaths = imagePaths
    }
}

/// Pure-Foundation snapshot generator and incoming Watch action reconciler.
public nonisolated enum WatchSnapshotBuilder {

    private static let isoDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Builds a Watch manifest enforcing scope limits and strict encrypted-note privacy.
    public static func buildManifest(
        vaultName: String,
        notes: [WatchSnapshotInputNote],
        dailyNoteRelativePath: String?,
        scope: WatchSyncScope,
        scopeFolder: String,
        lockedPolicy: WatchLockedNotePolicy,
        maxNotes: Int = WatchSyncConstants.defaultMaxSyncedNotes,
        now: Date = Date()
    ) -> WatchVaultManifest {
        let normalizedScopeFolder = scopeFolder
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let scopedCandidates: [WatchSnapshotInputNote] = notes.filter { note in
            let isEncrypted = NoteEncryptionEngine.isEncryptedMarkdown(note.rawMarkdown)
            if isEncrypted && lockedPolicy == .hideCompletely {
                return false
            }

            switch scope {
            case .activeVault:
                return true
            case .favoritesAndRecent:
                return true
            case .specificFolder:
                guard !normalizedScopeFolder.isEmpty else { return true }
                return note.relativePath == normalizedScopeFolder
                    || note.relativePath.hasPrefix(normalizedScopeFolder + "/")
            }
        }

        // Prioritize Daily Note + bookmarked notes, then newest modification date.
        let sorted = scopedCandidates.sorted { lhs, rhs in
            if lhs.isDailyNote != rhs.isDailyNote { return lhs.isDailyNote && !rhs.isDailyNote }
            if lhs.isBookmarked != rhs.isBookmarked { return lhs.isBookmarked && !rhs.isBookmarked }
            if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt > rhs.modifiedAt }
            return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
        }

        let effectiveLimit: Int
        switch scope {
        case .favoritesAndRecent:
            let pinnedCount = sorted.filter { $0.isDailyNote || $0.isBookmarked }.count
            effectiveLimit = max(pinnedCount, min(maxNotes, pinnedCount + WatchSyncConstants.favoritesRecentLimit))
        case .activeVault, .specificFolder:
            effectiveLimit = maxNotes
        }

        let selected = Array(sorted.prefix(max(0, effectiveLimit)))

        var watchNotes: [WatchNoteSnapshot] = []
        var watchTasks: [WatchTaskSnapshot] = []

        for item in selected {
            let isEncrypted = NoteEncryptionEngine.isEncryptedMarkdown(item.rawMarkdown)
            let folderPath: String
            if let slashIdx = item.relativePath.lastIndex(of: "/") {
                folderPath = String(item.relativePath[..<slashIdx])
            } else {
                folderPath = ""
            }

            if isEncrypted {
                // Privacy guarantee: never transmit ciphertext, plaintext, images, or tasks for locked notes.
                watchNotes.append(WatchNoteSnapshot(
                    relativePath: item.relativePath,
                    title: item.title,
                    folderPath: folderPath,
                    modifiedAt: item.modifiedAt,
                    isBookmarked: item.isBookmarked,
                    isEncrypted: true,
                    isDailyNote: item.isDailyNote,
                    bodyMarkdown: nil,
                    imageAssetPaths: [],
                    openTaskCount: 0,
                    contentHash: sha256Hex(Data(item.relativePath.utf8))
                ))
                continue
            }

            let extractedTasks = TasksEngine.extractTasks(
                fromRawText: item.rawMarkdown,
                relativePath: item.relativePath,
                noteTitle: item.title
            )
            let openTasks = extractedTasks.filter { !$0.isCompleted }

            for task in openTasks {
                let dueStr = task.dueDate.map { isoDateFormatter.string(from: $0) }
                watchTasks.append(WatchTaskSnapshot(
                    id: task.id,
                    noteRelativePath: item.relativePath,
                    noteTitle: item.title,
                    lineNumber: task.lineNumber,
                    text: task.cleanText,
                    isCompleted: task.isCompleted,
                    dueDateText: dueStr
                ))
            }

            watchNotes.append(WatchNoteSnapshot(
                relativePath: item.relativePath,
                title: item.title,
                folderPath: folderPath,
                modifiedAt: item.modifiedAt,
                isBookmarked: item.isBookmarked,
                isEncrypted: false,
                isDailyNote: item.isDailyNote,
                bodyMarkdown: item.rawMarkdown,
                imageAssetPaths: item.imagePaths,
                openTaskCount: openTasks.count,
                contentHash: sha256Hex(Data(item.rawMarkdown.utf8))
            ))
        }

        return WatchVaultManifest(
            vaultName: vaultName,
            syncedAt: now,
            dailyNoteRelativePath: dailyNoteRelativePath,
            notes: watchNotes,
            tasks: watchTasks,
            images: []
        )
    }

    /// Extracts local image paths/names referenced inside raw Markdown (`![[img.png]]` or `![alt](path)`).
    public static func extractImageReferences(from rawMarkdown: String) -> [String] {
        guard !NoteEncryptionEngine.isEncryptedMarkdown(rawMarkdown) else { return [] }
        let doc = MarkdownParser.parse(rawMarkdown, syntax: .allEnabled)
        var seen: Set<String> = []
        var ordered: [String] = []

        func appendCandidate(_ target: String) {
            let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  !trimmed.hasPrefix("http://"),
                  !trimmed.hasPrefix("https://"),
                  !trimmed.hasPrefix("data:") else { return }
            let ext = URL(fileURLWithPath: trimmed).pathExtension.lowercased()
            let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "bmp"]
            guard imageExts.contains(ext) else { return }
            if seen.insert(trimmed).inserted {
                ordered.append(trimmed)
            }
        }

        func walkBlocks(_ blocks: [MarkdownBlock]) {
            for block in blocks {
                switch block {
                case .embed(_, let ref, _):
                    appendCandidate(ref.target)
                case .paragraph(_, let inlines, _), .heading(_, _, let inlines, _):
                    walkInlines(inlines)
                case .bulletList(_, let items, _), .orderedList(_, _, let items, _):
                    for item in items {
                        walkInlines(item.inlines)
                    }
                case .taskList(_, let items, _, _):
                    for item in items {
                        walkInlines(item.inlines)
                    }
                case .blockquote(_, let nested, _), .callout(_, _, _, _, _, let nested, _), .details(_, _, _, let nested, _):
                    walkBlocks(nested)
                case .columns(_, let cols, _):
                    for col in cols { walkBlocks(col) }
                case .tabs(_, let sections, _):
                    for sec in sections { walkBlocks(sec.blocks) }
                default:
                    break
                }
            }
        }

        func walkInlines(_ inlines: [MarkdownInline]) {
            for inline in inlines {
                switch inline {
                case .markdownLink(_, let dest):
                    appendCandidate(dest)
                case .wikilink(let ref):
                    appendCandidate(ref.target)
                case .bold(let inner), .italic(let inner), .underline(let inner),
                     .strikethrough(let inner), .highlight(_, let inner),
                     .superscript(let inner), .subscriptText(let inner):
                    walkInlines(inner)
                case .styledHTML(_, _, let children):
                    walkInlines(children)
                default:
                    break
                }
            }
        }

        walkBlocks(doc.blocks)
        return ordered
    }

    /// Safely toggles the requested checkbox line via `TasksEngine`, handling minor line shifts.
    public static func applyTaskToggle(
        in rawMarkdown: String,
        lineNumber: Int,
        expectedText: String,
        newCompleted: Bool,
        today: Date = Date()
    ) -> String? {
        let extracted = TasksEngine.extractTasks(
            fromRawText: rawMarkdown,
            relativePath: "watch-sync.md",
            noteTitle: "Watch Sync"
        )
        let normalizedExpected = expectedText.trimmingCharacters(in: .whitespacesAndNewlines)

        let exactMatch = extracted.first { task in
            task.lineNumber == lineNumber && task.cleanText.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedExpected
        }

        let nearbyMatch = exactMatch ?? extracted
            .filter { abs($0.lineNumber - lineNumber) <= 15 && $0.cleanText.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedExpected }
            .min { abs($0.lineNumber - lineNumber) < abs($1.lineNumber - lineNumber) }

        let fallbackMatch = nearbyMatch ?? extracted.first {
            $0.cleanText.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedExpected && $0.isCompleted != newCompleted
        }

        guard let targetTask = fallbackMatch else { return nil }
        if targetTask.isCompleted == newCompleted {
            return rawMarkdown
        }
        return TasksEngine.toggleTask(targetTask, in: rawMarkdown, today: today)
    }

    /// Formats dictated Markdown content to append cleanly at the bottom of a Daily Note.
    public static func formatDailyNoteAppend(
        existingContent: String,
        dictatedMarkdown: String,
        timestamp: Date = Date()
    ) -> String {
        let trimmedBody = dictatedMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else { return existingContent }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        let stamp = formatter.string(from: timestamp)

        let section = "### \(stamp)\n\(trimmedBody)\n"
        if existingContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return section
        }
        if existingContent.hasSuffix("\n\n") {
            return existingContent + section
        }
        if existingContent.hasSuffix("\n") {
            return existingContent + "\n" + section
        }
        return existingContent + "\n\n" + section
    }

    /// Computes a collision-free note filename (without `.md` extension) inside `Watch Notes/`.
    public static func buildUniqueWatchNoteName(
        suggestedTitle: String,
        existingBasenames: Set<String>,
        date: Date = Date()
    ) -> String {
        let lowerExisting = Set(existingBasenames.map { $0.lowercased() })
        var candidate = suggestedTitle
            .replacingOccurrences(of: "/", with: " ")
            .replacingOccurrences(of: ":", with: " ")
            .replacingOccurrences(of: "\\", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if candidate.isEmpty {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH-mm"
            candidate = "Watch Note \(f.string(from: date))"
        }

        if candidate.lowercased().hasSuffix(".md") {
            candidate = String(candidate.dropLast(3))
        }

        if !lowerExisting.contains(candidate.lowercased()) {
            return candidate
        }

        var suffix = 2
        while suffix < 10_000 {
            let numbered = "\(candidate) \(suffix)"
            if !lowerExisting.contains(numbered.lowercased()) {
                return numbered
            }
            suffix += 1
        }
        return "\(candidate)-\(UUID().uuidString.prefix(6))"
    }

    public static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
