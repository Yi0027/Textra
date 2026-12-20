//
//  FileRecoveryStore.swift
//  Textra
//
//  Platform-independent local snapshot history stored safely inside the app's sandbox
//  cache directory so user vaults stay clean while protecting against accidental edits.
//

import Foundation

/// Origin of a recovery snapshot (user edit vs AI MCP agent edit).
public nonisolated enum SnapshotOrigin: String, Codable, Hashable, Sendable {
    case user
    case ai
}

/// Nature of the mutation recorded by a snapshot.
public nonisolated enum SnapshotActionKind: String, Codable, Hashable, Sendable {
    case modified
    case created
    case deleted
}

/// Optional sidecar metadata persisted beside a snapshot when AI-originated or non-default.
public nonisolated struct SnapshotMetadata: Codable, Hashable, Sendable {
    public let origin: SnapshotOrigin
    public let action: SnapshotActionKind
    public let label: String?

    public init(origin: SnapshotOrigin, action: SnapshotActionKind, label: String? = nil) {
        self.origin = origin
        self.action = action
        self.label = label
    }
}

/// A single saved snapshot of a note, canvas, or sketch file.
public nonisolated struct FileSnapshot: Identifiable, Hashable, Sendable {
    public var id: String { fileURL.path }
    public let relativePath: String
    public let capturedAt: Date
    public let byteSize: Int
    public let fileURL: URL
    public let origin: SnapshotOrigin
    public let action: SnapshotActionKind
    public let label: String?

    public init(
        relativePath: String,
        capturedAt: Date,
        byteSize: Int,
        fileURL: URL,
        origin: SnapshotOrigin = .user,
        action: SnapshotActionKind = .modified,
        label: String? = nil
    ) {
        self.relativePath = relativePath
        self.capturedAt = capturedAt
        self.byteSize = byteSize
        self.fileURL = fileURL
        self.origin = origin
        self.action = action
        self.label = label
    }
}

/// Manages versioned Markdown snapshots per vault and note.
public nonisolated final class FileRecoveryStore {
    private let rootDirectory: URL
    private let fileManager: FileManager
    private let minimumAutoInterval: TimeInterval
    private let maxSnapshotsPerNote: Int

    public init(
        baseCacheDirectory: URL,
        fileManager: FileManager = .default,
        minimumAutoInterval: TimeInterval = 90,
        maxSnapshotsPerNote: Int = 40
    ) {
        self.rootDirectory = baseCacheDirectory.appendingPathComponent("Recovery", isDirectory: true)
        self.fileManager = fileManager
        self.minimumAutoInterval = minimumAutoInterval
        self.maxSnapshotsPerNote = maxSnapshotsPerNote
    }

    /// Captures a snapshot if the content changed and either `force == true` or the throttle interval elapsed.
    @discardableResult
    public func captureSnapshotIfNeeded(
        vaultID: UUID,
        relativePath: String,
        content: String,
        force: Bool = false,
        now: Date = Date(),
        origin: SnapshotOrigin = .user,
        action: SnapshotActionKind = .modified,
        label: String? = nil
    ) -> FileSnapshot? {
        let folder = noteSnapshotFolder(vaultID: vaultID, relativePath: relativePath)
        try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

        let existing = listSnapshots(vaultID: vaultID, relativePath: relativePath)
        if let latest = existing.first {
            if !force && now.timeIntervalSince(latest.capturedAt) < minimumAutoInterval {
                return nil
            }
            if !(force && origin == .ai) && action != .created,
               let latestContent = try? String(contentsOf: latest.fileURL, encoding: .utf8),
               latestContent == content {
                return nil
            }
        }

        var millis = Int64((now.timeIntervalSince1970 * 1000.0).rounded())
        while fileManager.fileExists(atPath: folder.appendingPathComponent("\(millis).md").path) {
            millis += 1
        }
        let snapshotURL = folder.appendingPathComponent("\(millis).md")
        guard (try? content.write(to: snapshotURL, atomically: true, encoding: .utf8)) != nil else {
            return nil
        }

        if origin == .ai || action != .modified || label != nil {
            let meta = SnapshotMetadata(origin: origin, action: action, label: label)
            let metaURL = folder.appendingPathComponent("\(millis).meta.json")
            if let encoded = try? JSONEncoder().encode(meta) {
                try? encoded.write(to: metaURL, options: .atomic)
            }
        }

        let capturedDate = Date(timeIntervalSince1970: Double(millis) / 1000.0)
        let size = content.utf8.count
        let created = FileSnapshot(
            relativePath: relativePath,
            capturedAt: capturedDate,
            byteSize: size,
            fileURL: snapshotURL,
            origin: origin,
            action: action,
            label: label
        )

        pruneOldSnapshots(in: folder)
        return created
    }

    /// Lists all snapshots for a given file sorted newest-first.
    public func listSnapshots(vaultID: UUID, relativePath: String) -> [FileSnapshot] {
        let folder = noteSnapshotFolder(vaultID: vaultID, relativePath: relativePath)
        guard let urls = try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let decoder = JSONDecoder()
        return urls.compactMap { url -> FileSnapshot? in
            guard url.pathExtension == "md" else { return nil }
            let stem = url.deletingPathExtension().lastPathComponent
            guard let millis = Int64(stem) else { return nil }
            let date = Date(timeIntervalSince1970: Double(millis) / 1000.0)
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            let byteSize = values?.fileSize ?? 0
            let metaURL = folder.appendingPathComponent("\(stem).meta.json")
            let meta = (try? Data(contentsOf: metaURL)).flatMap { try? decoder.decode(SnapshotMetadata.self, from: $0) }
            return FileSnapshot(
                relativePath: relativePath,
                capturedAt: date,
                byteSize: byteSize,
                fileURL: url,
                origin: meta?.origin ?? .user,
                action: meta?.action ?? .modified,
                label: meta?.label
            )
        }
        .sorted { $0.capturedAt > $1.capturedAt }
    }

    /// Lists AI-originated snapshots across the entire vault, newest-first.
    public func listAISnapshots(vaultID: UUID, limit: Int = 100) -> [FileSnapshot] {
        let notes = listNotesWithSnapshots(vaultID: vaultID)
        var allAI: [FileSnapshot] = []
        for path in notes {
            let aiSnaps = listSnapshots(vaultID: vaultID, relativePath: path).filter { $0.origin == .ai }
            allAI.append(contentsOf: aiSnaps)
        }
        return Array(allAI.sorted { $0.capturedAt > $1.capturedAt }.prefix(max(0, limit)))
    }

    /// Returns all relative paths in a vault that contain at least one AI-originated snapshot.
    public func pathsWithAISnapshots(vaultID: UUID) -> Set<String> {
        let notes = listNotesWithSnapshots(vaultID: vaultID)
        var result: Set<String> = []
        for path in notes {
            if listSnapshots(vaultID: vaultID, relativePath: path).contains(where: { $0.origin == .ai }) {
                result.insert(path)
            }
        }
        return result
    }

    /// Returns all relative paths in a vault that have at least one saved snapshot.
    public func listNotesWithSnapshots(vaultID: UUID) -> [String] {
        let vaultDir = rootDirectory.appendingPathComponent(vaultID.uuidString, isDirectory: true)
        guard let subdirs = try? fileManager.contentsOfDirectory(
            at: vaultDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var paths: [String] = []
        for dir in subdirs {
            let encoded = dir.lastPathComponent
            if let decoded = decodeRelativePath(encoded) {
                let snaps = listSnapshots(vaultID: vaultID, relativePath: decoded)
                if !snaps.isEmpty {
                    paths.append(decoded)
                }
            }
        }
        return paths.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func readSnapshot(_ snapshot: FileSnapshot) throws -> String {
        try String(contentsOf: snapshot.fileURL, encoding: .utf8)
    }

    /// Permanently deletes all stored recovery snapshots for a single note (e.g. when encrypting it).
    public func purgeSnapshots(vaultID: UUID, relativePath: String) {
        let folder = noteSnapshotFolder(vaultID: vaultID, relativePath: relativePath)
        try? fileManager.removeItem(at: folder)
    }

    /// Computes a lightweight line-level difference count between `current` and `snapshot`.
    public func computeLineDiffSummary(current: String, snapshot: String) -> (added: Int, removed: Int) {
        let currentLines = current.components(separatedBy: "\n")
        let snapshotLines = snapshot.components(separatedBy: "\n")
        let diff = currentLines.difference(from: snapshotLines)
        var added = 0
        var removed = 0
        for change in diff {
            switch change {
            case .insert: added += 1
            case .remove: removed += 1
            }
        }
        return (added, removed)
    }

    // MARK: - Helpers

    private func noteSnapshotFolder(vaultID: UUID, relativePath: String) -> URL {
        let vaultDir = rootDirectory.appendingPathComponent(vaultID.uuidString, isDirectory: true)
        let encoded = encodeRelativePath(relativePath)
        return vaultDir.appendingPathComponent(encoded, isDirectory: true)
    }

    private func encodeRelativePath(_ path: String) -> String {
        let data = Data(path.utf8)
        return data.base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
    }

    private func decodeRelativePath(_ encoded: String) -> String? {
        var base64 = encoded
            .replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "-", with: "+")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func pruneOldSnapshots(in folder: URL) {
        guard let urls = try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }

        let sorted = urls
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }

        if sorted.count > maxSnapshotsPerNote {
            for obsolete in sorted.dropFirst(maxSnapshotsPerNote) {
                let stem = obsolete.deletingPathExtension().lastPathComponent
                let metaURL = folder.appendingPathComponent("\(stem).meta.json")
                try? fileManager.removeItem(at: obsolete)
                try? fileManager.removeItem(at: metaURL)
            }
        }
    }
}
