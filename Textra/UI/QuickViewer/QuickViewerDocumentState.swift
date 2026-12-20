//
//  QuickViewerDocumentState.swift
//  Textra
//
//  Standalone per-window @Observable document state for Open With Textra / Quick Viewer.
//  Manages file I/O, debounced auto-save, single-file external change detection,
//  standalone AES-256-GCM encryption, single-file tools, Export/Print, and Add-to-Vault.
//

import Foundation
import SwiftUI
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif
import Observation

public struct QuickViewerPendingLinkNavigation: Identifiable, Equatable {
    public let id = UUID()
    public let targetURL: URL
    public let displayName: String
    public let headingAnchor: String?
    public let requiresSandboxAccess: Bool
}

/// @MainActor controller for a single standalone Quick Viewer window.
@MainActor
@Observable
public final class QuickViewerDocumentState: Identifiable {
    public let id = UUID()
    public let fileURL: URL
    public let canonicalURL: URL
    public let fileKind: VaultFileKind
    public let title: String
    public let settings: AppSettings
    public let workspace: WorkspaceState

    #if os(macOS)
    public weak var hostWindow: NSWindow?
    #endif

    public var rawText: String = ""
    public var isEncrypted: Bool = false
    public var isDirty: Bool = false {
        didSet {
            if isDirty != oldValue {
                onDirtyStateChanged?(isDirty)
            }
        }
    }
    public var lastSavedAt: Date?
    public var lastKnownDiskHash: String?
    public var diskFileSizeBytes: Int64 = 0
    public var externalConflict: ExternalFileConflict?
    public var lastErrorMessage: String?
    public var statusBannerMessage: String?

    // Isolated per-window viewing & editing state (Markdown defaults to Reading View).
    public var editorMode: EditorMode = .standard
    public var standardSubMode: StandardEditorSubMode = .reading
    public var isSplitPreviewEnabled: Bool = false
    public var isOutlinerActive: Bool = false
    public var outlinerLineRange: ClosedRange<Int> = 0...0
    public var isKanbanSourceMode: Bool = false
    public var isRightInspectorVisible: Bool = false

    public var cursorLine: Int = 1
    public var scrollTargetLine: Int?
    public var navigationHighlightLine: Int?
    public var navigationHighlightToken: UUID?

    // Attached sheets & popovers.
    public var isExportSheetPresented = false
    public var exportOptions = NoteExportOptions()
    public var isVoiceRecorderPresented = false
    public var isTableEditorPresented = false
    public var activeTableEditContext: TableEditContext?
    public var isAddToVaultPopoverPresented = false
    public var isFirstTimeEncryptionNoticePresented = false
    public var isEncryptSheetPresented = false
    public var isChangePasswordSheetPresented = false
    public var isDecryptSheetPresented = false
    public var pendingLinkNavigation: QuickViewerPendingLinkNavigation?

    // Window lifecycle hooks populated by QuickViewerWindowController.
    public var onDirtyStateChanged: ((Bool) -> Void)?
    public var onRequestCloseWindow: (() -> Void)?
    public var onRequestOpenMainWorkspace: (() -> Void)?
    public var onRequestOpenSiblingFile: ((URL, String?) -> Void)?
    public var onRequestReplaceCurrentFile: ((URL, String?) -> Void)?

    private var hasSecurityScopedAccess = false
    private var didCleanUp = false
    private var saveDebounceTask: Task<Void, Never>?
    private var statusDismissTask: Task<Void, Never>?
    private var fileWatcher: SingleFileWatcher?
    private let encryptionSession = EncryptedNoteSessionStore()

    public init(fileURL: URL, workspace: WorkspaceState) {
        self.fileURL = fileURL
        self.canonicalURL = QuickViewerSupportedFile.canonicalURL(for: fileURL)
        self.fileKind = QuickViewerSupportedFile.fileKind(for: fileURL) ?? .markdown
        self.title = QuickViewerSupportedFile.displayTitle(for: fileURL)
        self.settings = workspace.settings
        self.workspace = workspace

        self.hasSecurityScopedAccess = fileURL.startAccessingSecurityScopedResource()
        loadInitialFromDisk()
        startWatcher()
    }

    private var sessionKey: String {
        canonicalURL.path
    }

    public var isLocked: Bool {
        isEncrypted && !encryptionSession.isUnlocked(sessionKey)
    }

    public var isKanbanDocument: Bool {
        fileKind == .markdown
            && !isLocked
            && settings.isPluginEnabled(.kanban)
            && KanbanEngine.isKanbanDocument(rawText)
    }

    public var isShowingKanbanBoard: Bool {
        isKanbanDocument && !isKanbanSourceMode
    }

    public var canShowSplitPreview: Bool {
        fileKind == .markdown && !isLocked && !isShowingKanbanBoard && !isOutlinerActive
    }

    public var vaultMembership: QuickViewerVaultMembership {
        QuickViewerVaultMembership.evaluate(
            fileURL: canonicalURL,
            activeVaultURL: workspace.vaultManager.activeVaultURL,
            savedVaults: workspace.vaultManager.savedVaults
        )
    }

    // MARK: - Loading & Saving

    private func loadInitialFromDisk() {
        do {
            let data = try Data(contentsOf: fileURL)
            guard let text = String(data: data, encoding: .utf8) else {
                lastErrorMessage = L10n.tr("quickViewer.readError")
                return
            }
            rawText = text
            diskFileSizeBytes = Int64(data.count)
            lastKnownDiskHash = ExternalConflictHelper.sha256Hex(of: data)
            isEncrypted = (fileKind == .markdown) && NoteEncryptionEngine.isEncryptedMarkdown(text)
            isDirty = false
            lastSavedAt = Date()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func startWatcher() {
        let watcher = SingleFileWatcher(fileURL: canonicalURL) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleExternalFileChanged()
            }
        }
        watcher.start()
        self.fileWatcher = watcher
    }

    public func updateText(_ newValue: String) {
        guard !isLocked else { return }
        guard rawText != newValue else { return }
        rawText = newValue
        isDirty = true
        scheduleDebouncedSave()
    }

    private func scheduleDebouncedSave() {
        saveDebounceTask?.cancel()
        saveDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self?.saveImmediately()
        }
    }

    public func saveImmediately(isManualSave: Bool = false) {
        saveDebounceTask?.cancel()
        saveDebounceTask = nil

        if isManualSave
            && !isLocked
            && fileKind == .markdown
            && settings.isPluginEnabled(.linter)
            && settings.linterSettings.lintOnManualSave {
            let result = MarkdownLinterEngine.lint(rawText, settings: settings.linterSettings)
            if result.didChange {
                rawText = result.formattedText
                isDirty = true
            }
        }

        guard isDirty, !isLocked else { return }

        do {
            let diskText: String
            if isEncrypted {
                guard let session = encryptionSession.session(for: sessionKey) else {
                    return
                }
                diskText = try NoteEncryptionEngine.encryptWithDerivedKey(
                    plaintext: rawText,
                    key: session.key,
                    salt: session.salt,
                    iterations: session.iterations,
                    hint: session.hint
                )
                encryptionSession.touch(sessionKey)
            } else {
                diskText = rawText
            }

            fileWatcher?.recordInternalWrite()
            try diskText.write(to: fileURL, atomically: true, encoding: .utf8)

            let diskData = Data(diskText.utf8)
            diskFileSizeBytes = Int64(diskData.count)
            lastKnownDiskHash = ExternalConflictHelper.sha256Hex(of: diskData)
            isDirty = false
            lastSavedAt = Date()
            externalConflict = nil

            syncVaultIndexIfInsideActiveVault(diskText: diskText)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func syncVaultIndexIfInsideActiveVault(diskText: String) {
        if case .insideActiveVault(let relPath) = vaultMembership,
           fileKind == .markdown {
            workspace.vaultManager.linkIndex.updateNote(
                relativePath: relPath,
                rawText: diskText,
                syntax: settings.syntaxExtensions
            )
        }
    }

    // MARK: - External File Changes & Conflict Resolution

    public func handleExternalFileChanged() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            if isDirty {
                externalConflict = ExternalFileConflict(
                    relativePath: fileURL.lastPathComponent,
                    diskModifiedAt: nil,
                    isDiskDeleted: true,
                    isDiskEncrypted: false,
                    diskContentHash: nil
                )
            } else {
                onRequestCloseWindow?()
            }
            return
        }

        guard let data = try? Data(contentsOf: fileURL) else { return }
        let diskHash = ExternalConflictHelper.sha256Hex(of: data)
        if diskHash == lastKnownDiskHash {
            return
        }

        let attrs = try? fm.attributesOfItem(atPath: fileURL.path)
        let modDate = attrs?[.modificationDate] as? Date
        let utf8Text = String(data: data, encoding: .utf8) ?? ""
        let diskIsEncrypted = (fileKind == .markdown) && NoteEncryptionEngine.isEncryptedMarkdown(utf8Text)

        if !isDirty {
            applyDiskContentCleanly(
                utf8Text: utf8Text,
                dataCount: Int64(data.count),
                diskHash: diskHash,
                isDiskEncrypted: diskIsEncrypted
            )
            showStatusBanner("Reloaded external changes")
        } else {
            externalConflict = ExternalFileConflict(
                relativePath: fileURL.lastPathComponent,
                diskModifiedAt: modDate,
                isDiskDeleted: false,
                isDiskEncrypted: diskIsEncrypted,
                diskContentHash: diskHash
            )
        }
    }

    private func applyDiskContentCleanly(
        utf8Text: String,
        dataCount: Int64,
        diskHash: String,
        isDiskEncrypted: Bool
    ) {
        diskFileSizeBytes = dataCount
        lastKnownDiskHash = diskHash
        isEncrypted = isDiskEncrypted
        externalConflict = nil
        isDirty = false

        if isDiskEncrypted {
            if let session = encryptionSession.session(for: sessionKey),
               let decrypted = try? NoteEncryptionEngine.decryptWithDerivedKey(rawText: utf8Text, key: session.key) {
                rawText = decrypted.plaintext
            } else {
                encryptionSession.lock(sessionKey)
                rawText = utf8Text
            }
        } else {
            encryptionSession.lock(sessionKey)
            rawText = utf8Text
        }
    }

    public func resolveConflictReloadFromDisk() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let utf8Text = String(data: data, encoding: .utf8) else {
            externalConflict = nil
            onRequestCloseWindow?()
            return
        }
        let diskHash = ExternalConflictHelper.sha256Hex(of: data)
        let diskIsEncrypted = (fileKind == .markdown) && NoteEncryptionEngine.isEncryptedMarkdown(utf8Text)
        encryptionSession.lock(sessionKey)
        applyDiskContentCleanly(
            utf8Text: utf8Text,
            dataCount: Int64(data.count),
            diskHash: diskHash,
            isDiskEncrypted: diskIsEncrypted
        )
        showStatusBanner("Reloaded '\(fileURL.lastPathComponent)' from disk")
    }

    public func resolveConflictKeepLocal() {
        externalConflict = nil
        isDirty = true
        saveImmediately()
        showStatusBanner("Kept local edits and saved '\(fileURL.lastPathComponent)'")
    }

    public func resolveConflictSaveCopy() {
        let conflictName = ExternalConflictHelper.conflictCopyPath(for: fileURL.lastPathComponent)
        let conflictURL = fileURL.deletingLastPathComponent().appendingPathComponent(conflictName)
        do {
            try rawText.write(to: conflictURL, atomically: true, encoding: .utf8)
            resolveConflictReloadFromDisk()
            showStatusBanner("Saved conflict copy '\(conflictName)'")
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    // MARK: - View Modes & Single-File Tools

    public func setEditorMode(_ mode: EditorMode) {
        editorMode = mode
        if mode == .simplified && isOutlinerActive {
            isOutlinerActive = false
        }
    }

    public func setStandardSubMode(_ subMode: StandardEditorSubMode) {
        editorMode = .standard
        standardSubMode = subMode
        if subMode == .reading && isSplitPreviewEnabled {
            isSplitPreviewEnabled = false
        }
        if isOutlinerActive {
            isOutlinerActive = false
        }
    }

    public func toggleSplitPreview() {
        guard canShowSplitPreview else { return }
        isSplitPreviewEnabled.toggle()
        if isSplitPreviewEnabled && editorMode == .standard && standardSubMode == .reading {
            standardSubMode = .livePreview
        }
    }

    public func toggleOutliner() {
        guard fileKind == .markdown, !isLocked else { return }
        if isOutlinerActive {
            isOutlinerActive = false
        } else {
            let lineCount = max(1, rawText.components(separatedBy: "\n").count)
            outlinerLineRange = 0...(lineCount - 1)
            isOutlinerActive = true
        }
    }

    public func toggleKanbanSource() {
        isKanbanSourceMode.toggle()
    }

    public func toggleTaskCheckbox(atLine lineNumber: Int) {
        guard !isLocked else { return }
        let updated = MarkdownSerializer.togglingTask(atLine: lineNumber, in: rawText)
        updateText(updated)
    }

    @discardableResult
    public func lintDocument(showBanner: Bool = true) -> MarkdownLintResult? {
        guard settings.isPluginEnabled(.linter),
              fileKind == .markdown,
              !isLocked else {
            return nil
        }
        let result = MarkdownLinterEngine.lint(rawText, settings: settings.linterSettings)
        if result.didChange {
            updateText(result.formattedText)
            if showBanner {
                let count = max(1, result.appliedRuleCount)
                let noun = count == 1 ? "rule" : "rules"
                showStatusBanner("Linter: \(count) \(noun) applied")
            }
        } else if showBanner {
            showStatusBanner("Linter: Note is already clean")
        }
        return result
    }

    public func openTableEditor() {
        guard fileKind == .markdown, !isLocked else { return }
        if let existing = AdvancedTablesEngine.extractTable(from: rawText, atLine: cursorLine) {
            activeTableEditContext = TableEditContext(
                table: existing,
                existingRange: existing.startLine...existing.endLine,
                insertAtLine: nil
            )
        } else {
            let starter = EditableMarkdownTable(
                headers: ["Column 1", "Column 2", "Column 3"],
                alignments: [.left, .left, .left],
                rows: [
                    ["", "", ""],
                    ["", "", ""]
                ],
                outputFormat: settings.outlinerTablesOutputFormat
            )
            activeTableEditContext = TableEditContext(
                table: starter,
                existingRange: nil,
                insertAtLine: cursorLine
            )
        }
        isTableEditorPresented = true
    }

    public func currentEditableTable() -> EditableMarkdownTable {
        if let ctx = activeTableEditContext {
            return ctx.table
        }
        return EditableMarkdownTable(
            headers: ["Column 1", "Column 2"],
            alignments: [.left, .left],
            rows: [["", ""]]
        )
    }

    public func applyEditedTable(_ table: EditableMarkdownTable) {
        guard let ctx = activeTableEditContext else { return }
        let updated = AdvancedTablesEngine.replaceTable(
            in: rawText,
            targetRange: ctx.existingRange,
            insertAtLine: ctx.insertAtLine,
            with: table
        )
        updateText(updated)
        isTableEditorPresented = false
        activeTableEditContext = nil
        showStatusBanner("Updated Markdown table")
    }

    public func saveYAMLProperty(key: String, value: String, kind: PropertyValueKind) {
        guard !isLocked, fileKind == .markdown else { return }
        var doc = MarkdownParser.parse(rawText, syntax: settings.syntaxExtensions)
        if let idx = doc.frontmatter.firstIndex(where: { $0.key == key }) {
            doc.frontmatter[idx].value = value
            doc.frontmatter[idx].kind = kind
        } else {
            doc.frontmatter.append(YAMLProperty(key: key, value: value, kind: kind))
        }
        updateText(MarkdownSerializer.serialize(doc))
    }

    public func deleteYAMLProperty(key: String) {
        guard !isLocked, fileKind == .markdown else { return }
        var doc = MarkdownParser.parse(rawText, syntax: settings.syntaxExtensions)
        doc.frontmatter.removeAll { $0.key == key }
        updateText(MarkdownSerializer.serialize(doc))
    }

    public func openVoiceRecorder() {
        guard settings.isPluginEnabled(.voiceNotes),
              fileKind == .markdown,
              !isLocked else {
            return
        }
        isVoiceRecorderPresented = true
    }

    public func insertDictatedTranscript(_ transcript: String) {
        guard !isLocked, fileKind == .markdown else { return }
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let sep: String
        if rawText.isEmpty {
            sep = ""
        } else if rawText.hasSuffix("\n\n") {
            sep = ""
        } else if rawText.hasSuffix("\n") {
            sep = "\n"
        } else {
            sep = "\n\n"
        }
        updateText(rawText + sep + trimmed + "\n")
        showStatusBanner("Inserted dictated text")
    }

    public func jumpToLine(_ line: Int) {
        scrollTargetLine = line
        navigationHighlightLine = line
        navigationHighlightToken = UUID()
    }

    public func jumpToHeadingAnchor(_ rawAnchor: String) {
        let stripped = rawAnchor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return }
        let doc = MarkdownParser.parseCached(rawText, syntax: settings.syntaxExtensions)
        if let headingLine = MarkdownParser.findHeadingLine(matchingAnchor: stripped, in: doc.headings) {
            jumpToLine(headingLine)
            return
        }
        let withoutHash = stripped.hasPrefix("#") ? String(stripped.dropFirst()) : stripped
        let decoded = (withoutHash.removingPercentEncoding ?? withoutHash).trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = doc.headings.first(where: { $0.title.caseInsensitiveCompare(decoded) == .orderedSame }) {
            jumpToLine(exact.lineNumber)
        }
    }

    public func openWikilink(_ ref: WikilinkReference) {
        let rawTarget = ref.target.trimmingCharacters(in: .whitespacesAndNewlines)
        if rawTarget.isEmpty {
            if let heading = ref.heading, !heading.isEmpty {
                jumpToHeadingAnchor(heading)
            }
            return
        }

        let decodedTarget = rawTarget.removingPercentEncoding ?? rawTarget
        let fm = FileManager.default
        let parentURL = fileURL.deletingLastPathComponent()

        let candidateURLs: [URL]
        if let fileLinkURL = URL(string: rawTarget), fileLinkURL.isFileURL {
            candidateURLs = [fileLinkURL.standardizedFileURL]
        } else if !(decodedTarget as NSString).pathExtension.isEmpty {
            candidateURLs = [parentURL.appendingPathComponent(decodedTarget).standardizedFileURL]
        } else {
            candidateURLs = [
                decodedTarget,
                "\(decodedTarget).md",
                "\(decodedTarget).markdown",
                "\(decodedTarget).canvas",
                "\(decodedTarget).textrasketch"
            ].map { parentURL.appendingPathComponent($0).standardizedFileURL }
        }

        for candidateURL in candidateURLs {
            if QuickViewerSupportedFile.isSupported(url: candidateURL),
               fm.isReadableFile(atPath: candidateURL.path) {
                presentPendingNavigation(to: candidateURL, headingAnchor: ref.heading, requiresSandboxAccess: false)
                return
            }
        }

        if let vaultRoot = workspace.vaultManager.activeVaultURL {
            var vaultKeys = [decodedTarget]
            let lower = decodedTarget.lowercased()
            if lower.hasSuffix(".md") {
                vaultKeys.append(String(decodedTarget.dropLast(3)))
            } else if lower.hasSuffix(".markdown") {
                vaultKeys.append(String(decodedTarget.dropLast(9)))
            }
            for key in vaultKeys {
                if let vaultRelPath = workspace.vaultManager.linkIndex.resolveWikilink(key) {
                    let vaultFileURL = vaultRoot.appendingPathComponent(vaultRelPath).standardizedFileURL
                    if QuickViewerSupportedFile.isSupported(url: vaultFileURL),
                       fm.isReadableFile(atPath: vaultFileURL.path) {
                        presentPendingNavigation(to: vaultFileURL, headingAnchor: ref.heading, requiresSandboxAccess: false)
                        return
                    }
                }
            }
        }

        #if os(macOS)
        if vaultMembership == .outsideVault {
            let fallbackURL: URL?
            if let primary = candidateURLs.first, QuickViewerSupportedFile.isSupported(url: primary) {
                fallbackURL = primary
            } else if (decodedTarget as NSString).pathExtension.isEmpty {
                fallbackURL = parentURL.appendingPathComponent("\(decodedTarget).md").standardizedFileURL
            } else {
                fallbackURL = nil
            }
            if let fallbackURL {
                presentPendingNavigation(to: fallbackURL, headingAnchor: ref.heading, requiresSandboxAccess: true)
                return
            }
        }
        #endif

        lastErrorMessage = L10n.fmt("quickViewer.linkedFileNotFound", decodedTarget)
    }

    public func handleExternalOpenURL(_ url: URL) -> OpenURLAction.Result {
        if url.scheme == "textra-file-link" {
            let rawDest = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first(where: { $0.name == "raw" })?
                .value ?? ""
            if !rawDest.isEmpty {
                openWikilink(fileLinkReference(from: rawDest))
                return .handled
            }
        }
        if url.scheme == nil, !url.path.isEmpty {
            openWikilink(fileLinkReference(from: url.absoluteString))
            return .handled
        }
        if url.isFileURL {
            if QuickViewerSupportedFile.isSupported(url: url) {
                let readable = FileManager.default.isReadableFile(atPath: url.path)
                presentPendingNavigation(to: url.standardizedFileURL, headingAnchor: url.fragment, requiresSandboxAccess: !readable)
                return .handled
            }
            if FileManager.default.isReadableFile(atPath: url.path) {
                return .systemAction
            }
            lastErrorMessage = L10n.fmt("quickViewer.linkedFileNotFound", url.lastPathComponent)
            return .handled
        }
        return .systemAction
    }

    public func confirmOpenPendingLink(inNewWindow: Bool) {
        guard let pending = pendingLinkNavigation else { return }
        pendingLinkNavigation = nil

        let resolvedURL: URL
        #if os(macOS)
        if pending.requiresSandboxAccess || !FileManager.default.isReadableFile(atPath: pending.targetURL.path) {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            panel.directoryURL = pending.targetURL.deletingLastPathComponent()
            panel.message = L10n.fmt("quickViewer.grantFileAccessPrompt", pending.displayName)
            let contentTypes = QuickViewerSupportedFile.supportedExtensions
                .sorted()
                .compactMap { UTType(filenameExtension: $0) }
            if !contentTypes.isEmpty {
                panel.allowedContentTypes = contentTypes
            }
            guard panel.runModal() == .OK, let chosenURL = panel.url else {
                return
            }
            resolvedURL = chosenURL
        } else {
            resolvedURL = pending.targetURL
        }
        #else
        guard FileManager.default.isReadableFile(atPath: pending.targetURL.path) else {
            lastErrorMessage = L10n.fmt("quickViewer.linkedFileNotFound", pending.displayName)
            return
        }
        resolvedURL = pending.targetURL
        #endif

        if inNewWindow {
            onRequestOpenSiblingFile?(resolvedURL, pending.headingAnchor)
        } else {
            onRequestReplaceCurrentFile?(resolvedURL, pending.headingAnchor)
        }
    }

    private func presentPendingNavigation(to targetURL: URL, headingAnchor: String?, requiresSandboxAccess: Bool) {
        let targetCanonical = QuickViewerSupportedFile.canonicalURL(for: targetURL)
        if targetCanonical == canonicalURL {
            if let headingAnchor, !headingAnchor.isEmpty {
                jumpToHeadingAnchor(headingAnchor)
            }
            return
        }
        pendingLinkNavigation = QuickViewerPendingLinkNavigation(
            targetURL: targetURL,
            displayName: targetURL.lastPathComponent,
            headingAnchor: headingAnchor,
            requiresSandboxAccess: requiresSandboxAccess
        )
    }

    private func fileLinkReference(from rawDestination: String) -> WikilinkReference {
        let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
        let pathPart: String
        let fragmentPart: String?
        if let hashIndex = trimmed.firstIndex(of: "#") {
            pathPart = String(trimmed[..<hashIndex])
            let frag = String(trimmed[trimmed.index(after: hashIndex)...])
            fragmentPart = frag.isEmpty ? nil : frag
        } else {
            pathPart = trimmed
            fragmentPart = nil
        }
        let decodedPath = pathPart.removingPercentEncoding ?? pathPart
        return WikilinkReference(
            raw: "[[\(trimmed)]]",
            target: decodedPath,
            heading: fragmentPart,
            alias: nil,
            isEmbed: false,
            lineNumber: 1
        )
    }

    // MARK: - Encryption Lifecycle

    public func beginEncryptNote() {
        guard fileKind == .markdown, !isEncrypted else { return }
        if !settings.hasDismissedEncryptionNotice {
            isFirstTimeEncryptionNoticePresented = true
        } else {
            isEncryptSheetPresented = true
        }
    }

    public func confirmFirstTimeEncryptionNotice(dontShowAgain: Bool) {
        if dontShowAgain {
            settings.hasDismissedEncryptionNotice = true
        }
        isFirstTimeEncryptionNoticePresented = false
        isEncryptSheetPresented = true
    }

    public func unlockNote(password: String) throws {
        guard isEncrypted else { return }
        let diskText = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? rawText
        let decrypted = try NoteEncryptionEngine.decrypt(rawText: diskText, password: password)
        guard let saltData = Data(base64Encoded: decrypted.header.envelope.salt) else {
            throw NoteEncryptionError.invalidFormat
        }
        encryptionSession.unlock(
            relativePath: sessionKey,
            key: decrypted.key,
            salt: saltData,
            iterations: decrypted.header.envelope.iterations,
            hint: decrypted.header.hint
        )
        rawText = decrypted.plaintext
        isDirty = false
    }

    public func lockNote() {
        guard isEncrypted else { return }
        if isDirty {
            saveImmediately()
        }
        encryptionSession.lock(sessionKey)
        if let envelope = try? String(contentsOf: fileURL, encoding: .utf8),
           NoteEncryptionEngine.isEncryptedMarkdown(envelope) {
            rawText = envelope
        } else {
            rawText = ""
        }
        isDirty = false
    }

    public func encryptNote(password: String, hint: String?) throws {
        guard fileKind == .markdown else { return }
        if isEncrypted && !encryptionSession.isUnlocked(sessionKey) {
            throw NoteEncryptionError.invalidFormat
        }
        let sealed = try NoteEncryptionEngine.encrypt(
            plaintext: rawText,
            password: password,
            hint: hint
        )
        fileWatcher?.recordInternalWrite()
        try sealed.markdown.write(to: fileURL, atomically: true, encoding: .utf8)

        let sealedData = Data(sealed.markdown.utf8)
        diskFileSizeBytes = Int64(sealedData.count)
        lastKnownDiskHash = ExternalConflictHelper.sha256Hex(of: sealedData)
        isEncrypted = true
        isDirty = false
        lastSavedAt = Date()
        externalConflict = nil

        let cleanedHint = hint?.trimmingCharacters(in: .whitespacesAndNewlines)
        encryptionSession.unlock(
            relativePath: sessionKey,
            key: sealed.key,
            salt: sealed.salt,
            iterations: sealed.iterations,
            hint: cleanedHint?.isEmpty == false ? cleanedHint : nil
        )
        syncVaultIndexIfInsideActiveVault(diskText: sealed.markdown)
        showStatusBanner("Encrypted '\(fileURL.lastPathComponent)'")
    }

    public func changeNotePassword(currentPassword: String, newPassword: String, newHint: String?) throws {
        guard isEncrypted else { throw NoteEncryptionError.invalidFormat }
        if isDirty && !isLocked {
            saveImmediately()
        }
        let diskText = try String(contentsOf: fileURL, encoding: .utf8)
        let decrypted = try NoteEncryptionEngine.decrypt(rawText: diskText, password: currentPassword)
        let sealed = try NoteEncryptionEngine.encrypt(
            plaintext: decrypted.plaintext,
            password: newPassword,
            hint: newHint
        )
        fileWatcher?.recordInternalWrite()
        try sealed.markdown.write(to: fileURL, atomically: true, encoding: .utf8)

        let sealedData = Data(sealed.markdown.utf8)
        diskFileSizeBytes = Int64(sealedData.count)
        lastKnownDiskHash = ExternalConflictHelper.sha256Hex(of: sealedData)

        let cleanedHint = newHint?.trimmingCharacters(in: .whitespacesAndNewlines)
        encryptionSession.unlock(
            relativePath: sessionKey,
            key: sealed.key,
            salt: sealed.salt,
            iterations: sealed.iterations,
            hint: cleanedHint?.isEmpty == false ? cleanedHint : nil
        )
        showStatusBanner("Password updated for '\(fileURL.lastPathComponent)'")
    }

    public func decryptNotePermanently(password: String) throws {
        guard isEncrypted else { return }
        if isDirty && !isLocked {
            saveImmediately()
        }
        let diskText = try String(contentsOf: fileURL, encoding: .utf8)
        let decrypted = try NoteEncryptionEngine.decrypt(rawText: diskText, password: password)

        encryptionSession.lock(sessionKey)
        fileWatcher?.recordInternalWrite()
        try decrypted.plaintext.write(to: fileURL, atomically: true, encoding: .utf8)

        let plainData = Data(decrypted.plaintext.utf8)
        diskFileSizeBytes = Int64(plainData.count)
        lastKnownDiskHash = ExternalConflictHelper.sha256Hex(of: plainData)
        isEncrypted = false
        rawText = decrypted.plaintext
        isDirty = false
        lastSavedAt = Date()
        externalConflict = nil
        syncVaultIndexIfInsideActiveVault(diskText: decrypted.plaintext)
        showStatusBanner("Removed encryption from '\(fileURL.lastPathComponent)'")
    }

    // MARK: - Export & Print

    public func openExportSheet() {
        guard fileKind == .markdown, !isLocked else {
            showStatusBanner("Open an unlocked Markdown note to export or print")
            return
        }
        isExportSheetPresented = true
    }

    public func renderedExportHTML(palette: TextraThemePalette?, options: NoteExportOptions) -> String {
        guard fileKind == .markdown, !isLocked else { return "" }
        let appColors = palette.map { WebKitExportPrintController.exportPalette(from: $0) }
            ?? WebKitExportPrintController.resolveAppPalette(for: settings)
        return NoteHTMLExporter.exportHTML(
            title: title,
            rawMarkdown: rawText,
            relativePath: fileURL.lastPathComponent,
            options: options,
            appPalette: appColors,
            syntaxSettings: settings.syntaxExtensions,
            vaultRootURL: fileURL.deletingLastPathComponent(),
            allVaultFiles: []
        )
    }

    public func printNow() {
        guard fileKind == .markdown, !isLocked else {
            showStatusBanner("Open an unlocked Markdown note to print")
            return
        }
        let html = renderedExportHTML(palette: nil, options: exportOptions)
        guard !html.isEmpty else { return }
        #if os(macOS)
        WebKitExportPrintController.shared.presentNativePrintSheet(
            html: html,
            jobTitle: title,
            options: exportOptions,
            preferredHostWindow: hostWindow,
            onError: { [weak self] err in
                self?.lastErrorMessage = err
            }
        )
        #else
        WebKitExportPrintController.shared.presentNativePrintSheet(
            html: html,
            jobTitle: title,
            options: exportOptions,
            onError: { [weak self] err in
                self?.lastErrorMessage = err
            }
        )
        #endif
    }

    // MARK: - Vault Integration

    public func addToActiveVault(
        subfolder: String,
        mode: QuickViewerVaultTransferMode,
        filename: String,
        openInVaultAfterAdding: Bool
    ) {
        guard let vaultRoot = workspace.vaultManager.activeVaultURL else { return }
        saveImmediately()

        do {
            if mode == .move {
                fileWatcher?.stop()
            }
            let result = try QuickViewerVaultImporter.transferFile(
                from: fileURL,
                toVaultRoot: vaultRoot,
                subfolder: subfolder,
                filename: filename,
                mode: mode
            )
            workspace.reindexActiveVault()
            isAddToVaultPopoverPresented = false

            if openInVaultAfterAdding {
                onRequestOpenMainWorkspace?()
                workspace.openNote(relativePath: result.relativePath, highlightTarget: true)
            }

            if mode == .move {
                onRequestCloseWindow?()
            } else {
                showStatusBanner("Added to Vault: \(result.relativePath)")
            }
        } catch {
            if mode == .move {
                startWatcher()
            }
            lastErrorMessage = error.localizedDescription
        }
    }

    public func openInVault() {
        saveImmediately()
        switch vaultMembership {
        case .insideActiveVault(let relPath):
            onRequestOpenMainWorkspace?()
            workspace.openNote(relativePath: relPath, highlightTarget: true)
        case .insideOtherSavedVault(let vault, let relPath):
            onRequestOpenMainWorkspace?()
            workspace.switchToVault(vault)
            workspace.openNote(relativePath: relPath, highlightTarget: true)
        case .outsideVault:
            break
        }
    }

    // MARK: - Status & Cleanup

    public func showStatusBanner(_ message: String) {
        statusBannerMessage = message
        statusDismissTask?.cancel()
        statusDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.statusBannerMessage = nil
        }
    }

    public func cleanup() {
        guard !didCleanUp else { return }
        didCleanUp = true
        saveImmediately()
        saveDebounceTask?.cancel()
        saveDebounceTask = nil
        statusDismissTask?.cancel()
        statusDismissTask = nil
        fileWatcher?.stop()
        fileWatcher = nil
        encryptionSession.lockAll()
        if hasSecurityScopedAccess {
            fileURL.stopAccessingSecurityScopedResource()
            hasSecurityScopedAccess = false
        }
    }
}
