//
//  VaultFileWatcher.swift
//  Textra
//
//  macOS FSEvents watcher with debouncing, ignored system paths, and self-write suppression.
//

import Foundation
#if os(macOS)
import CoreServices
#endif

/// Batch of vault-relative paths changed externally since the last debounced flush.
public nonisolated struct VaultFileChangeBatch: Equatable, Sendable {
    public let changedRelativePaths: Set<String>
    public let requiresFullTreeRefresh: Bool

    public init(changedRelativePaths: Set<String>, requiresFullTreeRefresh: Bool = true) {
        self.changedRelativePaths = changedRelativePaths
        self.requiresFullTreeRefresh = requiresFullTreeRefresh
    }

    public var isEmpty: Bool {
        changedRelativePaths.isEmpty && !requiresFullTreeRefresh
    }
}

/// Thread-safe evaluator that filters ignored system files and suppresses Textra's own writes.
public nonisolated final class VaultExternalChangeEvaluator: @unchecked Sendable {
    private let lock = NSLock()
    private var recentInternalWrites: [String: Date] = [:]

    public init() {}

    /// Returns true for internal caches, VCS metadata, macOS metadata, or editor swap files.
    public static func isIgnoredPath(_ rawRelativePath: String) -> Bool {
        let normalized = rawRelativePath
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if normalized.isEmpty { return false }

        let components = normalized.split(separator: "/").map(String.init)
        for component in components {
            if component == ".textra"
                || component == ".git"
                || component == ".DS_Store"
                || component == ".Trash"
                || component == ".Spotlight-V100"
                || component == ".fseventsd" {
                return true
            }
            if component.hasPrefix("workspace") && components.contains(".obsidian") {
                return true
            }
        }

        let filename = components.last ?? normalized
        let lower = filename.lowercased()
        if lower == ".ds_store"
            || lower.hasSuffix(".swp")
            || lower.hasSuffix(".swo")
            || lower.hasSuffix(".tmp")
            || lower.hasSuffix("~")
            || filename.hasPrefix(".#")
            || filename.hasPrefix("._") {
            return true
        }
        return false
    }

    /// Marks `relativePath` as an internal write performed by Textra.
    public func recordInternalWrite(relativePath: String, at date: Date = Date()) {
        let normalized = normalize(relativePath)
        guard !normalized.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        pruneExpired(before: date.addingTimeInterval(-5.0))
        recentInternalWrites[normalized] = date
    }

    /// Returns true if `relativePath` matches a recent internal write within `graceInterval`.
    public func shouldSuppressExternalEvent(
        relativePath: String,
        at date: Date = Date(),
        graceInterval: TimeInterval = 1.5
    ) -> Bool {
        let normalized = normalize(relativePath)
        guard !normalized.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        pruneExpired(before: date.addingTimeInterval(-max(graceInterval, 5.0)))
        if let recordedAt = recentInternalWrites[normalized],
           date.timeIntervalSince(recordedAt) <= graceInterval {
            return true
        }
        return false
    }

    /// Filters raw vault-relative paths into an external change batch.
    public func filterExternalPaths(
        _ relativePaths: [String],
        at date: Date = Date(),
        graceInterval: TimeInterval = 1.5
    ) -> VaultFileChangeBatch {
        var accepted = Set<String>()
        for rawPath in relativePaths {
            let normalized = normalize(rawPath)
            guard !normalized.isEmpty else { continue }
            guard !Self.isIgnoredPath(normalized) else { continue }
            guard !shouldSuppressExternalEvent(relativePath: normalized, at: date, graceInterval: graceInterval) else {
                continue
            }
            accepted.insert(normalized)
        }
        return VaultFileChangeBatch(
            changedRelativePaths: accepted,
            requiresFullTreeRefresh: !accepted.isEmpty
        )
    }

    private func normalize(_ path: String) -> String {
        path.replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func pruneExpired(before cutoff: Date) {
        recentInternalWrites = recentInternalWrites.filter { $0.value >= cutoff }
    }
}

#if os(macOS)
/// Watches a vault directory tree using macOS FSEvents and emits debounced change batches.
public nonisolated final class VaultFileWatcher: @unchecked Sendable {
    public let vaultRootURL: URL
    public let evaluator: VaultExternalChangeEvaluator

    private let onChanges: @Sendable (VaultFileChangeBatch) -> Void
    private let queue = DispatchQueue(label: "com.textra.vault.fsevents", qos: .utility)
    private let stateLock = NSLock()
    private var stream: FSEventStreamRef?
    private var pendingPaths: Set<String> = []
    private var pendingRequiresTreeRefresh = false
    private var debounceWorkItem: DispatchWorkItem?

    public init(
        vaultRootURL: URL,
        evaluator: VaultExternalChangeEvaluator = VaultExternalChangeEvaluator(),
        onChanges: @escaping @Sendable (VaultFileChangeBatch) -> Void
    ) {
        self.vaultRootURL = vaultRootURL.standardizedFileURL
        self.evaluator = evaluator
        self.onChanges = onChanges
    }

    deinit {
        stop()
    }

    public func recordInternalWrite(relativePath: String) {
        evaluator.recordInternalWrite(relativePath: relativePath)
    }

    public func start() {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard stream == nil else { return }

        let rootPath = vaultRootURL.path as CFString
        let pathsToWatch = [rootPath] as CFArray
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
            { _, clientCallBackInfo, numEvents, eventPaths, eventFlags, _ in
                guard let clientCallBackInfo else { return }
                let watcher = Unmanaged<VaultFileWatcher>.fromOpaque(clientCallBackInfo).takeUnretainedValue()
                let cfArray = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue()
                let count = min(numEvents, CFArrayGetCount(cfArray))
                var rawPaths: [String] = []
                var rescanHint = false
                for idx in 0..<count {
                    if let rawPtr = CFArrayGetValueAtIndex(cfArray, idx) {
                        let cfStr = Unmanaged<CFString>.fromOpaque(rawPtr).takeUnretainedValue()
                        rawPaths.append(cfStr as String)
                    }
                    let flag = eventFlags[idx]
                    if (flag & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs)) != 0
                        || (flag & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged)) != 0 {
                        rescanHint = true
                    }
                }
                watcher.receiveRawEvents(paths: rawPaths, rescanHint: rescanHint)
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
        pendingPaths.removeAll()
        pendingRequiresTreeRefresh = false
        stateLock.unlock()

        if let activeStream {
            FSEventStreamStop(activeStream)
            FSEventStreamInvalidate(activeStream)
            FSEventStreamRelease(activeStream)
        }
    }

    private func receiveRawEvents(paths: [String], rescanHint: Bool) {
        let rootPath = vaultRootURL.path
        let now = Date()
        var acceptedForEvent: [String] = []

        for absPath in paths {
            let standardized = URL(fileURLWithPath: absPath).standardizedFileURL.path
            guard standardized.hasPrefix(rootPath) else { continue }
            var rel = String(standardized.dropFirst(rootPath.count))
            if rel.hasPrefix("/") { rel.removeFirst() }
            guard !rel.isEmpty else { continue }
            acceptedForEvent.append(rel)
        }

        let batch = evaluator.filterExternalPaths(acceptedForEvent, at: now)
        guard !batch.isEmpty || rescanHint else { return }

        stateLock.lock()
        pendingPaths.formUnion(batch.changedRelativePaths)
        if rescanHint || !batch.changedRelativePaths.isEmpty {
            pendingRequiresTreeRefresh = true
        }
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.flushPendingBatch()
        }
        debounceWorkItem = workItem
        stateLock.unlock()

        queue.asyncAfter(deadline: .now() + 0.25, execute: workItem)
    }

    private func flushPendingBatch() {
        stateLock.lock()
        let paths = pendingPaths
        let refresh = pendingRequiresTreeRefresh
        pendingPaths.removeAll()
        pendingRequiresTreeRefresh = false
        debounceWorkItem = nil
        stateLock.unlock()

        let batch = VaultFileChangeBatch(
            changedRelativePaths: paths,
            requiresFullTreeRefresh: refresh
        )
        guard !batch.isEmpty else { return }
        onChanges(batch)
    }
}
#elseif os(iOS)
private nonisolated final class IOSVaultFilePresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue

    private let onRawPathChange: @Sendable (String?, Bool) -> Void

    init(rootURL: URL, onRawPathChange: @escaping @Sendable (String?, Bool) -> Void) {
        self.presentedItemURL = rootURL
        let opQueue = OperationQueue()
        opQueue.maxConcurrentOperationCount = 1
        opQueue.name = "com.textra.vault.filepresenter"
        self.presentedItemOperationQueue = opQueue
        self.onRawPathChange = onRawPathChange
        super.init()
    }

    func presentedItemDidChange() {
        onRawPathChange(nil, true)
    }

    func presentedSubitemDidAppear(at url: URL) {
        onRawPathChange(url.path, true)
    }

    func presentedSubitemDidChange(at url: URL) {
        onRawPathChange(url.path, true)
    }

    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) {
        onRawPathChange(oldURL.path, true)
        onRawPathChange(newURL.path, true)
    }

    func accommodatePresentedSubitemDeletion(at url: URL, completionHandler: @escaping (Error?) -> Void) {
        onRawPathChange(url.path, true)
        completionHandler(nil)
    }
}

/// Watches a vault directory tree on iOS/iPadOS using `NSFilePresenter` and emits debounced change batches.
public nonisolated final class VaultFileWatcher: @unchecked Sendable {
    public let vaultRootURL: URL
    public let evaluator: VaultExternalChangeEvaluator

    private let onChanges: @Sendable (VaultFileChangeBatch) -> Void
    private let debounceInterval: TimeInterval
    private let queue = DispatchQueue(label: "com.textra.vault.iospresenter", qos: .utility)
    private let stateLock = NSLock()
    private var presenter: IOSVaultFilePresenter?
    private var pendingPaths: Set<String> = []
    private var pendingRequiresTreeRefresh = false
    private var debounceWorkItem: DispatchWorkItem?

    public init(
        vaultRootURL: URL,
        evaluator: VaultExternalChangeEvaluator = VaultExternalChangeEvaluator(),
        debounceInterval: TimeInterval = 0.35,
        onChanges: @escaping @Sendable (VaultFileChangeBatch) -> Void
    ) {
        self.vaultRootURL = vaultRootURL.resolvingSymlinksInPath().standardizedFileURL
        self.evaluator = evaluator
        self.debounceInterval = debounceInterval
        self.onChanges = onChanges
    }

    deinit {
        stop()
    }

    public func recordInternalWrite(relativePath: String) {
        evaluator.recordInternalWrite(relativePath: relativePath)
    }

    public func start() {
        stateLock.lock()
        guard presenter == nil else {
            stateLock.unlock()
            return
        }
        let created = IOSVaultFilePresenter(rootURL: vaultRootURL) { [weak self] absPath, rescanHint in
            self?.receiveRawEvent(absPath: absPath, rescanHint: rescanHint)
        }
        presenter = created
        stateLock.unlock()

        NSFileCoordinator.addFilePresenter(created)
    }

    public func stop() {
        stateLock.lock()
        let activePresenter = presenter
        presenter = nil
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        pendingPaths.removeAll()
        pendingRequiresTreeRefresh = false
        stateLock.unlock()

        if let activePresenter {
            NSFileCoordinator.removeFilePresenter(activePresenter)
        }
    }

    private func receiveRawEvent(absPath: String?, rescanHint: Bool) {
        let now = Date()
        var accepted: [String] = []
        if let absPath {
            let rootPath = vaultRootURL.path
            let standardized = URL(fileURLWithPath: absPath).resolvingSymlinksInPath().standardizedFileURL.path
            if standardized.hasPrefix(rootPath) {
                var rel = String(standardized.dropFirst(rootPath.count))
                if rel.hasPrefix("/") { rel.removeFirst() }
                if !rel.isEmpty {
                    accepted.append(rel)
                }
            }
        }

        let batch = evaluator.filterExternalPaths(accepted, at: now)
        if !accepted.isEmpty && batch.isEmpty && !rescanHint {
            return
        }
        guard !batch.isEmpty || rescanHint else { return }

        stateLock.lock()
        pendingPaths.formUnion(batch.changedRelativePaths)
        if rescanHint || !batch.changedRelativePaths.isEmpty {
            pendingRequiresTreeRefresh = true
        }
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.flushPendingBatch()
        }
        debounceWorkItem = workItem
        let delay = debounceInterval
        stateLock.unlock()

        queue.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func flushPendingBatch() {
        stateLock.lock()
        let paths = pendingPaths
        let refresh = pendingRequiresTreeRefresh
        pendingPaths.removeAll()
        pendingRequiresTreeRefresh = false
        debounceWorkItem = nil
        stateLock.unlock()

        let batch = VaultFileChangeBatch(
            changedRelativePaths: paths,
            requiresFullTreeRefresh: refresh
        )
        guard !batch.isEmpty else { return }
        onChanges(batch)
    }
}
#endif
