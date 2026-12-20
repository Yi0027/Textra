//
//  ExternalFileConflict.swift
//  Textra
//
//  Value types and helpers for detecting and resolving external disk changes
//  (iCloud Drive, Git, external editors) on open Textra tabs.
//

import Foundation
import CryptoKit

/// Represents an unresolved conflict between in-memory unsaved edits and disk state.
public nonisolated struct ExternalFileConflict: Identifiable, Equatable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public let detectedAt: Date
    public let diskModifiedAt: Date?
    public let isDiskDeleted: Bool
    public let isDiskEncrypted: Bool
    public let diskContentHash: String?

    public init(
        relativePath: String,
        detectedAt: Date = Date(),
        diskModifiedAt: Date? = nil,
        isDiskDeleted: Bool = false,
        isDiskEncrypted: Bool = false,
        diskContentHash: String? = nil
    ) {
        self.relativePath = relativePath
        self.detectedAt = detectedAt
        self.diskModifiedAt = diskModifiedAt
        self.isDiskDeleted = isDiskDeleted
        self.isDiskEncrypted = isDiskEncrypted
        self.diskContentHash = diskContentHash
    }
}

/// Pure helpers for hashing file content and formatting conflict copy paths.
public nonisolated enum ExternalConflictHelper {
    /// Computes lowercase hex SHA-256 digest of raw file bytes.
    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Computes lowercase hex SHA-256 digest of UTF-8 text.
    public static func sha256Hex(ofUTF8 string: String) -> String {
        sha256Hex(of: Data(string.utf8))
    }

    /// Generates a timestamped conflict copy path preserving directory and file extension,
    /// e.g. `Folder/Note (Conflict 2026-12-08 19-45-12).md`.
    public static func conflictCopyPath(for relativePath: String, date: Date = Date()) -> String {
        let nsPath = relativePath as NSString
        let directory = nsPath.deletingLastPathComponent
        let ext = nsPath.pathExtension
        let stem = ((nsPath.lastPathComponent) as NSString).deletingPathExtension

        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let stamp = formatter.string(from: date)

        let baseName = ext.isEmpty
            ? "\(stem) (Conflict \(stamp))"
            : "\(stem) (Conflict \(stamp)).\(ext)"
        if directory.isEmpty {
            return baseName
        }
        return "\(directory)/\(baseName)"
    }
}
