//
//  VaultManager.swift
//  Textra
//
//  Platform-independent sandbox-safe Vault manager handling Security-Scoped Bookmarks,
//  file scanning, note CRUD, automatic wikilink updates on rename, and Daily Notes.
//

import Foundation
import Observation

/// Errors surfaced by vault filesystem operations.
public nonisolated enum VaultError: LocalizedError, Sendable {
    case noActiveVault
    case invalidName
    case fileAlreadyExists(String)
    case bookmarkResolutionFailed

    public var errorDescription: String? {
        switch self {
        case .noActiveVault:
            return "No active vault is open."
        case .invalidName:
            return "The provided file or folder name is invalid."
        case .fileAlreadyExists(let name):
            return "An item named '\(name)' already exists."
        case .bookmarkResolutionFailed:
            return "Could not restore sandbox permission for this vault. Please re-open the folder."
        }
    }
}

private nonisolated final class SecurityScopedURLHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var url: URL?

    func matches(_ candidate: URL) -> Bool {
        lock.withLock {
            url?.standardizedFileURL == candidate.standardizedFileURL
        }
    }

    func replace(with nextURL: URL?) {
        let previous: URL? = lock.withLock {
            let old = url
            url = nextURL
            return old
        }
        previous?.stopAccessingSecurityScopedResource()
    }

    func stopAll() {
        replace(with: nil)
    }
}

/// Manages local-first Obsidian-compatible vaults under macOS App Sandbox rules.
@Observable
public final class VaultManager {
    private enum Keys {
        static let activeVaultID = "textra.vaults.activeID"
    }

    private static let ignoredDirectoryNames: Set<String> = [
        ".obsidian", ".textra", ".git", ".Trash", ".DS_Store"
    ]

    private let defaults: UserDefaults
    private let fileManager: FileManager
    private let cacheDirectory: URL
    @ObservationIgnored nonisolated private let securityScopeHolder = SecurityScopedURLHolder()

    public private(set) var savedVaults: [VaultDescriptor] = []
    public private(set) var activeVault: VaultDescriptor?
    public private(set) var activeVaultURL: URL?
    public private(set) var rootNodes: [VaultNode] = []
    public private(set) var hiddenItems: [HiddenVaultItem] = []
    public var visibilityConfig: VaultVisibilityConfig = VaultVisibilityConfig()
    public private(set) var bookmarks: [BookmarkItem] = []
    public let linkIndex = VaultLinkIndex()
    public let recoveryStore: FileRecoveryStore
    /// Invoked immediately before Textra writes/moves/deletes a vault-relative path so file watchers can suppress self-writes.
    public var onBeforeInternalWrite: ((String) -> Void)?

    public init(
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default,
        cacheDirectoryOverride: URL? = nil
    ) {
        self.defaults = defaults
        self.fileManager = fileManager
        let resolvedCache: URL
        if let cacheDirectoryOverride {
            resolvedCache = cacheDirectoryOverride
        } else {
            let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            resolvedCache = base.appendingPathComponent("Textra", isDirectory: true)
        }
        try? fileManager.createDirectory(at: resolvedCache, withIntermediateDirectories: true)
        self.cacheDirectory = resolvedCache
        self.recoveryStore = FileRecoveryStore(baseCacheDirectory: resolvedCache, fileManager: fileManager)
        loadSavedVaults()
    }

    deinit {
        securityScopeHolder.stopAll()
    }

    /// File path of the active vault's SQLite index database inside the app's cache folder.
    public var indexDatabaseURL: URL? {
        guard let vaultID = activeVault?.id else { return nil }
        return internalCacheDirectory
            .appendingPathComponent("Indexes", isDirectory: true)
            .appendingPathComponent("\(vaultID.uuidString).sqlite")
    }

    /// Sandbox-local cache directory (`Application Support/Textra/` or override) for internal metadata.
    public var internalCacheDirectory: URL {
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        return cacheDirectory
    }

    // MARK: - Vault Lifecycle & Security-Scoped Bookmarks

    /// Restores the last active vault on startup if bookmark access succeeds.
    public func restoreLastActiveVault(syntax: SyntaxExtensionSettings) {
        guard let rawID = defaults.string(forKey: Keys.activeVaultID),
              let uuid = UUID(uuidString: rawID),
              let descriptor = savedVaults.first(where: { $0.id == uuid }) else {
            return
        }
        try? openSavedVault(descriptor, syntax: syntax)
    }

    /// Opens a user-selected directory URL (e.g. from NSOpenPanel or UIDocumentPicker) and stores a security-scoped bookmark.
    public func openVault(at url: URL, syntax: SyntaxExtensionSettings) throws {
        activateSecurityScope(for: url)
        var bookmarkData: Data?
        #if os(macOS)
        bookmarkData = try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        #else
        bookmarkData = try? url.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        #endif

        let standardizedPath = url.standardizedFileURL.path
        let descriptor: VaultDescriptor
        if var existing = savedVaults.first(where: { $0.rootPath == standardizedPath }) {
            existing.bookmarkData = bookmarkData ?? existing.bookmarkData
            existing.lastOpenedAt = Date()
            descriptor = existing
            upsertVaultDescriptor(existing)
        } else {
            let created = VaultDescriptor(
                name: url.lastPathComponent,
                rootPath: standardizedPath,
                bookmarkData: bookmarkData
            )
            descriptor = created
            upsertVaultDescriptor(created)
        }

        activeVault = descriptor
        activeVaultURL = url
        defaults.set(descriptor.id.uuidString, forKey: Keys.activeVaultID)
        let dbURL = internalCacheDirectory
            .appendingPathComponent("Indexes", isDirectory: true)
            .appendingPathComponent("\(descriptor.id.uuidString).sqlite")
        linkIndex.configureSearchDatabase(url: dbURL)
        loadBookmarks(for: descriptor.id)
        refreshTreeAndIndex(syntax: syntax)
    }

    #if os(iOS)
    /// App Documents directory exposed in iOS Files ("On My iPhone/iPad -> Textra").
    public var defaultLocalVaultsDirectory: URL {
        let base = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first ?? fileManager.temporaryDirectory
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// Creates a new local Vault subfolder inside the app's Files-visible Documents directory and opens it.
    @discardableResult
    public func createLocalVault(named rawName: String, syntax: SyntaxExtensionSettings) throws -> URL {
        let badChars = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = rawName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: badChars)
            .joined(separator: "-")
        let folderName = cleaned.isEmpty ? "Textra Vault" : cleaned
        var targetURL = defaultLocalVaultsDirectory.appendingPathComponent(folderName, isDirectory: true)
        if fileManager.fileExists(atPath: targetURL.path) {
            var suffix = 2
            while fileManager.fileExists(atPath: defaultLocalVaultsDirectory.appendingPathComponent("\(folderName) \(suffix)", isDirectory: true).path) {
                suffix += 1
            }
            targetURL = defaultLocalVaultsDirectory.appendingPathComponent("\(folderName) \(suffix)", isDirectory: true)
        }
        try fileManager.createDirectory(at: targetURL, withIntermediateDirectories: true)
        try openVault(at: targetURL, syntax: syntax)
        return targetURL
    }
    #endif

    /// Re-opens a previously saved vault by resolving its security-scoped bookmark.
    public func openSavedVault(_ descriptor: VaultDescriptor, syntax: SyntaxExtensionSettings) throws {
        var resolvedURL: URL?

        if let data = descriptor.bookmarkData {
            var isStale = false
            #if os(macOS)
            resolvedURL = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            #else
            resolvedURL = try? URL(
                resolvingBookmarkData: data,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            #endif
        }

        let targetURL = resolvedURL ?? URL(fileURLWithPath: descriptor.rootPath, isDirectory: true)
        guard fileManager.fileExists(atPath: targetURL.path) else {
            throw VaultError.bookmarkResolutionFailed
        }

        activateSecurityScope(for: targetURL)
        var updated = descriptor
        updated.lastOpenedAt = Date()
        upsertVaultDescriptor(updated)

        activeVault = updated
        activeVaultURL = targetURL
        defaults.set(updated.id.uuidString, forKey: Keys.activeVaultID)
        let dbURL = internalCacheDirectory
            .appendingPathComponent("Indexes", isDirectory: true)
            .appendingPathComponent("\(updated.id.uuidString).sqlite")
        linkIndex.configureSearchDatabase(url: dbURL)
        loadBookmarks(for: updated.id)
        refreshTreeAndIndex(syntax: syntax)
    }

    /// Resolves the destination directory (creating a `Textra Tutorial` subfolder if `selectedURL` is non-empty),
    /// populates the categorized Tutorial Vault, opens it, and returns the resolved vault URL.
    @discardableResult
    public func createTutorialVault(at selectedURL: URL, syntax: SyntaxExtensionSettings) throws -> URL {
        activateSecurityScope(for: selectedURL)
        let targetURL = try TutorialVaultBuilder.resolveTargetDirectory(selectedURL: selectedURL, fileManager: fileManager)
        try TutorialVaultBuilder.populateTutorialVault(at: targetURL, fileManager: fileManager)
        try openVault(at: targetURL, syntax: syntax)
        return targetURL
    }

    /// Populates `url` directly with starter tutorial notes and opens it as the active vault.
    public func createStarterVault(at url: URL, syntax: SyntaxExtensionSettings) throws {
        activateSecurityScope(for: url)
        try TutorialVaultBuilder.populateTutorialVault(at: url, fileManager: fileManager)
        try openVault(at: url, syntax: syntax)
    }

    public func removeSavedVault(_ descriptor: VaultDescriptor) {
        savedVaults.removeAll { $0.id == descriptor.id }
        persistSavedVaults()
        try? fileManager.removeItem(at: bookmarksFileURL(for: descriptor.id))
        if activeVault?.id == descriptor.id {
            securityScopeHolder.stopAll()
            activeVault = nil
            activeVaultURL = nil
            rootNodes = []
            hiddenItems = []
            bookmarks = []
            linkIndex.rebuild(from: [:], syntax: .allEnabled)
            defaults.removeObject(forKey: Keys.activeVaultID)
        }
    }

    // MARK: - Scanning & Indexing

    /// Re-scans the active vault folder tree and refreshes the link/search index.
    public func refreshTreeAndIndex(syntax: SyntaxExtensionSettings) {
        guard let rootURL = activeVaultURL else {
            rootNodes = []
            hiddenItems = []
            linkIndex.rebuild(from: [:], syntax: syntax)
            return
        }

        let vaultID = activeVault?.id.uuidString
        var markdownNotes: [String: String] = [:]
        var discoveredHidden: [HiddenVaultItem] = []
        rootNodes = scanDirectory(
            at: rootURL,
            rootURL: rootURL,
            vaultID: vaultID,
            markdownAccumulator: &markdownNotes,
            hiddenAccumulator: &discoveredHidden
        )
        hiddenItems = discoveredHidden.sorted {
            $0.relativePath.localizedCaseInsensitiveCompare($1.relativePath) == .orderedAscending
        }
        linkIndex.rebuild(from: markdownNotes, syntax: syntax)
    }

    private func scanDirectory(
        at directoryURL: URL,
        rootURL: URL,
        vaultID: String?,
        markdownAccumulator: inout [String: String],
        hiddenAccumulator: inout [HiddenVaultItem]
    ) -> [VaultNode] {
        guard let urls = try? fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var nodes: [VaultNode] = []

        for itemURL in urls {
            let name = itemURL.lastPathComponent
            if Self.ignoredDirectoryNames.contains(name) { continue }

            let resourceValues = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            let isDir = resourceValues?.isDirectory ?? false
            let modDate = resourceValues?.contentModificationDate
            let relativePath = makeRelativePath(for: itemURL, rootURL: rootURL)
            let kind = VaultFileKind.classify(url: itemURL, isDirectory: isDir)

            if let visibilityMatch = VaultVisibilityMatcher.match(
                name: name,
                relativePath: relativePath,
                isDirectory: isDir,
                vaultID: vaultID,
                config: visibilityConfig
            ) {
                hiddenAccumulator.append(HiddenVaultItem(
                    relativePath: relativePath,
                    name: name,
                    kind: kind,
                    category: visibilityMatch.category,
                    matchedRulePattern: visibilityMatch.matchedRulePattern
                ))
                continue
            }

            if isDir {
                let children = scanDirectory(
                    at: itemURL,
                    rootURL: rootURL,
                    vaultID: vaultID,
                    markdownAccumulator: &markdownAccumulator,
                    hiddenAccumulator: &hiddenAccumulator
                )
                nodes.append(VaultNode(
                    name: name,
                    url: itemURL,
                    relativePath: relativePath,
                    kind: .folder,
                    modifiedAt: modDate,
                    children: children
                ))
            } else {
                var isEncrypted = false
                if kind == .markdown, let text = try? coordinatedReadString(at: itemURL) {
                    isEncrypted = NoteEncryptionEngine.isEncryptedMarkdown(text)
                    markdownAccumulator[relativePath] = text
                }
                nodes.append(VaultNode(
                    name: name,
                    url: itemURL,
                    relativePath: relativePath,
                    kind: kind,
                    modifiedAt: modDate,
                    isEncrypted: isEncrypted,
                    children: nil
                ))
            }
        }

        return nodes.sorted { lhs, rhs in
            if (lhs.kind == .folder) != (rhs.kind == .folder) {
                return lhs.kind == .folder
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    // MARK: - CRUD & Automatic Link Rewriting

    public func readNote(relativePath: String) throws -> NoteDocument {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let fileURL = rootURL.appendingPathComponent(relativePath)
        let filename = fileURL.lastPathComponent
        let kind = VaultFileKind.classify(url: fileURL, isDirectory: false)
        let title: String
        switch kind {
        case .markdown:
            title = filename.lowercased().hasSuffix(".md") ? String(filename.dropLast(3)) : filename
        case .canvas:
            title = filename.lowercased().hasSuffix(".canvas") ? String(filename.dropLast(7)) : filename
        case .sketch:
            title = filename.lowercased().hasSuffix(".textrasketch") ? String(filename.dropLast(13)) : filename
        default:
            title = filename
        }

        let text: String
        switch kind {
        case .image, .pdf, .audio, .other:
            guard fileManager.fileExists(atPath: fileURL.path) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            text = ""
        default:
            text = try coordinatedReadString(at: fileURL)
        }

        let isEncrypted = (kind == .markdown) && NoteEncryptionEngine.isEncryptedMarkdown(text)
        return NoteDocument(
            url: fileURL,
            relativePath: relativePath,
            title: title,
            rawText: text,
            fileKind: kind,
            isEncrypted: isEncrypted,
            isDirty: false,
            lastSavedAt: Date()
        )
    }

    public func allRelativeFilePaths() -> [String] {
        VaultAssetResolver.collectAllFilePaths(from: rootNodes)
    }

    public func allMediaAssetPaths() -> [String] {
        VaultAssetResolver.collectMediaAssetPaths(from: rootNodes)
    }

    /// Reads raw file bytes and modification date from disk for SHA-256 external-change comparison.
    public func rawFileContentAndMetadata(relativePath: String) -> (data: Data, modifiedAt: Date?)? {
        guard let rootURL = activeVaultURL else { return nil }
        let fileURL = rootURL.appendingPathComponent(relativePath)
        guard fileManager.fileExists(atPath: fileURL.path),
              let data = try? coordinatedReadData(at: fileURL) else {
            return nil
        }
        let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path)
        let modDate = attrs?[.modificationDate] as? Date
        return (data, modDate)
    }

    public func writeNote(relativePath: String, content: String, syntax: SyntaxExtensionSettings) throws {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let fileURL = rootURL.appendingPathComponent(relativePath)
        onBeforeInternalWrite?(relativePath)
        try coordinatedWriteString(content, to: fileURL)
        linkIndex.updateNote(relativePath: relativePath, rawText: content, syntax: syntax)
    }

    /// Writes any UTF-8 vault document (`.md`, `.canvas`, `.textrasketch`), creating parent folders
    /// if missing and refreshing the file tree/link index as needed.
    public func writeRawFile(relativePath: String, content: String, syntax: SyntaxExtensionSettings) throws {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let fileURL = rootURL.appendingPathComponent(relativePath)
        let existedBefore = fileManager.fileExists(atPath: fileURL.path)
        let parentDir = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        onBeforeInternalWrite?(relativePath)
        try coordinatedWriteString(content, to: fileURL)
        let kind = VaultFileKind.classify(url: fileURL, isDirectory: false)
        if !existedBefore {
            refreshTreeAndIndex(syntax: syntax)
        } else if kind == .markdown {
            linkIndex.updateNote(relativePath: relativePath, rawText: content, syntax: syntax)
        }
    }

    /// Returns recently modified visible files from the scanned tree, sorted newest-first.
    public func listRecentFiles(limit: Int = 20) -> [VaultNode] {
        var flat: [VaultNode] = []
        func collect(_ nodes: [VaultNode]) {
            for node in nodes {
                if node.kind == .folder {
                    if let children = node.children {
                        collect(children)
                    }
                } else {
                    flat.append(node)
                }
            }
        }
        collect(rootNodes)
        let sorted = flat.sorted { lhs, rhs in
            let lDate = lhs.modifiedAt ?? .distantPast
            let rDate = rhs.modifiedAt ?? .distantPast
            if lDate != rDate {
                return lDate > rDate
            }
            return lhs.relativePath.localizedCaseInsensitiveCompare(rhs.relativePath) == .orderedAscending
        }
        return Array(sorted.prefix(max(1, limit)))
    }

    /// Summary returned after replacing text across one or more vault notes.
    public struct VaultReplaceSummary: Equatable, Sendable {
        public let filesModified: Int
        public let replacementsMade: Int
    }

    /// Performs literal or regex find-and-replace across a specific note or the entire vault,
    /// capturing File Recovery snapshots before every modification.
    @discardableResult
    public func replaceInVault(
        find: String,
        replacement: String,
        isRegex: Bool,
        caseSensitive: Bool,
        targetRelativePath: String? = nil,
        syntax: SyntaxExtensionSettings,
        captureSnapshots: Bool = true
    ) throws -> VaultReplaceSummary {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        guard !find.isEmpty else { return VaultReplaceSummary(filesModified: 0, replacementsMade: 0) }

        let pattern = isRegex ? find : NSRegularExpression.escapedPattern(for: find)
        var options: NSRegularExpression.Options = []
        if !caseSensitive { options.insert(.caseInsensitive) }
        let regex = try NSRegularExpression(pattern: pattern, options: options)

        let pathsToProcess: [String]
        if let targetRelativePath {
            pathsToProcess = [targetRelativePath]
        } else {
            pathsToProcess = Array(linkIndex.entriesByPath.keys).sorted()
        }

        var filesModified = 0
        var totalReplacements = 0

        for relPath in pathsToProcess {
            let fileURL = rootURL.appendingPathComponent(relPath)
            guard let original = try? coordinatedReadString(at: fileURL) else { continue }
            if NoteEncryptionEngine.isEncryptedMarkdown(original) { continue }
            let nsRange = NSRange(original.startIndex..<original.endIndex, in: original)
            let matchCount = regex.numberOfMatches(in: original, range: nsRange)
            guard matchCount > 0 else { continue }

            if captureSnapshots, let vaultID = activeVault?.id {
                recoveryStore.captureSnapshotIfNeeded(
                    vaultID: vaultID,
                    relativePath: relPath,
                    content: original,
                    force: true
                )
            }

            let safeReplacement = isRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
            let updated = regex.stringByReplacingMatches(
                in: original,
                options: [],
                range: nsRange,
                withTemplate: safeReplacement
            )
            if updated != original {
                onBeforeInternalWrite?(relPath)
                try coordinatedWriteString(updated, to: fileURL)
                linkIndex.updateNote(relativePath: relPath, rawText: updated, syntax: syntax)
                filesModified += 1
                totalReplacements += matchCount
            }
        }

        return VaultReplaceSummary(filesModified: filesModified, replacementsMade: totalReplacements)
    }

    @discardableResult
    public func createNote(named rawName: String, inFolder folderRelativePath: String? = nil, initialContent: String? = nil, syntax: SyntaxExtensionSettings) throws -> String {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let cleaned = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !cleaned.contains("/") else { throw VaultError.invalidName }

        let filename = cleaned.lowercased().hasSuffix(".md") ? cleaned : "\(cleaned).md"
        let baseTitle = String(filename.dropLast(3))
        let trimmedFolder = folderRelativePath?
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ ").union(.whitespacesAndNewlines))
        let targetDir: URL
        if let trimmedFolder, !trimmedFolder.isEmpty {
            targetDir = rootURL.appendingPathComponent(trimmedFolder, isDirectory: true)
            try fileManager.createDirectory(at: targetDir, withIntermediateDirectories: true)
        } else {
            targetDir = rootURL
        }

        let fileURL = targetDir.appendingPathComponent(filename)
        if fileManager.fileExists(atPath: fileURL.path) {
            throw VaultError.fileAlreadyExists(filename)
        }

        let body = initialContent ?? "# \(baseTitle)\n\n"
        let relPath = makeRelativePath(for: fileURL, rootURL: rootURL)
        onBeforeInternalWrite?(relPath)
        try coordinatedWriteString(body, to: fileURL)
        refreshTreeAndIndex(syntax: syntax)
        return relPath
    }

    /// Removes all saved File Recovery snapshots for `relativePath` in the active vault.
    public func purgeRecoverySnapshots(relativePath: String) {
        guard let vaultID = activeVault?.id else { return }
        recoveryStore.purgeSnapshots(vaultID: vaultID, relativePath: relativePath)
    }

    @discardableResult
    public func createCanvas(named rawName: String, inFolder folderRelativePath: String? = nil, syntax: SyntaxExtensionSettings) throws -> String {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let cleaned = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !cleaned.contains("/") else { throw VaultError.invalidName }

        let filename = cleaned.lowercased().hasSuffix(".canvas") ? cleaned : "\(cleaned).canvas"
        let targetDir: URL
        if let folderRelativePath, !folderRelativePath.isEmpty {
            targetDir = rootURL.appendingPathComponent(folderRelativePath, isDirectory: true)
            try fileManager.createDirectory(at: targetDir, withIntermediateDirectories: true)
        } else {
            targetDir = rootURL
        }

        let fileURL = targetDir.appendingPathComponent(filename)
        if fileManager.fileExists(atPath: fileURL.path) {
            throw VaultError.fileAlreadyExists(filename)
        }

        let card1 = JSONCanvasNode(type: .text, x: -160, y: -60, width: 240, height: 120, text: "# \(String(filename.dropLast(7)))\nStart adding cards...")
        let initialJSON = JSONCanvasCodec.encode(JSONCanvasDocument(nodes: [card1], edges: []))
        let relPath = makeRelativePath(for: fileURL, rootURL: rootURL)
        onBeforeInternalWrite?(relPath)
        try coordinatedWriteString(initialJSON, to: fileURL)
        refreshTreeAndIndex(syntax: syntax)
        return relPath
    }

    @discardableResult
    public func createSketch(named rawName: String, inFolder folderRelativePath: String? = nil, syntax: SyntaxExtensionSettings) throws -> String {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let cleaned = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !cleaned.contains("/") else { throw VaultError.invalidName }

        let filename = cleaned.lowercased().hasSuffix(".textrasketch") ? cleaned : "\(cleaned).textrasketch"
        let targetDir: URL
        if let folderRelativePath, !folderRelativePath.isEmpty {
            targetDir = rootURL.appendingPathComponent(folderRelativePath, isDirectory: true)
            try fileManager.createDirectory(at: targetDir, withIntermediateDirectories: true)
        } else {
            targetDir = rootURL
        }

        let fileURL = targetDir.appendingPathComponent(filename)
        if fileManager.fileExists(atPath: fileURL.path) {
            throw VaultError.fileAlreadyExists(filename)
        }

        let initialJSON = SketchCodec.encode(SketchDocument())
        let relPath = makeRelativePath(for: fileURL, rootURL: rootURL)
        onBeforeInternalWrite?(relPath)
        try coordinatedWriteString(initialJSON, to: fileURL)
        refreshTreeAndIndex(syntax: syntax)
        return relPath
    }

    @discardableResult
    public func createFolder(named rawName: String, inFolder folderRelativePath: String? = nil, syntax: SyntaxExtensionSettings) throws -> String {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let cleaned = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !cleaned.contains("/") else { throw VaultError.invalidName }

        let parent = (folderRelativePath?.isEmpty == false)
            ? rootURL.appendingPathComponent(folderRelativePath!, isDirectory: true)
            : rootURL
        let newDir = parent.appendingPathComponent(cleaned, isDirectory: true)
        if fileManager.fileExists(atPath: newDir.path) {
            throw VaultError.fileAlreadyExists(cleaned)
        }
        let relPath = makeRelativePath(for: newDir, rootURL: rootURL)
        onBeforeInternalWrite?(relPath)
        try fileManager.createDirectory(at: newDir, withIntermediateDirectories: true)
        refreshTreeAndIndex(syntax: syntax)
        return relPath
    }

    public func deleteNode(relativePath: String, syntax: SyntaxExtensionSettings) throws {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let targetURL = rootURL.appendingPathComponent(relativePath)
        onBeforeInternalWrite?(relativePath)
        try fileManager.trashItem(at: targetURL, resultingItemURL: nil)
        bookmarks.removeAll { $0.relativePath == relativePath }
        persistBookmarks()
        refreshTreeAndIndex(syntax: syntax)
    }

    /// Renames a file or folder and automatically updates all `[[wikilinks]]` pointing to renamed Markdown notes.
    @discardableResult
    public func renameNode(
        from oldRelativePath: String,
        toNewName newName: String,
        syntax: SyntaxExtensionSettings
    ) throws -> String {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let cleaned = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !cleaned.contains("/") else { throw VaultError.invalidName }

        let oldURL = rootURL.appendingPathComponent(oldRelativePath)
        var isDir: ObjCBool = false
        fileManager.fileExists(atPath: oldURL.path, isDirectory: &isDir)

        let finalName: String
        if !isDir.boolValue && oldURL.pathExtension.lowercased() == "md" && !cleaned.lowercased().hasSuffix(".md") {
            finalName = "\(cleaned).md"
        } else {
            finalName = cleaned
        }

        let newURL = oldURL.deletingLastPathComponent().appendingPathComponent(finalName)
        if fileManager.fileExists(atPath: newURL.path) {
            throw VaultError.fileAlreadyExists(finalName)
        }

        let newRelativePath = makeRelativePath(for: newURL, rootURL: rootURL)
        onBeforeInternalWrite?(oldRelativePath)
        onBeforeInternalWrite?(newRelativePath)
        try fileManager.moveItem(at: oldURL, to: newURL)

        // Update wikilinks across the vault if a Markdown file was renamed.
        if !isDir.boolValue && oldURL.pathExtension.lowercased() == "md" {
            let oldStem = oldURL.deletingPathExtension().lastPathComponent
            let newStem = newURL.deletingPathExtension().lastPathComponent
            rewriteWikilinksInVault(oldTarget: oldStem, newTarget: newStem, rootURL: rootURL)
            updateBookmarkAfterRename(oldPath: oldRelativePath, newPath: newRelativePath, newTitle: newStem)
        }

        refreshTreeAndIndex(syntax: syntax)
        return newRelativePath
    }

    /// Moves a file or folder into `destinationFolderRelativePath` (`nil` or empty moves to the vault root).
    @discardableResult
    public func moveNode(
        from oldRelativePath: String,
        toFolder destinationFolderRelativePath: String?,
        syntax: SyntaxExtensionSettings
    ) throws -> String {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }

        let oldURL = rootURL.appendingPathComponent(oldRelativePath)
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: oldURL.path, isDirectory: &isDir) else {
            throw VaultError.invalidName
        }

        let cleanDest = destinationFolderRelativePath?
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) ?? ""

        if isDir.boolValue && (cleanDest == oldRelativePath || cleanDest.hasPrefix(oldRelativePath + "/")) {
            throw VaultError.invalidName
        }

        let destDirURL = cleanDest.isEmpty
            ? rootURL
            : rootURL.appendingPathComponent(cleanDest, isDirectory: true)
        if !cleanDest.isEmpty && !fileManager.fileExists(atPath: destDirURL.path) {
            try fileManager.createDirectory(at: destDirURL, withIntermediateDirectories: true)
        }
        let newURL = destDirURL.appendingPathComponent(oldURL.lastPathComponent)

        if oldURL.standardizedFileURL == newURL.standardizedFileURL {
            return oldRelativePath
        }

        if fileManager.fileExists(atPath: newURL.path) {
            throw VaultError.fileAlreadyExists(oldURL.lastPathComponent)
        }

        let newRelativePath = makeRelativePath(for: newURL, rootURL: rootURL)
        onBeforeInternalWrite?(oldRelativePath)
        onBeforeInternalWrite?(newRelativePath)
        try fileManager.moveItem(at: oldURL, to: newURL)

        if !isDir.boolValue {
            let stem = newURL.deletingPathExtension().lastPathComponent
            updateBookmarkAfterRename(oldPath: oldRelativePath, newPath: newRelativePath, newTitle: stem)
        }

        refreshTreeAndIndex(syntax: syntax)
        return newRelativePath
    }

    /// Opens or creates today's Daily Note inside `dailyNotesFolder`.
    @discardableResult
    public func openOrCreateDailyNote(
        for date: Date = Date(),
        folderName: String,
        syntax: SyntaxExtensionSettings
    ) throws -> String {
        try openOrCreatePeriodicNote(
            for: date,
            granularity: .daily,
            dailyFolder: folderName,
            syntax: syntax
        )
    }

    /// Opens or creates a Periodic Note (Daily, Weekly, Monthly, Quarterly, or Yearly).
    @discardableResult
    public func openOrCreatePeriodicNote(
        for date: Date = Date(),
        granularity: PeriodicGranularity,
        dailyFolder: String,
        periodicRootFolder: String = "Periodic",
        syntax: SyntaxExtensionSettings
    ) throws -> String {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let spec = PeriodicNotesEngine.spec(
            for: date,
            granularity: granularity,
            dailyFolder: dailyFolder,
            periodicRootFolder: periodicRootFolder
        )
        let fileURL = rootURL.appendingPathComponent(spec.relativePath)

        if !fileManager.fileExists(atPath: fileURL.path) {
            let dirURL = fileURL.deletingLastPathComponent()
            try fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true)
            onBeforeInternalWrite?(spec.relativePath)
            try coordinatedWriteString(spec.templateContent, to: fileURL)
            refreshTreeAndIndex(syntax: syntax)
        }

        return spec.relativePath
    }

    /// Lists all Markdown template relative paths inside `templatesFolder`.
    public func listTemplates(inFolder templatesFolder: String) -> [String] {
        let cleanFolder = templatesFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return linkIndex.entriesByPath.keys
            .filter { path in
                if cleanFolder.isEmpty { return true }
                return path.hasPrefix("\(cleanFolder)/")
            }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    // MARK: - Kanban & Folder Notes

    /// Creates a new Markdown note formatted as a Kanban board (`kanban-plugin: board`).
    @discardableResult
    public func createKanbanBoard(
        named rawName: String,
        inFolder folderRelativePath: String? = nil,
        syntax: SyntaxExtensionSettings
    ) throws -> String {
        let cleaned = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !cleaned.contains("/") else { throw VaultError.invalidName }

        let starter = KanbanEngine.serialize(KanbanBoard(columns: [
            KanbanColumn(title: "To Do", cards: [KanbanCard(title: "First task")]),
            KanbanColumn(title: "In Progress"),
            KanbanColumn(title: "Done"),
        ]))
        return try createNote(
            named: cleaned,
            inFolder: folderRelativePath,
            initialContent: starter,
            syntax: syntax
        )
    }

    /// Returns the expected Folder Note relative path (`<Folder>/<FolderName>.md`) for a folder.
    public func folderNotePath(forFolder folderRelativePath: String) -> String {
        let folderName = (folderRelativePath as NSString).lastPathComponent
        return "\(folderRelativePath)/\(folderName).md"
    }

    /// Opens an existing Folder Note (`<Folder>/<FolderName>.md`) or creates one if missing.
    @discardableResult
    public func openOrCreateFolderNote(
        forFolder folderRelativePath: String,
        syntax: SyntaxExtensionSettings
    ) throws -> String {
        guard let rootURL = activeVaultURL else { throw VaultError.noActiveVault }
        let expectedRelPath = folderNotePath(forFolder: folderRelativePath)
        let targetURL = rootURL.appendingPathComponent(expectedRelPath)
        if fileManager.fileExists(atPath: targetURL.path) {
            return expectedRelPath
        }
        let folderName = (folderRelativePath as NSString).lastPathComponent
        let initial = "# \(folderName)\n\nOverview note for **\(folderName)**.\n"
        return try createNote(
            named: folderName,
            inFolder: folderRelativePath,
            initialContent: initial,
            syntax: syntax
        )
    }

    // MARK: - Bookmarks

    public func toggleBookmark(relativePath: String, title: String) {
        if let idx = bookmarks.firstIndex(where: { $0.relativePath == relativePath }) {
            bookmarks.remove(at: idx)
        } else {
            bookmarks.append(BookmarkItem(relativePath: relativePath, title: title))
        }
        persistBookmarks()
    }

    public func isBookmarked(relativePath: String) -> Bool {
        bookmarks.contains { $0.relativePath == relativePath }
    }

    // MARK: - Private Helpers

    private func coordinatedReadData(at url: URL) throws -> Data {
        #if os(iOS)
        var coordinatorError: NSError?
        var readError: Error?
        var output: Data?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                output = try Data(contentsOf: coordinatedURL)
            } catch {
                readError = error
            }
        }
        if let output { return output }
        if let readError { throw readError }
        return try Data(contentsOf: url)
        #else
        return try Data(contentsOf: url)
        #endif
    }

    private func coordinatedReadString(at url: URL) throws -> String {
        let data = try coordinatedReadData(at: url)
        guard let str = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return str
    }

    private func coordinatedWriteString(_ content: String, to url: URL) throws {
        #if os(iOS)
        guard let data = content.data(using: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinatorError: NSError?
        var writeError: Error?
        var didWrite = false
        let coordinator = NSFileCoordinator(filePresenter: nil)
        let writeOptions: NSFileCoordinator.WritingOptions = fileManager.fileExists(atPath: url.path) ? .forReplacing : []
        coordinator.coordinate(writingItemAt: url, options: writeOptions, error: &coordinatorError) { coordinatedURL in
            do {
                try data.write(to: coordinatedURL, options: [.atomic])
                didWrite = true
            } catch {
                writeError = error
            }
        }
        if didWrite { return }
        if let writeError { throw writeError }
        try content.write(to: url, atomically: true, encoding: .utf8)
        #else
        try content.write(to: url, atomically: true, encoding: .utf8)
        #endif
    }

    private func activateSecurityScope(for url: URL) {
        if securityScopeHolder.matches(url) {
            return
        }
        securityScopeHolder.stopAll()
        if url.startAccessingSecurityScopedResource() {
            securityScopeHolder.replace(with: url)
        } else {
            securityScopeHolder.replace(with: nil)
        }
    }

    private func makeRelativePath(for itemURL: URL, rootURL: URL) -> String {
        func clean(_ path: String) -> String {
            var p = path
            while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
            return p
        }

        let rootCandidates = [
            clean(rootURL.standardizedFileURL.path),
            clean(rootURL.resolvingSymlinksInPath().standardizedFileURL.path),
        ]
        // Include parent-resolved path because resolvingSymlinksInPath() skips symlinks when the leaf file doesn't exist yet.
        let parentResolvedItem = itemURL.deletingLastPathComponent()
            .resolvingSymlinksInPath()
            .appendingPathComponent(itemURL.lastPathComponent)
            .standardizedFileURL.path
        let itemCandidates = [
            clean(itemURL.resolvingSymlinksInPath().standardizedFileURL.path),
            clean(parentResolvedItem),
            clean(itemURL.standardizedFileURL.path),
        ]

        for rootPath in rootCandidates {
            let prefix = rootPath == "/" ? "/" : rootPath + "/"
            for itemPath in itemCandidates where itemPath.hasPrefix(prefix) {
                return String(itemPath.dropFirst(prefix.count))
            }
        }
        return itemURL.lastPathComponent
    }

    private func rewriteWikilinksInVault(oldTarget: String, newTarget: String, rootURL: URL) {
        guard oldTarget.caseInsensitiveCompare(newTarget) != .orderedSame else { return }
        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        // Matches [[OldName]], [[OldName|Alias]], [[OldName#Heading]], ![[OldName]]
        let escaped = NSRegularExpression.escapedPattern(for: oldTarget)
        let pattern = "\\[\\[\(escaped)(?=(\\||#|\\]\\]))"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }

        for case let fileURL as URL in enumerator {
            if Self.ignoredDirectoryNames.contains(fileURL.lastPathComponent) {
                enumerator.skipDescendants()
                continue
            }
            guard fileURL.pathExtension.lowercased() == "md",
                  let content = try? String(contentsOf: fileURL, encoding: .utf8),
                  !NoteEncryptionEngine.isEncryptedMarkdown(content) else {
                continue
            }
            let nsRange = NSRange(content.startIndex..<content.endIndex, in: content)
            let updated = regex.stringByReplacingMatches(
                in: content,
                options: [],
                range: nsRange,
                withTemplate: "[[\(NSRegularExpression.escapedTemplate(for: newTarget))"
            )
            if updated != content {
                onBeforeInternalWrite?(makeRelativePath(for: fileURL, rootURL: rootURL))
                try? updated.write(to: fileURL, atomically: true, encoding: .utf8)
            }
        }
    }

    private func updateBookmarkAfterRename(oldPath: String, newPath: String, newTitle: String) {
        if let idx = bookmarks.firstIndex(where: { $0.relativePath == oldPath }) {
            let added = bookmarks[idx].addedAt
            bookmarks[idx] = BookmarkItem(relativePath: newPath, title: newTitle, addedAt: added)
            persistBookmarks()
        }
    }

    private var savedVaultsFileURL: URL {
        internalCacheDirectory.appendingPathComponent("saved_vaults.json")
    }

    private func bookmarksFileURL(for vaultID: UUID) -> URL {
        let dir = internalCacheDirectory.appendingPathComponent("Bookmarks", isDirectory: true)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(vaultID.uuidString).json")
    }

    private func loadSavedVaults() {
        guard let data = try? Data(contentsOf: savedVaultsFileURL),
              let decoded = try? JSONDecoder().decode([VaultDescriptor].self, from: data) else {
            savedVaults = []
            return
        }
        savedVaults = decoded.sorted { $0.lastOpenedAt > $1.lastOpenedAt }
    }

    private func persistSavedVaults() {
        if let data = try? JSONEncoder().encode(savedVaults) {
            try? data.write(to: savedVaultsFileURL, options: [.atomic])
        }
    }

    private func upsertVaultDescriptor(_ descriptor: VaultDescriptor) {
        savedVaults.removeAll { $0.id == descriptor.id || $0.rootPath == descriptor.rootPath }
        savedVaults.insert(descriptor, at: 0)
        persistSavedVaults()
    }

    private func loadBookmarks(for vaultID: UUID) {
        guard let data = try? Data(contentsOf: bookmarksFileURL(for: vaultID)),
              let decoded = try? JSONDecoder().decode([BookmarkItem].self, from: data) else {
            bookmarks = []
            return
        }
        bookmarks = decoded
    }

    private func persistBookmarks() {
        guard let vaultID = activeVault?.id else { return }
        if let data = try? JSONEncoder().encode(bookmarks) {
            try? data.write(to: bookmarksFileURL(for: vaultID), options: [.atomic])
        }
    }
}
