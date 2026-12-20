//
//  EncryptedNoteSessionStore.swift
//  Textra
//
//  Ephemeral, RAM-only session store tracking unlocked encrypted notes, derived AES keys,
//  and inactivity auto-lock timestamps. Never persisted to disk.
//

import Foundation
import CryptoKit
import Observation

/// Active unlocked cryptographic session for a single encrypted Markdown note.
public nonisolated struct UnlockedNoteSession: Sendable {
    public let key: SymmetricKey
    public let salt: Data
    public let iterations: Int
    public var hint: String?
    public let unlockedAt: Date
    public var lastActivityAt: Date

    public init(
        key: SymmetricKey,
        salt: Data,
        iterations: Int,
        hint: String? = nil,
        unlockedAt: Date = Date(),
        lastActivityAt: Date = Date()
    ) {
        self.key = key
        self.salt = salt
        self.iterations = iterations
        self.hint = hint
        self.unlockedAt = unlockedAt
        self.lastActivityAt = lastActivityAt
    }
}

/// Manages RAM-only unlock state for password-encrypted notes across Textra.
@Observable
public final class EncryptedNoteSessionStore {
    private var sessions: [String: UnlockedNoteSession] = [:]

    /// Observable set of vault-relative paths currently unlocked in memory.
    public private(set) var unlockedPaths: Set<String> = []

    public init() {}

    public func unlock(
        relativePath: String,
        key: SymmetricKey,
        salt: Data,
        iterations: Int,
        hint: String? = nil,
        now: Date = Date()
    ) {
        let session = UnlockedNoteSession(
            key: key,
            salt: salt,
            iterations: iterations,
            hint: hint,
            unlockedAt: now,
            lastActivityAt: now
        )
        sessions[relativePath] = session
        unlockedPaths.insert(relativePath)
    }

    public func session(for relativePath: String) -> UnlockedNoteSession? {
        sessions[relativePath]
    }

    public func isUnlocked(_ relativePath: String) -> Bool {
        sessions[relativePath] != nil
    }

    public func touch(_ relativePath: String, now: Date = Date()) {
        guard var session = sessions[relativePath] else { return }
        session.lastActivityAt = now
        sessions[relativePath] = session
    }

    public func lock(_ relativePath: String) {
        sessions.removeValue(forKey: relativePath)
        unlockedPaths.remove(relativePath)
    }

    public func lockAll() {
        sessions.removeAll()
        unlockedPaths.removeAll()
    }

    public func handlePathChange(from oldPath: String, to newPath: String) {
        if let existing = sessions.removeValue(forKey: oldPath) {
            unlockedPaths.remove(oldPath)
            sessions[newPath] = existing
            unlockedPaths.insert(newPath)
        }
        let prefix = oldPath + "/"
        let nestedPaths = sessions.keys.filter { $0.hasPrefix(prefix) }
        for nested in nestedPaths {
            if let existing = sessions.removeValue(forKey: nested) {
                unlockedPaths.remove(nested)
                let suffix = String(nested.dropFirst(oldPath.count))
                let updated = newPath + suffix
                sessions[updated] = existing
                unlockedPaths.insert(updated)
            }
        }
    }

    /// Locks any unlocked sessions whose `lastActivityAt` exceeded `timeoutMinutes` and returns their paths.
    @discardableResult
    public func lockExpiredSessions(timeoutMinutes: Int, now: Date = Date()) -> [String] {
        guard timeoutMinutes > 0 else { return [] }
        let threshold = TimeInterval(timeoutMinutes) * 60.0
        var expired: [String] = []
        for (path, session) in sessions {
            if now.timeIntervalSince(session.lastActivityAt) >= threshold {
                expired.append(path)
            }
        }
        for path in expired {
            lock(path)
        }
        return expired
    }
}
