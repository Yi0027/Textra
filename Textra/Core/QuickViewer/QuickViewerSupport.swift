//
//  QuickViewerSupport.swift
//  Textra
//
//  Platform-independent Quick Viewer support: supported file filtering, Vault membership
//  evaluation, safe Copy/Move Vault importer, and single-file macOS FSEvents watcher.
//

import Foundation
#if os(macOS)
import CoreServices
#endif

/// Supported external file inspection and classification for Open With Textra / Quick Viewer.
public nonisolated enum QuickViewerSupportedFile {
    public static let supportedExtensions: Set<String> = [
        "md", "markdown", "canvas", "textrasketch"
    ]

    /// Maps supported file URLs to Textra's document file kind; returns `nil` for unsupported files.
    public static func fileKind(for url: URL) -> VaultFileKind? {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "md", "markdown":
            return .markdown
        case "canvas":
            return .canvas
        case "textrasketch":
            return .sketch
        default:
            return nil
        }
    }

    /// Returns `true` when `url` is a file URL with a supported extension and not a directory.
    public static func isSupported(url: URL, fileManager: FileManager = .default) -> Bool {
        guard url.isFileURL, fileKind(for: url) != nil else {
            return false
        }
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            return !isDirectory.boolValue
        }
        return true
    }

    /// Strips known Textra note extensions for clean window and modal titles.
    public static func displayTitle(for url: URL) -> String {
        let filename = url.lastPathComponent
        let lower = filename.lowercased()
        if lower.hasSuffix(".md") {
            return String(filename.dropLast(3))
        }
        if lower.hasSuffix(".markdown") {
            return String(filename.dropLast(9))
        }
        if lower.hasSuffix(".canvas") {
            return String(filename.dropLast(7))
        }
        if lower.hasSuffix(".textrasketch") {
            return String(filename.dropLast(13))
        }
        return filename
    }

    /// Canonicalizes symlinks and relative segments for reliable window deduplication.
    public static func canonicalURL(for url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }
}

/// Evaluates whether an externally opened file already resides inside a known Vault.
public nonisolated enum QuickViewerVaultMembership: Equatable, Sendable {
    case insideActiveVault(relativePath: String)
    case insideOtherSavedVault(vault: VaultDescriptor, relativePath: String)
    case outsideVault

    /// Determines Vault membership using canonical symlink-resolved directory boundaries.
    public static func evaluate(
        fileURL: URL,
        activeVaultURL: URL?,
        savedVaults: [VaultDescriptor]
    ) -> QuickViewerVaultMembership {
        if let activeVaultURL,
           let relative = relativePath(of: fileURL, inside: activeVaultURL) {
            return .insideActiveVault(relativePath: relative)
        }

        let canonicalActivePath = activeVaultURL.map {
            normalizedDirectoryPath($0)
        }

        for vault in savedVaults {
            let rootURL = URL(fileURLWithPath: vault.rootPath, isDirectory: true)
            if let canonicalActivePath, normalizedDirectoryPath(rootURL) == canonicalActivePath {
                continue
            }
            if let relative = relativePath(of: fileURL, inside: rootURL) {
                return .insideOtherSavedVault(vault: vault, relativePath: relative)
            }
        }

        return .outsideVault
    }

    private static func relativePath(of fileURL: URL, inside rootURL: URL) -> String? {
        let filePath = QuickViewerSupportedFile.canonicalURL(for: fileURL).path
        let rootPath = normalizedDirectoryPath(rootURL)
        let prefix = rootPath == "/" ? "/" : rootPath + "/"
        guard filePath.hasPrefix(prefix) else {
            return nil
        }
        let rel = String(filePath.dropFirst(prefix.count))
        return rel.isEmpty ? nil : rel
    }

    private static func normalizedDirectoryPath(_ url: URL) -> String {
        var path = QuickViewerSupportedFile.canonicalURL(for: url).path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }
}

/// Action mode when importing a Quick Viewer file into the active Vault.
public nonisolated enum QuickViewerVaultTransferMode: String, CaseIterable, Identifiable, Sendable {
    case copy
    case move

    public var id: String { rawValue }
}

/// Result of copying or moving an external file into the active Vault.
public nonisolated struct QuickViewerVaultImportResult: Equatable, Sendable {
    public let destinationURL: URL
    public let relativePath: String
    public let finalFilename: String
    public let wasMoved: Bool

    public init(
        destinationURL: URL,
        relativePath: String,
        finalFilename: String,
        wasMoved: Bool
    ) {
        self.destinationURL = destinationURL
        self.relativePath = relativePath
        self.finalFilename = finalFilename
        self.wasMoved = wasMoved
    }
}

/// Errors raised when importing an external file into a Vault.
public nonisolated enum QuickViewerVaultImportError: LocalizedError, Sendable {
    case unsupportedFile
    case invalidFilename
    case sourceMissing
    case destinationOutsideVault

    public var errorDescription: String? {
        switch self {
        case .unsupportedFile:
            return "This file format cannot be imported into Textra."
        case .invalidFilename:
            return "The target folder or filename is invalid."
        case .sourceMissing:
            return "The source file no longer exists on disk."
        case .destinationOutsideVault:
            return "The destination path cannot point outside the Vault."
        }
    }
}

/// Safe folder enumeration, filename sanitization, and collision-free Copy/Move importer.
public nonisolated enum QuickViewerVaultImporter {
    /// Collects all vault-relative folder paths sorted alphabetically, always starting with `""` (Vault Root).
    public static func collectSubfolders(from nodes: [VaultNode]) -> [String] {
        var folders: [String] = []
        collectFoldersRecursive(nodes, into: &folders)
        folders.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return [""] + folders
    }

    private static func collectFoldersRecursive(_ nodes: [VaultNode], into accumulator: inout [String]) {
        for node in nodes where node.kind == .folder {
            accumulator.append(node.relativePath)
            if let children = node.children {
                collectFoldersRecursive(children, into: &accumulator)
            }
        }
    }

    /// Cleans a user-entered filename and ensures it keeps `sourceURL`'s extension.
    public static func sanitizedFilename(_ rawInput: String, preservingExtensionOf sourceURL: URL) -> String {
        let stripped = rawInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\0", with: "")

        let fallback = sourceURL.lastPathComponent
        var candidate = stripped.isEmpty ? fallback : stripped
        while candidate.hasPrefix(".") && candidate.count > 1 {
            candidate.removeFirst()
        }
        if candidate.isEmpty || candidate == "." || candidate == ".." {
            candidate = fallback
        }

        let expectedExt = sourceURL.pathExtension.lowercased()
        if !expectedExt.isEmpty && !candidate.lowercased().hasSuffix(".\(expectedExt)") {
            candidate += ".\(expectedExt)"
        }
        return candidate
    }

    /// Generates a collision-free destination URL (`Note.md` -> `Note 2.md`, etc.) inside `directoryURL`.
    public static func uniqueDestinationURL(
        in directoryURL: URL,
        filename: String,
        fileManager: FileManager = .default
    ) -> URL {
        let directURL = directoryURL.appendingPathComponent(filename)
        if !fileManager.fileExists(atPath: directURL.path) {
            return directURL
        }

        let tempURL = URL(fileURLWithPath: filename)
        let ext = tempURL.pathExtension
        let stem = tempURL.deletingPathExtension().lastPathComponent
        var counter = 2
        while true {
            let suffixed = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            let candidate = directoryURL.appendingPathComponent(suffixed)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }

    /// Copies or moves `sourceURL` into `vaultRootURL/subfolder` with collision protection.
    public static func transferFile(
        from sourceURL: URL,
        toVaultRoot vaultRootURL: URL,
        subfolder: String,
        filename: String,
        mode: QuickViewerVaultTransferMode,
        fileManager: FileManager = .default
    ) throws -> QuickViewerVaultImportResult {
        guard QuickViewerSupportedFile.isSupported(url: sourceURL, fileManager: fileManager) else {
            throw QuickViewerVaultImportError.unsupportedFile
        }
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            throw QuickViewerVaultImportError.sourceMissing
        }

        let cleanSubfolder = subfolder
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))

        if !cleanSubfolder.isEmpty {
            let parts = cleanSubfolder.split(separator: "/").map(String.init)
            if parts.contains("..") || parts.contains(".") {
                throw QuickViewerVaultImportError.destinationOutsideVault
            }
        }

        let canonicalVaultRoot = QuickViewerSupportedFile.canonicalURL(for: vaultRootURL)
        let targetDirURL = cleanSubfolder.isEmpty
            ? vaultRootURL
            : vaultRootURL.appendingPathComponent(cleanSubfolder, isDirectory: true)

        try fileManager.createDirectory(at: targetDirURL, withIntermediateDirectories: true)

        let canonicalTargetDir = QuickViewerSupportedFile.canonicalURL(for: targetDirURL)
        let rootPrefix = canonicalVaultRoot.path == "/" ? "/" : canonicalVaultRoot.path + "/"
        guard canonicalTargetDir.path == canonicalVaultRoot.path || canonicalTargetDir.path.hasPrefix(rootPrefix) else {
            throw QuickViewerVaultImportError.destinationOutsideVault
        }

        let safeFilename = sanitizedFilename(filename, preservingExtensionOf: sourceURL)
        guard !safeFilename.isEmpty else {
            throw QuickViewerVaultImportError.invalidFilename
        }

        let destURL = uniqueDestinationURL(in: targetDirURL, filename: safeFilename, fileManager: fileManager)

        switch mode {
        case .copy:
            try fileManager.copyItem(at: sourceURL, to: destURL)
        case .move:
            do {
                try fileManager.moveItem(at: sourceURL, to: destURL)
            } catch let nsError as NSError where nsError.domain == NSCocoaErrorDomain {
                // Fallback across volumes/security boundaries by copying atomically then removing source.
                try fileManager.copyItem(at: sourceURL, to: destURL)
                try fileManager.removeItem(at: sourceURL)
            }
        }

        let finalFilename = destURL.lastPathComponent
        let relativePath = cleanSubfolder.isEmpty ? finalFilename : "\(cleanSubfolder)/\(finalFilename)"
        return QuickViewerVaultImportResult(
            destinationURL: destURL,
            relativePath: relativePath,
            finalFilename: finalFilename,
            wasMoved: mode == .move
        )
    }
}

#if os(macOS)
/// Single-file macOS FSEvents watcher monitoring the file's parent directory so both
/// in-place writes and atomic `rename()` saves are caught reliably with self-write suppression.
public nonisolated final class SingleFileWatcher: @unchecked Sendable {
    public let fileURL: URL
    public let evaluator: VaultExternalChangeEvaluator

    private let parentDirectoryPath: String
    private let targetFilename: String
    private let onExternalChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "com.textra.quickviewer.fsevents", qos: .utility)
    private let stateLock = NSLock()
    private var stream: FSEventStreamRef?
    private var debounceWorkItem: DispatchWorkItem?

    public init(
        fileURL: URL,
        evaluator: VaultExternalChangeEvaluator = VaultExternalChangeEvaluator(),
        onExternalChange: @escaping @Sendable () -> Void
    ) {
        let canonical = QuickViewerSupportedFile.canonicalURL(for: fileURL)
        self.fileURL = canonical
        self.parentDirectoryPath = canonical.deletingLastPathComponent().path
        self.targetFilename = canonical.lastPathComponent
        self.evaluator = evaluator
        self.onExternalChange = onExternalChange
    }

    deinit {
        stop()
    }

    /// Records an internal Textra save so subsequent FSEvents for this file are suppressed.
    public func recordInternalWrite() {
        evaluator.recordInternalWrite(relativePath: targetFilename)
    }

    public func start() {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard stream == nil else { return }

        let dirCF = parentDirectoryPath as CFString
        let pathsToWatch = [dirCF] as CFArray
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagNoDefer
        )

        guard let createdStream = FSEventStreamCreate(
            kCFAllocatorDefault,
            { _, clientCallBackInfo, numEvents, eventPaths, _, _ in
                guard let clientCallBackInfo else { return }
                let watcher = Unmanaged<SingleFileWatcher>.fromOpaque(clientCallBackInfo).takeUnretainedValue()
                let cfArray = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue()
                let count = min(numEvents, CFArrayGetCount(cfArray))
                var paths: [String] = []
                paths.reserveCapacity(count)
                for idx in 0..<count {
                    if let rawPtr = CFArrayGetValueAtIndex(cfArray, idx) {
                        let cfStr = Unmanaged<CFString>.fromOpaque(rawPtr).takeUnretainedValue()
                        paths.append(cfStr as String)
                    }
                }
                watcher.receiveRawPaths(paths)
            },
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.2,
            flags
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(createdStream, queue)
        FSEventStreamStart(createdStream)
        self.stream = createdStream
    }

    public func stop() {
        stateLock.lock()
        let activeStream = stream
        stream = nil
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        stateLock.unlock()

        if let activeStream {
            FSEventStreamStop(activeStream)
            FSEventStreamInvalidate(activeStream)
            FSEventStreamRelease(activeStream)
        }
    }

    private func receiveRawPaths(_ rawPaths: [String]) {
        var matchedTarget = false
        for rawPath in rawPaths {
            let standardizedURL = QuickViewerSupportedFile.canonicalURL(for: URL(fileURLWithPath: rawPath))
            let parentPath = standardizedURL.deletingLastPathComponent().path
            guard parentPath == parentDirectoryPath else { continue }
            let eventName = standardizedURL.lastPathComponent
            if eventName.compare(targetFilename, options: [.caseInsensitive]) == .orderedSame {
                matchedTarget = true
                break
            }
        }
        guard matchedTarget else { return }

        guard !evaluator.shouldSuppressExternalEvent(relativePath: targetFilename, at: Date(), graceInterval: 1.5) else {
            return
        }

        stateLock.lock()
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.onExternalChange()
        }
        debounceWorkItem = workItem
        stateLock.unlock()

        queue.asyncAfter(deadline: .now() + 0.25, execute: workItem)
    }
}
#elseif os(iOS)
private nonisolated final class IOSSingleFilePresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    var presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue
    private let onEvent: @Sendable (URL?) -> Void

    init(fileURL: URL, onEvent: @escaping @Sendable (URL?) -> Void) {
        self.presentedItemURL = fileURL
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "com.textra.quickviewer.filepresenter"
        self.presentedItemOperationQueue = queue
        self.onEvent = onEvent
        super.init()
    }

    func presentedItemDidChange() {
        onEvent(presentedItemURL)
    }

    func presentedItemDidMove(to newURL: URL) {
        presentedItemURL = newURL
        onEvent(newURL)
    }
}

/// Single-file iOS `NSFilePresenter` watcher detecting external iCloud/Files changes with self-write suppression.
public nonisolated final class SingleFileWatcher: @unchecked Sendable {
    public let fileURL: URL
    public let evaluator: VaultExternalChangeEvaluator

    private let targetFilename: String
    private let onExternalChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "com.textra.quickviewer.iospresenter", qos: .utility)
    private let stateLock = NSLock()
    private var presenter: IOSSingleFilePresenter?
    private var debounceWorkItem: DispatchWorkItem?

    public init(
        fileURL: URL,
        evaluator: VaultExternalChangeEvaluator = VaultExternalChangeEvaluator(),
        onExternalChange: @escaping @Sendable () -> Void
    ) {
        let canonical = QuickViewerSupportedFile.canonicalURL(for: fileURL)
        self.fileURL = canonical
        self.targetFilename = canonical.lastPathComponent
        self.evaluator = evaluator
        self.onExternalChange = onExternalChange
    }

    deinit {
        stop()
    }

    public func recordInternalWrite() {
        evaluator.recordInternalWrite(relativePath: targetFilename)
    }

    public func start() {
        stateLock.lock()
        guard presenter == nil else {
            stateLock.unlock()
            return
        }
        let created = IOSSingleFilePresenter(fileURL: fileURL) { [weak self] _ in
            self?.handlePresenterEvent()
        }
        presenter = created
        stateLock.unlock()

        NSFileCoordinator.addFilePresenter(created)
    }

    public func stop() {
        stateLock.lock()
        let active = presenter
        presenter = nil
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        stateLock.unlock()

        if let active {
            NSFileCoordinator.removeFilePresenter(active)
        }
    }

    private func handlePresenterEvent() {
        guard !evaluator.shouldSuppressExternalEvent(relativePath: targetFilename, at: Date(), graceInterval: 1.5) else {
            return
        }
        stateLock.lock()
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.onExternalChange()
        }
        debounceWorkItem = workItem
        stateLock.unlock()

        queue.asyncAfter(deadline: .now() + 0.25, execute: workItem)
    }
}
#endif
