//
//  WatchSyncModels.swift
//  Textra
//
//  Shared pure-Foundation models for syncing vault snapshots, tasks,
//  image descriptors, and dictated actions between iPhone and Apple Watch.
//

import Foundation

/// Scope of notes synced from the active iPhone vault to Apple Watch.
public nonisolated enum WatchSyncScope: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case activeVault
    case favoritesAndRecent
    case specificFolder

    public var id: String { rawValue }
}

/// Policy for password-encrypted notes when syncing to Apple Watch.
public nonisolated enum WatchLockedNotePolicy: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case showLockedPlaceholder
    case hideCompletely

    public var id: String { rawValue }
}

/// Watch-side image rendering & offline caching mode.
public nonisolated enum WatchImageCacheMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case placeholdersOnly
    case cachedThumbnails

    public var id: String { rawValue }
}

/// Target destination for notes dictated on Apple Watch.
public nonisolated enum WatchCaptureDestination: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case newNote
    case appendDailyNote

    public var id: String { rawValue }
}

/// Lightweight snapshot of a single Markdown note transferred to Apple Watch.
public nonisolated struct WatchNoteSnapshot: Codable, Identifiable, Hashable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public let title: String
    public let folderPath: String
    public let modifiedAt: Date
    public let isBookmarked: Bool
    public let isEncrypted: Bool
    public let isDailyNote: Bool
    public let bodyMarkdown: String?
    public let imageAssetPaths: [String]
    public let openTaskCount: Int
    public let contentHash: String

    public init(
        relativePath: String,
        title: String,
        folderPath: String,
        modifiedAt: Date,
        isBookmarked: Bool,
        isEncrypted: Bool,
        isDailyNote: Bool,
        bodyMarkdown: String?,
        imageAssetPaths: [String],
        openTaskCount: Int,
        contentHash: String
    ) {
        self.relativePath = relativePath
        self.title = title
        self.folderPath = folderPath
        self.modifiedAt = modifiedAt
        self.isBookmarked = isBookmarked
        self.isEncrypted = isEncrypted
        self.isDailyNote = isDailyNote
        self.bodyMarkdown = bodyMarkdown
        self.imageAssetPaths = imageAssetPaths
        self.openTaskCount = openTaskCount
        self.contentHash = contentHash
    }
}

/// Lightweight task item synced to Apple Watch.
public nonisolated struct WatchTaskSnapshot: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let noteRelativePath: String
    public let noteTitle: String
    public let lineNumber: Int
    public let text: String
    public let isCompleted: Bool
    public let dueDateText: String?

    public init(
        id: String,
        noteRelativePath: String,
        noteTitle: String,
        lineNumber: Int,
        text: String,
        isCompleted: Bool,
        dueDateText: String? = nil
    ) {
        self.id = id
        self.noteRelativePath = noteRelativePath
        self.noteTitle = noteTitle
        self.lineNumber = lineNumber
        self.text = text
        self.isCompleted = isCompleted
        self.dueDateText = dueDateText
    }
}

/// Metadata describing an image referenced by synced notes.
public nonisolated struct WatchImageDescriptor: Codable, Identifiable, Hashable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public let sha256Hash: String
    public let byteSize: Int

    public init(relativePath: String, sha256Hash: String, byteSize: Int) {
        self.relativePath = relativePath
        self.sha256Hash = sha256Hash
        self.byteSize = byteSize
    }
}

/// Full offline vault snapshot sent from iPhone to Apple Watch.
public nonisolated struct WatchVaultManifest: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let vaultName: String
    public let syncedAt: Date
    public let dailyNoteRelativePath: String?
    public var notes: [WatchNoteSnapshot]
    public var tasks: [WatchTaskSnapshot]
    public var images: [WatchImageDescriptor]

    public init(
        schemaVersion: Int = WatchVaultManifest.currentSchemaVersion,
        vaultName: String,
        syncedAt: Date = Date(),
        dailyNoteRelativePath: String? = nil,
        notes: [WatchNoteSnapshot],
        tasks: [WatchTaskSnapshot],
        images: [WatchImageDescriptor] = []
    ) {
        self.schemaVersion = schemaVersion
        self.vaultName = vaultName
        self.syncedAt = syncedAt
        self.dailyNoteRelativePath = dailyNoteRelativePath
        self.notes = notes
        self.tasks = tasks
        self.images = images
    }
}

/// Actions sent reliably from Apple Watch back to iPhone.
public nonisolated struct WatchToPhoneAction: Codable, Identifiable, Equatable, Sendable {
    public nonisolated enum Kind: String, Codable, Sendable {
        case createOrAppendNote
        case toggleTask
        case requestSync
    }

    public let id: UUID
    public let kind: Kind
    public let createdAt: Date

    // Fields for createOrAppendNote
    public let destination: WatchCaptureDestination?
    public let suggestedTitle: String?
    public let markdownBody: String?

    // Fields for toggleTask
    public let noteRelativePath: String?
    public let lineNumber: Int?
    public let expectedTaskText: String?
    public let newCompleted: Bool?

    // Fields for requestSync
    public let includeImages: Bool?
    public let knownImageHashes: [String: String]?

    public init(
        id: UUID = UUID(),
        kind: Kind,
        createdAt: Date = Date(),
        destination: WatchCaptureDestination? = nil,
        suggestedTitle: String? = nil,
        markdownBody: String? = nil,
        noteRelativePath: String? = nil,
        lineNumber: Int? = nil,
        expectedTaskText: String? = nil,
        newCompleted: Bool? = nil,
        includeImages: Bool? = nil,
        knownImageHashes: [String: String]? = nil
    ) {
        self.id = id
        self.kind = kind
        self.createdAt = createdAt
        self.destination = destination
        self.suggestedTitle = suggestedTitle
        self.markdownBody = markdownBody
        self.noteRelativePath = noteRelativePath
        self.lineNumber = lineNumber
        self.expectedTaskText = expectedTaskText
        self.newCompleted = newCompleted
        self.includeImages = includeImages
        self.knownImageHashes = knownImageHashes
    }

    public static func createOrAppendNote(
        destination: WatchCaptureDestination,
        suggestedTitle: String?,
        markdownBody: String
    ) -> WatchToPhoneAction {
        WatchToPhoneAction(
            kind: .createOrAppendNote,
            destination: destination,
            suggestedTitle: suggestedTitle,
            markdownBody: markdownBody
        )
    }

    public static func toggleTask(
        noteRelativePath: String,
        lineNumber: Int,
        expectedTaskText: String,
        newCompleted: Bool
    ) -> WatchToPhoneAction {
        WatchToPhoneAction(
            kind: .toggleTask,
            noteRelativePath: noteRelativePath,
            lineNumber: lineNumber,
            expectedTaskText: expectedTaskText,
            newCompleted: newCompleted
        )
    }

    public static func requestSync(
        includeImages: Bool,
        knownImageHashes: [String: String]
    ) -> WatchToPhoneAction {
        WatchToPhoneAction(
            kind: .requestSync,
            includeImages: includeImages,
            knownImageHashes: knownImageHashes
        )
    }
}

/// Compact summary written by TextraWatch for the Watch Complication / Smart Stack widget.
public nonisolated struct WatchWidgetSummary: Codable, Equatable, Sendable {
    public let vaultName: String
    public let openTaskCount: Int
    public let topTaskTitle: String?
    public let noteCount: Int
    public let lastSyncedAt: Date?

    public init(
        vaultName: String = "Textra",
        openTaskCount: Int = 0,
        topTaskTitle: String? = nil,
        noteCount: Int = 0,
        lastSyncedAt: Date? = nil
    ) {
        self.vaultName = vaultName
        self.openTaskCount = openTaskCount
        self.topTaskTitle = topTaskTitle
        self.noteCount = noteCount
        self.lastSyncedAt = lastSyncedAt
    }
}

/// Shared constants across iPhone, Watch app, and Watch Widget extension.
public nonisolated enum WatchSyncConstants {
    public static let appGroupID = "group.io.github.yi0027.Textra.watch"
    public static let widgetSummaryDefaultsKey = "textra.watch.widgetSummary"
    public static let maxThumbnailPixelSize: Int = 400
    public static let thumbnailJPEGQuality: Double = 0.68
    public static let defaultImageCacheBudgetBytes: Int64 = 50 * 1024 * 1024
    public static let defaultMaxSyncedNotes: Int = 200
    public static let favoritesRecentLimit: Int = 30

    public static let wcPayloadKindKey = "textraPayloadKind"
    public static let wcManifestKind = "manifest"
    public static let wcImageKind = "imageThumbnail"
    public static let wcRelativePathKey = "relativePath"
    public static let wcSHA256Key = "sha256"
    public static let wcActionPayloadKey = "textraWatchAction"
    public static let wcContextSummaryKey = "textraSyncContext"
}
