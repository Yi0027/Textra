//
//  VaultModels.swift
//  Textra
//
//  Platform-independent domain models representing vaults, files, links, headings, and search results.
//

import Foundation

/// Persisted metadata for a user-selected vault folder.
public nonisolated struct VaultDescriptor: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var rootPath: String
    public var bookmarkData: Data?
    public var lastOpenedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        rootPath: String,
        bookmarkData: Data? = nil,
        lastOpenedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.rootPath = rootPath
        self.bookmarkData = bookmarkData
        self.lastOpenedAt = lastOpenedAt
    }
}

/// Classification of items inside a vault directory tree.
public nonisolated enum VaultFileKind: String, Codable, Hashable, Sendable {
    case folder
    case markdown
    case canvas
    case sketch
    case image
    case pdf
    case audio
    case other

    public static func classify(url: URL, isDirectory: Bool) -> VaultFileKind {
        if isDirectory { return .folder }
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "md", "markdown":
            return .markdown
        case "canvas":
            return .canvas
        case "textrasketch":
            return .sketch
        case "png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "tiff":
            return .image
        case "pdf":
            return .pdf
        case "m4a", "mp3", "wav", "aac", "caf", "flac", "ogg":
            return .audio
        default:
            return .other
        }
    }
}

/// Recursive file-tree node inside an open vault.
public nonisolated struct VaultNode: Identifiable, Hashable, Sendable {
    public var id: String { relativePath }
    public let name: String
    public let url: URL
    public let relativePath: String
    public let kind: VaultFileKind
    public let modifiedAt: Date?
    public let isEncrypted: Bool
    public var children: [VaultNode]?

    public init(
        name: String,
        url: URL,
        relativePath: String,
        kind: VaultFileKind,
        modifiedAt: Date? = nil,
        isEncrypted: Bool = false,
        children: [VaultNode]? = nil
    ) {
        self.name = name
        self.url = url
        self.relativePath = relativePath
        self.kind = kind
        self.modifiedAt = modifiedAt
        self.isEncrypted = isEncrypted
        self.children = children
    }

    public var displayName: String {
        let lower = name.lowercased()
        if kind == .markdown && lower.hasSuffix(".md") {
            return String(name.dropLast(3))
        }
        if kind == .canvas && lower.hasSuffix(".canvas") {
            return String(name.dropLast(7))
        }
        if kind == .sketch && lower.hasSuffix(".textrasketch") {
            return String(name.dropLast(13))
        }
        return name
    }
}

/// YAML frontmatter value kind.
public nonisolated enum PropertyValueKind: String, Codable, Hashable, Sendable {
    case text
    case number
    case checkbox
    case date
    case list
}

/// Key-value YAML frontmatter property.
public nonisolated struct YAMLProperty: Identifiable, Codable, Hashable, Sendable {
    public var id: String { key }
    public var key: String
    public var value: String
    public var kind: PropertyValueKind

    public init(key: String, value: String, kind: PropertyValueKind = .text) {
        self.key = key
        self.value = value
        self.kind = kind
    }
}

/// Parsed Obsidian-style `[[wikilink]]` or `![[embed]]`.
public nonisolated struct WikilinkReference: Identifiable, Hashable, Sendable {
    public var id: String { "\(lineNumber):\(raw)" }
    public let raw: String
    public let target: String
    public let heading: String?
    public let blockID: String?
    public let alias: String?
    public let isEmbed: Bool
    public let lineNumber: Int

    public init(
        raw: String,
        target: String,
        heading: String? = nil,
        blockID: String? = nil,
        alias: String? = nil,
        isEmbed: Bool = false,
        lineNumber: Int = 1
    ) {
        self.raw = raw
        self.target = target
        self.heading = heading
        self.blockID = blockID
        self.alias = alias
        self.isEmbed = isEmbed
        self.lineNumber = lineNumber
    }

    public var displayText: String {
        if let alias, !alias.isEmpty {
            return alias
        }
        if let heading, !heading.isEmpty {
            return target.isEmpty ? "#\(heading)" : "\(target) > \(heading)"
        }
        return target
    }
}

/// Extracted heading used for the Outline (TOC) panel and anchor navigation.
public nonisolated struct HeadingItem: Identifiable, Hashable, Sendable {
    public var id: String { "\(lineNumber):\(anchor)" }
    public let level: Int
    public let title: String
    public let anchor: String
    public let lineNumber: Int

    public init(level: Int, title: String, anchor: String, lineNumber: Int) {
        self.level = level
        self.title = title
        self.anchor = anchor
        self.lineNumber = lineNumber
    }
}

/// A backlink or unlinked mention pointing to a target note.
public nonisolated struct BacklinkMatch: Identifiable, Hashable, Sendable {
    public var id: String { "\(sourceRelativePath):\(lineNumber):\(isUnlinkedMention)" }
    public let sourceRelativePath: String
    public let sourceTitle: String
    public let lineNumber: Int
    public let snippet: String
    public let isUnlinkedMention: Bool

    public init(
        sourceRelativePath: String,
        sourceTitle: String,
        lineNumber: Int,
        snippet: String,
        isUnlinkedMention: Bool
    ) {
        self.sourceRelativePath = sourceRelativePath
        self.sourceTitle = sourceTitle
        self.lineNumber = lineNumber
        self.snippet = snippet
        self.isUnlinkedMention = isUnlinkedMention
    }
}

/// Search match across the vault.
public nonisolated struct VaultSearchResult: Identifiable, Hashable, Sendable {
    public var id: String { "\(relativePath):\(lineNumber):\(matchedAssetPath ?? ""):\(matchedPageNumber ?? 0)" }
    public let relativePath: String
    public let title: String
    public let lineNumber: Int
    public let snippet: String
    public let matchScore: Int
    public let matchedAssetPath: String?
    public let matchedPageNumber: Int?

    public init(
        relativePath: String,
        title: String,
        lineNumber: Int,
        snippet: String,
        matchScore: Int,
        matchedAssetPath: String? = nil,
        matchedPageNumber: Int? = nil
    ) {
        self.relativePath = relativePath
        self.title = title
        self.lineNumber = lineNumber
        self.snippet = snippet
        self.matchScore = matchScore
        self.matchedAssetPath = matchedAssetPath
        self.matchedPageNumber = matchedPageNumber
    }
}

/// User-bookmarked note path inside a vault.
public nonisolated struct BookmarkItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public var title: String
    public let addedAt: Date

    public init(relativePath: String, title: String, addedAt: Date = Date()) {
        self.relativePath = relativePath
        self.title = title
        self.addedAt = addedAt
    }
}

/// Active note or board state in an editor tab.
public nonisolated struct NoteDocument: Identifiable, Equatable, Sendable {
    public var id: String { relativePath }
    public var url: URL
    public var relativePath: String
    public var title: String
    public var rawText: String
    public var fileKind: VaultFileKind
    public var isEncrypted: Bool
    public var isDirty: Bool
    public var lastSavedAt: Date?

    public init(
        url: URL,
        relativePath: String,
        title: String,
        rawText: String,
        fileKind: VaultFileKind = .markdown,
        isEncrypted: Bool = false,
        isDirty: Bool = false,
        lastSavedAt: Date? = nil
    ) {
        self.url = url
        self.relativePath = relativePath
        self.title = title
        self.rawText = rawText
        self.fileKind = fileKind
        self.isEncrypted = isEncrypted
        self.isDirty = isDirty
        self.lastSavedAt = lastSavedAt
    }
}
