//
//  IOSWatchConnectivityManager.swift
//  Textra
//
//  iOS WatchConnectivity coordinator syncing offline vault snapshots and
//  thumbnails to Apple Watch and applying incoming Watch dictations & task toggles.
//

#if os(iOS)
import Foundation
import Observation
import WatchConnectivity
import ImageIO
import UniformTypeIdentifiers

/// Bridges the active iOS vault with the paired Apple Watch app via `WCSession`.
@MainActor
@Observable
public final class IOSWatchConnectivityManager: NSObject {
    private enum Keys {
        static let processedActionIDs = "textra.watch.processedActionIDs"
        static let watchWantsImages = "textra.watch.watchWantsImages"
    }

    public private(set) var isSupported: Bool = WCSession.isSupported()
    public private(set) var isPaired: Bool = false
    public private(set) var isWatchAppInstalled: Bool = false
    public private(set) var isReachable: Bool = false
    public private(set) var isSyncing: Bool = false
    public private(set) var lastSyncedAt: Date?
    public private(set) var lastErrorMessage: String?

    @ObservationIgnored
    private weak var workspace: WorkspaceState?
    @ObservationIgnored
    private var debounceTask: Task<Void, Never>?
    @ObservationIgnored
    private var processedActionIDs: [String] = []
    @ObservationIgnored
    private var watchWantsImages: Bool = false
    @ObservationIgnored
    private var knownWatchImageHashes: [String: String] = [:]

    public override init() {
        super.init()
        processedActionIDs = UserDefaults.standard.stringArray(forKey: Keys.processedActionIDs) ?? []
        watchWantsImages = UserDefaults.standard.bool(forKey: Keys.watchWantsImages)
    }

    /// Binds workspace state and activates `WCSession`.
    public func configure(workspace: WorkspaceState) {
        self.workspace = workspace
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        refreshSessionFlags()
    }

    public func refreshSessionFlags() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        isPaired = session.isPaired
        isWatchAppInstalled = session.isWatchAppInstalled
        isReachable = session.isReachable
    }

    /// Schedules a debounced vault snapshot push to Apple Watch.
    public func scheduleSync(
        immediate: Bool = false,
        includeImages: Bool? = nil,
        knownImageHashes: [String: String]? = nil
    ) {
        if let includeImages {
            watchWantsImages = includeImages
            UserDefaults.standard.set(includeImages, forKey: Keys.watchWantsImages)
        }
        if let knownImageHashes {
            knownWatchImageHashes = knownImageHashes
        }

        guard let workspace, workspace.settings.watchSyncEnabled else { return }
        guard WCSession.isSupported() else { return }

        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            if !immediate {
                try? await Task.sleep(for: .milliseconds(900))
            }
            guard !Task.isCancelled else { return }
            await self?.performSyncNow()
        }
    }

    /// Builds and dispatches the current vault manifest (and requested image thumbnails) immediately.
    public func performSyncNow() async {
        guard let workspace,
              workspace.settings.watchSyncEnabled,
              WCSession.isSupported() else { return }

        let session = WCSession.default
        if session.activationState != .activated {
            session.delegate = self
            session.activate()
        }
        refreshSessionFlags()
        guard session.isPaired, session.isWatchAppInstalled else { return }

        guard let rootURL = workspace.vaultManager.activeVaultURL,
              let activeVault = workspace.vaultManager.activeVault else {
            return
        }

        isSyncing = true
        defer { isSyncing = false }

        let allVaultFiles = Self.collectVisibleFilePaths(nodes: workspace.vaultManager.rootNodes)
        let dailySpec = PeriodicNotesEngine.spec(
            for: Date(),
            granularity: .daily,
            dailyFolder: workspace.settings.dailyNotesFolder
        )
        let entries = Array(workspace.vaultManager.linkIndex.entriesByPath.values)

        var inputNotes: [WatchSnapshotInputNote] = []
        inputNotes.reserveCapacity(entries.count)

        let fm = FileManager.default
        for entry in entries {
            let fileURL = rootURL.appendingPathComponent(entry.relativePath)
            guard let rawText = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
            let attrs = try? fm.attributesOfItem(atPath: fileURL.path)
            let modifiedAt = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
            let isEncrypted = NoteEncryptionEngine.isEncryptedMarkdown(rawText)

            var resolvedImages: [String] = []
            if !isEncrypted {
                let rawTargets = WatchSnapshotBuilder.extractImageReferences(from: rawText)
                for target in rawTargets {
                    if let resolved = VaultAssetResolver.resolveAssetRelativePath(
                        target,
                        fromNotePath: entry.relativePath,
                        allVaultFiles: allVaultFiles,
                        vaultRootURL: rootURL
                    ) {
                        resolvedImages.append(resolved)
                    } else {
                        resolvedImages.append(target)
                    }
                }
            }

            inputNotes.append(WatchSnapshotInputNote(
                relativePath: entry.relativePath,
                title: entry.title,
                modifiedAt: modifiedAt,
                isBookmarked: workspace.vaultManager.isBookmarked(relativePath: entry.relativePath),
                isDailyNote: entry.relativePath == dailySpec.relativePath,
                rawMarkdown: rawText,
                imagePaths: resolvedImages
            ))
        }

        var manifest = WatchSnapshotBuilder.buildManifest(
            vaultName: activeVault.name,
            notes: inputNotes,
            dailyNoteRelativePath: inputNotes.contains(where: { $0.isDailyNote }) ? dailySpec.relativePath : nil,
            scope: workspace.settings.watchSyncScope,
            scopeFolder: workspace.settings.watchSyncFolder,
            lockedPolicy: workspace.settings.watchLockedNotePolicy
        )

        var uniqueImageRelPaths: [String] = []
        var seenImg: Set<String> = []
        for note in manifest.notes where !note.isEncrypted {
            for rel in note.imageAssetPaths where seenImg.insert(rel).inserted {
                uniqueImageRelPaths.append(rel)
            }
        }

        var preparedThumbnails: [(relativePath: String, sha256: String, data: Data)] = []
        var imageDescriptors: [WatchImageDescriptor] = []

        if watchWantsImages && !uniqueImageRelPaths.isEmpty {
            let imageResult = await Task.detached(priority: .utility) {
                Self.buildImageThumbnails(relativePaths: uniqueImageRelPaths, rootURL: rootURL)
            }.value
            imageDescriptors = imageResult.descriptors
            preparedThumbnails = imageResult.thumbnails
        }
        manifest.images = imageDescriptors

        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let manifestData = try encoder.encode(manifest)
            let transferDir = fm.temporaryDirectory.appendingPathComponent("TextraWatchSync", isDirectory: true)
            try? fm.createDirectory(at: transferDir, withIntermediateDirectories: true)

            let manifestFile = transferDir.appendingPathComponent("manifest-\(UUID().uuidString).json")
            try manifestData.write(to: manifestFile, options: [.atomic])

            session.transferFile(
                manifestFile,
                metadata: [WatchSyncConstants.wcPayloadKindKey: WatchSyncConstants.wcManifestKind]
            )

            // Push missing thumbnails up to budget.
            for thumb in preparedThumbnails where knownWatchImageHashes[thumb.relativePath] != thumb.sha256 {
                let imgFile = transferDir.appendingPathComponent("img-\(UUID().uuidString).jpg")
                try thumb.data.write(to: imgFile, options: [.atomic])
                session.transferFile(
                    imgFile,
                    metadata: [
                        WatchSyncConstants.wcPayloadKindKey: WatchSyncConstants.wcImageKind,
                        WatchSyncConstants.wcRelativePathKey: thumb.relativePath,
                        WatchSyncConstants.wcSHA256Key: thumb.sha256
                    ]
                )
                knownWatchImageHashes[thumb.relativePath] = thumb.sha256
            }

            let summary = WatchWidgetSummary(
                vaultName: manifest.vaultName,
                openTaskCount: manifest.tasks.count,
                topTaskTitle: manifest.tasks.first?.text,
                noteCount: manifest.notes.count,
                lastSyncedAt: manifest.syncedAt
            )
            if let summaryData = try? encoder.encode(summary) {
                try? session.updateApplicationContext([WatchSyncConstants.wcContextSummaryKey: summaryData])
            }

            lastSyncedAt = Date()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Incoming Watch Actions

    private func handleIncomingPayloadData(_ data: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let action = try? decoder.decode(WatchToPhoneAction.self, from: data) else { return }

        let idStr = action.id.uuidString
        guard !processedActionIDs.contains(idStr) else { return }
        processedActionIDs.append(idStr)
        if processedActionIDs.count > 200 {
            processedActionIDs.removeFirst(processedActionIDs.count - 200)
        }
        UserDefaults.standard.set(processedActionIDs, forKey: Keys.processedActionIDs)

        guard let workspace else { return }

        switch action.kind {
        case .requestSync:
            scheduleSync(
                immediate: true,
                includeImages: action.includeImages,
                knownImageHashes: action.knownImageHashes
            )

        case .createOrAppendNote:
            guard let body = action.markdownBody?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !body.isEmpty else { return }
            let destination = action.destination ?? .newNote

            do {
                switch destination {
                case .newNote:
                    let folder = workspace.settings.watchCaptureFolder
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    let targetFolder = folder.isEmpty ? nil : folder
                    let existingNames = existingNoteBasenames(inFolder: targetFolder, workspace: workspace)
                    let uniqueTitle = WatchSnapshotBuilder.buildUniqueWatchNoteName(
                        suggestedTitle: action.suggestedTitle ?? "",
                        existingBasenames: existingNames
                    )
                    let fullContent = "# \(uniqueTitle)\n\n\(body)\n"
                    let createdRel = try workspace.vaultManager.createNote(
                        named: uniqueTitle,
                        inFolder: targetFolder,
                        initialContent: fullContent,
                        syntax: workspace.settings.syntaxExtensions
                    )
                    workspace.refreshOpenTabsFromDisk(paths: [createdRel])
                    workspace.showStatusBanner("Saved Watch note: \(uniqueTitle)")

                case .appendDailyNote:
                    let relPath = try workspace.vaultManager.openOrCreateDailyNote(
                        for: Date(),
                        folderName: workspace.settings.dailyNotesFolder,
                        syntax: workspace.settings.syntaxExtensions
                    )
                    let note = try workspace.vaultManager.readNote(relativePath: relPath)
                    let updated = WatchSnapshotBuilder.formatDailyNoteAppend(
                        existingContent: note.rawText,
                        dictatedMarkdown: body,
                        timestamp: action.createdAt
                    )
                    try workspace.vaultManager.writeNote(
                        relativePath: relPath,
                        content: updated,
                        syntax: workspace.settings.syntaxExtensions
                    )
                    workspace.refreshOpenTabsFromDisk(paths: [relPath])
                    workspace.showStatusBanner("Appended Watch dictation to Daily Note")
                }
                scheduleSync(immediate: true)
            } catch {
                lastErrorMessage = error.localizedDescription
            }

        case .toggleTask:
            guard let relPath = action.noteRelativePath,
                  let lineNum = action.lineNumber,
                  let expectedText = action.expectedTaskText,
                  let newCompleted = action.newCompleted else { return }

            do {
                let note = try workspace.vaultManager.readNote(relativePath: relPath)
                guard !NoteEncryptionEngine.isEncryptedMarkdown(note.rawText) else { return }
                guard let updated = WatchSnapshotBuilder.applyTaskToggle(
                    in: note.rawText,
                    lineNumber: lineNum,
                    expectedText: expectedText,
                    newCompleted: newCompleted
                ) else { return }

                try workspace.vaultManager.writeNote(
                    relativePath: relPath,
                    content: updated,
                    syntax: workspace.settings.syntaxExtensions
                )
                workspace.refreshOpenTabsFromDisk(paths: [relPath])
                scheduleSync(immediate: true)
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Private Helpers

    private func existingNoteBasenames(inFolder folder: String?, workspace: WorkspaceState) -> Set<String> {
        guard let rootURL = workspace.vaultManager.activeVaultURL else { return [] }
        let targetDir = folder.map { rootURL.appendingPathComponent($0, isDirectory: true) } ?? rootURL
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: targetDir.path) else { return [] }
        return Set(items.filter { $0.lowercased().hasSuffix(".md") }.map { ($0 as NSString).deletingPathExtension })
    }

    private static func collectVisibleFilePaths(nodes: [VaultNode]) -> [String] {
        var result: [String] = []
        for node in nodes {
            if let children = node.children {
                result.append(contentsOf: collectVisibleFilePaths(nodes: children))
            } else if node.kind != .folder {
                result.append(node.relativePath)
            }
        }
        return result
    }

    private nonisolated static func buildImageThumbnails(
        relativePaths: [String],
        rootURL: URL
    ) -> (descriptors: [WatchImageDescriptor], thumbnails: [(relativePath: String, sha256: String, data: Data)]) {
        var descriptors: [WatchImageDescriptor] = []
        var thumbnails: [(relativePath: String, sha256: String, data: Data)] = []
        var cumulativeBytes: Int64 = 0

        for relPath in relativePaths {
            let fileURL = rootURL.appendingPathComponent(relPath)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            guard let jpegData = downscaleToJPEG(url: fileURL) else { continue }
            if cumulativeBytes + Int64(jpegData.count) > WatchSyncConstants.defaultImageCacheBudgetBytes {
                break
            }
            cumulativeBytes += Int64(jpegData.count)
            let hash = WatchSnapshotBuilder.sha256Hex(jpegData)
            descriptors.append(WatchImageDescriptor(relativePath: relPath, sha256Hash: hash, byteSize: jpegData.count))
            thumbnails.append((relativePath: relPath, sha256: hash, data: jpegData))
        }
        return (descriptors, thumbnails)
    }

    private nonisolated static func downscaleToJPEG(url: URL) -> Data? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: WatchSyncConstants.maxThumbnailPixelSize,
            kCGImageSourceShouldCacheImmediately: false
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return nil }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return nil }
        let destOpts: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: WatchSyncConstants.thumbnailJPEGQuality
        ]
        CGImageDestinationAddImage(dest, cgImage, destOpts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }
}

// MARK: - WCSessionDelegate

extension IOSWatchConnectivityManager: WCSessionDelegate {
    nonisolated public func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let errText = error?.localizedDescription
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.refreshSessionFlags()
            if let errText {
                self.lastErrorMessage = errText
            } else if activationState == .activated {
                self.scheduleSync(immediate: true)
            }
        }
    }

    nonisolated public func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated public func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated public func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in
            self?.refreshSessionFlags()
        }
    }

    nonisolated public func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in
            self?.refreshSessionFlags()
        }
    }

    nonisolated public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let data = userInfo[WatchSyncConstants.wcActionPayloadKey] as? Data else { return }
        Task { @MainActor [weak self] in
            self?.handleIncomingPayloadData(data)
        }
    }

    nonisolated public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message[WatchSyncConstants.wcActionPayloadKey] as? Data else { return }
        Task { @MainActor [weak self] in
            self?.handleIncomingPayloadData(data)
        }
    }

    nonisolated public func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        if let data = message[WatchSyncConstants.wcActionPayloadKey] as? Data {
            Task { @MainActor [weak self] in
                self?.handleIncomingPayloadData(data)
            }
        }
        replyHandler(["status": "ok"])
    }
}
#endif
