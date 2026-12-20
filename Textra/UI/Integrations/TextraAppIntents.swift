//
//  TextraAppIntents.swift
//  Textra
//
//  Native Apple Shortcuts & Siri AppIntents integration with strict encrypted-note blocking
//  and Vault Visibility enforcement.
//

import Foundation
#if canImport(AppIntents)
import AppIntents

/// Shared weak coordinator bridge allowing AppIntents to drive the live Textra workspace.
@MainActor
public final class TextraWorkspaceBridge {
    public static let shared = TextraWorkspaceBridge()
    public private(set) weak var workspace: WorkspaceState?

    private init() {}

    public func register(_ workspace: WorkspaceState) {
        self.workspace = workspace
    }

    public func requireWorkspace() throws -> WorkspaceState {
        guard let workspace else {
            throw TextraIntentError.workspaceUnavailable
        }
        guard workspace.vaultManager.activeVaultURL != nil else {
            throw TextraIntentError.noActiveVault
        }
        return workspace
    }
}

public nonisolated enum TextraIntentError: Error, CustomLocalizedStringResourceConvertible {
    case workspaceUnavailable
    case noActiveVault
    case noteNotFound(String)
    case encryptedNoteBlocked(String)
    case invalidPath(String)
    case taskNotFound

    public var localizedStringResource: LocalizedStringResource {
        switch self {
        case .workspaceUnavailable:
            return "Textra workspace is not currently active."
        case .noActiveVault:
            return "No Textra vault is currently open."
        case .noteNotFound(let name):
            return "Could not find visible note '\(name)'."
        case .encryptedNoteBlocked(let name):
            return "Access denied: '\(name)' is password-encrypted."
        case .invalidPath(let path):
            return "Invalid or restricted vault path '\(path)'."
        case .taskNotFound:
            return "No matching task item found in the note."
        }
    }
}

// MARK: - 1. Open Note Intent

public struct OpenNoteIntent: AppIntent {
    public static let title: LocalizedStringResource = "Open Note in Textra"
    public static let description = IntentDescription("Opens a visible note in your active Textra vault.")
    public static let openAppWhenRun: Bool = true

    @Parameter(title: "Note Title or Path")
    public var note: String

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let query = note
        let resolved = try await MainActor.run {
            let ws = try TextraWorkspaceBridge.shared.requireWorkspace()
            let path = try ws.resolveVisibleNotePathForIntegration(query: query)
            ws.openNote(relativePath: path)
            return path
        }
        return .result(value: resolved)
    }
}

// MARK: - 2. Create Note Intent

public struct CreateNoteIntent: AppIntent {
    public static let title: LocalizedStringResource = "Create Note in Textra"
    public static let description = IntentDescription("Creates a new Markdown note inside the active Textra vault.")

    @Parameter(title: "Title")
    public var title: String

    @Parameter(title: "Folder (Optional)")
    public var folder: String?

    @Parameter(title: "Initial Content (Optional)")
    public var content: String?

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let noteTitle = title
        let noteFolder = folder
        let noteContent = content
        let createdPath = try await MainActor.run {
            let ws = try TextraWorkspaceBridge.shared.requireWorkspace()
            var sanitizedFolder: String?
            if let noteFolder, !noteFolder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let clean = TextraURLRouter.sanitizeRelativePath(noteFolder) else {
                    throw TextraIntentError.invalidPath(noteFolder)
                }
                sanitizedFolder = clean
            }
            return try ws.createAdditiveNoteForIntegration(
                title: noteTitle,
                folder: sanitizedFolder,
                content: noteContent,
                openNoteInUI: false
            )
        }
        return .result(value: createdPath)
    }
}

// MARK: - 3. Append to Note Intent

public struct AppendToNoteIntent: AppIntent {
    public static let title: LocalizedStringResource = "Append to Note in Textra"
    public static let description = IntentDescription("Appends Markdown text to an existing unencrypted note.")

    @Parameter(title: "Note Title or Path")
    public var note: String

    @Parameter(title: "Text to Append")
    public var text: String

    @Parameter(title: "Under Heading (Optional)")
    public var heading: String?

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let noteQuery = note
        let appendBody = text
        let targetHeading = heading
        let path = try await MainActor.run {
            let ws = try TextraWorkspaceBridge.shared.requireWorkspace()
            let resolved = try ws.resolveVisibleNotePathForIntegration(query: noteQuery)
            try ws.appendTextToUnencryptedNote(relativePath: resolved, text: appendBody, heading: targetHeading, ensureNewline: true)
            return resolved
        }
        return .result(value: path)
    }
}

// MARK: - 4. Append to Daily Note Intent

public struct AppendToDailyNoteIntent: AppIntent {
    public static let title: LocalizedStringResource = "Append to Daily Note"
    public static let description = IntentDescription("Appends a thought, bullet, or task to today's Daily Note.")

    @Parameter(title: "Text to Append")
    public var text: String

    @Parameter(title: "Under Heading (Optional)")
    public var heading: String?

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let appendBody = text
        let targetHeading = heading
        let dailyPath = try await MainActor.run {
            let ws = try TextraWorkspaceBridge.shared.requireWorkspace()
            let path = try ws.vaultManager.openOrCreateDailyNote(
                folderName: ws.settings.dailyNotesFolder,
                syntax: ws.settings.syntaxExtensions
            )
            try ws.appendTextToUnencryptedNote(relativePath: path, text: appendBody, heading: targetHeading, ensureNewline: true)
            return path
        }
        return .result(value: dailyPath)
    }
}

// MARK: - 5. Search Notes Intent

public struct SearchNotesIntent: AppIntent {
    public static let title: LocalizedStringResource = "Search Notes in Textra"
    public static let description = IntentDescription("Searches visible unencrypted notes in your active Textra vault.")

    @Parameter(title: "Query")
    public var query: String

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let searchText = query
        let results: [String] = try await MainActor.run {
            let ws = try TextraWorkspaceBridge.shared.requireWorkspace()
            let vaultID = ws.vaultManager.activeVault?.id.uuidString
            let matches = ws.vaultManager.linkIndex.search(query: searchText, includeEncryptedTitles: false)
                .filter {
                    ws.vaultManager.linkIndex.entriesByPath[$0.relativePath]?.isEncrypted != true
                        && VaultVisibilityMatcher.isRelativePathVisible(
                            $0.relativePath,
                            vaultID: vaultID,
                            config: ws.vaultManager.visibilityConfig
                        )
                }
                .prefix(20)
                .map(\.relativePath)
            return Array(matches)
        }
        return .result(value: results)
    }
}

// MARK: - 6. Toggle Task Intent

public struct ToggleTaskIntent: AppIntent {
    public static let title: LocalizedStringResource = "Toggle Task in Textra Note"
    public static let description = IntentDescription("Checks or unchecks a Markdown task inside an unencrypted note.")

    @Parameter(title: "Note Title or Path")
    public var note: String

    @Parameter(title: "Task Text Match")
    public var taskMatch: String

    public init() {}

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let noteQuery = note
        let taskPattern = taskMatch
        let summary = try await MainActor.run {
            let ws = try TextraWorkspaceBridge.shared.requireWorkspace()
            let path = try ws.resolveVisibleNotePathForIntegration(query: noteQuery)
            return try ws.toggleMatchingTaskForIntegration(relativePath: path, matching: taskPattern)
        }
        return .result(value: summary)
    }
}

// MARK: - Shortcuts Provider

public struct TextraAppShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AppendToDailyNoteIntent(),
            phrases: [
                "Add to my daily note in \(.applicationName)",
                "Log thought in \(.applicationName)"
            ],
            shortTitle: "Log to Daily Note",
            systemImageName: "calendar.badge.plus"
        )
        AppShortcut(
            intent: OpenNoteIntent(),
            phrases: [
                "Open a note in \(.applicationName)"
            ],
            shortTitle: "Open Note",
            systemImageName: "doc.text"
        )
        AppShortcut(
            intent: CreateNoteIntent(),
            phrases: [
                "Create a new note in \(.applicationName)"
            ],
            shortTitle: "Create Note",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: SearchNotesIntent(),
            phrases: [
                "Search notes in \(.applicationName)"
            ],
            shortTitle: "Search Notes",
            systemImageName: "magnifyingglass"
        )
    }
}
#endif
