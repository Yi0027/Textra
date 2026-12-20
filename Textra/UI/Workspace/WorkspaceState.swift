//
//  WorkspaceState.swift
//  Textra
//
//  Observable workspace coordinator managing tabs, splits, detached preview window,
//  navigation history, dual editing modes, sidebars, and auto-saving.
//

import Foundation
import Observation
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
#if canImport(CoreSpotlight)
import CoreSpotlight
#endif

/// Left sidebar active tool tab.
public enum LeftSidebarTab: String, CaseIterable, Identifiable {
    case explorer
    case search
    case tags
    case calendar
    case bookmarks

    public var id: String { rawValue }
}

/// Center main workspace mode.
public enum CenterWorkspaceMode: Equatable {
    case editor
    case globalGraph
    case tasksDashboard
    case bases(folder: String?)
    case flashcards
}

/// Right sidebar active inspector tab.
public enum RightSidebarTab: String, CaseIterable, Identifiable {
    case outline
    case backlinks
    case outgoingLinks
    case related
    case localGraph
    case properties

    public var id: String { rawValue }
}

/// Split-pane configuration beside the primary editor.
public enum SplitPaneMode: Equatable {
    case none
    case linkedPreview
    case secondaryNote(String)
}

/// Orientation of the split pane.
public enum SplitOrientation: String, CaseIterable {
    case horizontal
    case vertical
}

/// An open editor tab backed by a Markdown note.
public struct EditorTab: Identifiable, Equatable {
    public let id: UUID
    public var document: NoteDocument
    public var editorMode: EditorMode
    public var standardSubMode: StandardEditorSubMode
    public var isPinned: Bool
    public var scrollTargetLine: Int?
    public var navigationHighlightLine: Int?
    public var navigationHighlightToken: UUID?
    public var lastKnownDiskHash: String?

    public init(
        id: UUID = UUID(),
        document: NoteDocument,
        editorMode: EditorMode,
        standardSubMode: StandardEditorSubMode,
        isPinned: Bool = false,
        scrollTargetLine: Int? = nil,
        navigationHighlightLine: Int? = nil,
        navigationHighlightToken: UUID? = nil,
        lastKnownDiskHash: String? = nil
    ) {
        self.id = id
        self.document = document
        self.editorMode = editorMode
        self.standardSubMode = standardSubMode
        self.isPinned = isPinned
        self.scrollTargetLine = scrollTargetLine
        self.navigationHighlightLine = navigationHighlightLine
        self.navigationHighlightToken = navigationHighlightToken
        self.lastKnownDiskHash = lastKnownDiskHash
    }
}

/// Context describing which Markdown table (or insertion line) the table editor targets.
public struct TableEditContext: Identifiable, Equatable {
    public let id = UUID()
    public let table: EditableMarkdownTable
    public let existingRange: ClosedRange<Int>?
    public let insertAtLine: Int?

    public init(
        table: EditableMarkdownTable,
        existingRange: ClosedRange<Int>?,
        insertAtLine: Int?
    ) {
        self.table = table
        self.existingRange = existingRange
        self.insertAtLine = insertAtLine
    }
}

/// Central workspace controller shared by the main window, detached preview window, and menus.
@Observable
public final class WorkspaceState {
    public let settings: AppSettings
    public let vaultManager: VaultManager

    public var openTabs: [EditorTab] = []
    public var activeTabID: UUID? {
        didSet {
            reconcileSplitPreviewForActiveDocument()
            refreshRelatedMatchesForActiveNote()
        }
    }

    public var isLeftSidebarVisible: Bool = true
    public var leftSidebarTab: LeftSidebarTab = .explorer
    public var isRightSidebarVisible: Bool = true
    public var rightSidebarTab: RightSidebarTab = .outline

    public var splitMode: SplitPaneMode = .none
    public var splitOrientation: SplitOrientation = .horizontal {
        didSet {
            if splitMode == .linkedPreview && !canFitSplitPreview {
                splitMode = .none
            }
        }
    }
    public var secondaryNoteDocument: NoteDocument?

    /// Live window layout metrics used to prevent sidebars/previews from clipping the editor.
    public var workspaceContentWidth: CGFloat = 1200
    public var workspaceContentHeight: CGFloat = 800
    public var effectiveCenterWidth: CGFloat = 800

    public static let minEditorWidth: CGFloat = 420
    public static let minSplitPreviewWidth: CGFloat = 280
    public static let minLeftSidebarWidth: CGFloat = 200
    public static let minRightSidebarWidth: CGFloat = 220
    public static let panelDividerWidth: CGFloat = 8

    /// Detached secondary window state (synchronized live as user types).
    public var isPreviewWindowPinned: Bool = false
    public var isDetachedPreviewWindowOpen: Bool = false
    public var pinnedPreviewRelativePath: String?
    public var pinnedPreviewText: String = ""
    public var detachedEditorMode: EditorMode = .standard
    public var detachedStandardSubMode: StandardEditorSubMode = .reading

    /// Overlays and modals.
    public var isQuickSwitcherPresented: Bool = false
    public var isCommandPalettePresented: Bool = false
    public var isOnboardingPresented: Bool = false
    public var centerMode: CenterWorkspaceMode = .editor
    public var isFileRecoveryPresented: Bool = false
    public var isTemplaterModalPresented: Bool = false
    public var isQuickAddPresented: Bool = false
    public var isWebClipperPresented: Bool = false
    public var isHTMLConverterPresented: Bool = false
    public var htmlConverterInitialDirection: HTMLConversionDirection = .htmlToMarkdown
    public var htmlConverterSelectionText: String? = nil
    public var htmlConverterSelectionRange: NSRange? = nil
    public var isCreateFlashcardPresented: Bool = false
    public var flashcardSeedText: String = ""
    public var preferredSketchToolByPath: [String: SketchTool] = [:]
    public var isTableEditorPresented: Bool = false
    public var statusBannerMessage: String?
    private var statusBannerTask: Task<Void, Never>?
    public var outlinerTabIDs: Set<UUID> = []
    public var activeCursorLineByTabID: [UUID: Int] = [:]
    public var activeOutlinerRangeByTabID: [UUID: ClosedRange<Int>] = [:]
    public var activeTableEditContext: TableEditContext?
    public var kanbanRawSourceTabIDs: Set<UUID> = []
    public let spacedRepetitionStore = SpacedRepetitionStore()
    public var lastErrorMessage: String?

    public var isShowingGlobalGraph: Bool {
        get { centerMode == .globalGraph }
        set { centerMode = newValue ? .globalGraph : .editor }
    }

    /// Search & Replace + Media OCR state.
    public var searchQuery: String = ""
    public var searchIsRegex: Bool = false
    public var searchCaseSensitive: Bool = false
    public var searchIncludeMediaOCR: Bool = false
    public var isIndexingMediaOCR: Bool = false
    public var mediaOCRProgressText: String?
    public var replaceQuery: String = ""
    public var isReplaceExpanded: Bool = false
    public var lastReplaceSummaryMessage: String?
    public var searchResults: [VaultSearchResult] = []
    public let ocrIndex = VaultOCRIndex()
    private var ocrIndexingTask: Task<Void, Never>?

    /// On-device RAG ("Related by Meaning") state.
    public var relatedMatches: [SemanticNoteMatch] = []
    public var isIndexingSemanticEmbeddings: Bool = false
    @ObservationIgnored nonisolated(unsafe) private var relatedMatchesTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var semanticIndexingTask: Task<Void, Never>?

    #if os(macOS)
    /// Localhost MCP Bridge server state and activity log.
    public let mcpServer = MCPLocalServer()
    public var mcpServerStatus: MCPServerStatus = .stopped
    public var mcpActivityLog: [MCPActivityEntry] = []
    private var mcpProtocolHandler: MCPProtocolHandler?
    #endif
    public var fileRecoveryInitialFilterAIOnly: Bool = false

    /// Monotonically incremented whenever live note contents or synced block embeds change.
    public var blockSyncRevision: Int = 0

    /// Password-encrypted Markdown RAM sessions, UI modals, and live MCP approval state.
    public let encryptionSessions = EncryptedNoteSessionStore()
    public var pendingEncryptNoticePath: String?
    public var encryptSheetTargetPath: String?
    public var changePasswordTargetPath: String?
    public var decryptPermanentlyTargetPath: String?
    #if os(macOS)
    public var activeMCPApprovalRequest: MCPApprovalRequest?
    #endif

    /// Export to PDF / HTML & Print state.
    public var isExportSheetPresented: Bool = false
    public var exportOptions = NoteExportOptions()

    /// Voice note recorder & local speech dictation sheet.
    public var isVoiceRecorderPresented: Bool = false

    /// Confirmation sheet for external `textra://` write requests.
    public var pendingURLWriteRequest: PendingURLWriteRequest?

    /// Unresolved external disk conflicts keyed by vault-relative path.
    public var externalConflicts: [String: ExternalFileConflict] = [:]

    @ObservationIgnored nonisolated(unsafe) private var fileWatcher: VaultFileWatcher?
    #if canImport(CoreSpotlight)
    private let spotlightIndexer = SpotlightIndexer()
    @ObservationIgnored nonisolated(unsafe) private var spotlightIndexTask: Task<Void, Never>?
    #endif
    #if os(iOS)
    public let watchSyncManager = IOSWatchConnectivityManager()
    #endif
    #if os(macOS)
    private var activeMCPApprovalContinuation: CheckedContinuation<MCPApprovalDecision, Never>?
    private var mcpApprovalQueue: [(request: MCPApprovalRequest, continuation: CheckedContinuation<MCPApprovalDecision, Never>)] = []
    @ObservationIgnored nonisolated(unsafe) private var mcpApprovalTimeoutTask: Task<Void, Never>?
    #endif
    @ObservationIgnored nonisolated(unsafe) private var autoLockTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var sleepObserverTokens: [NSObjectProtocol] = []

    /// Navigation history stacks (relativePaths).
    private var backHistory: [String] = []
    private var forwardHistory: [String] = []
    private var saveTask: Task<Void, Never>?
    private var pendingIndexTask: Task<Void, Never>?
    private var pendingIndexPath: String?

    public init(settings: AppSettings, vaultManager: VaultManager) {
        self.settings = settings
        self.vaultManager = vaultManager
        self.isOnboardingPresented = !settings.hasCompletedOnboarding

        vaultManager.visibilityConfig = settings.vaultVisibilityConfig
        vaultManager.restoreLastActiveVault(syntax: settings.syntaxExtensions)
        vaultManager.onBeforeInternalWrite = { [weak self] relativePath in
            self?.recordInternalVaultWrite(relativePath: relativePath)
        }
        ocrIndex.configure(databaseURL: vaultManager.indexDatabaseURL)
        restartVaultFileWatcher()
        openInitialNoteIfAvailable()
        if settings.isPluginEnabled(.semanticSearch) {
            refreshSemanticIndex()
        }
        reindexActiveVaultSpotlight()
        #if os(macOS)
        if settings.isPluginEnabled(.mcpBridge) {
            if settings.mcpBridgeSettings.autoStartOnLaunch {
                startMCPServer()
            } else {
                settings.setPlugin(.mcpBridge, enabled: false)
            }
        }
        #elseif os(iOS)
        watchSyncManager.configure(workspace: self)
        #endif
        startEncryptionAutoLockMonitoring()
    }

    deinit {
        autoLockTask?.cancel()
        relatedMatchesTask?.cancel()
        semanticIndexingTask?.cancel()
        #if os(macOS)
        mcpApprovalTimeoutTask?.cancel()
        #endif
        #if canImport(CoreSpotlight)
        spotlightIndexTask?.cancel()
        #endif
        fileWatcher?.stop()
        #if os(macOS)
        let nc = NSWorkspace.shared.notificationCenter
        for token in sleepObserverTokens {
            nc.removeObserver(token)
        }
        #elseif os(iOS)
        let nc = NotificationCenter.default
        for token in sleepObserverTokens {
            nc.removeObserver(token)
        }
        #endif
    }

    // MARK: - Computed Active State

    public var activeTabIndex: Int? {
        guard let activeTabID else { return nil }
        return openTabs.firstIndex(where: { $0.id == activeTabID })
    }

    public var activeTab: EditorTab? {
        guard let idx = activeTabIndex else { return nil }
        return openTabs[idx]
    }

    public var activeDocument: NoteDocument? {
        activeTab?.document
    }

    public var canGoBack: Bool { !backHistory.isEmpty }
    public var canGoForward: Bool { !forwardHistory.isEmpty }

    public var activeParsedDocument: MarkdownDocument? {
        guard let doc = activeDocument, !isNoteLocked(document: doc) else { return nil }
        return MarkdownParser.parseCached(doc.rawText, syntax: settings.syntaxExtensions)
    }

    /// Text rendered in the detached preview window (either pinned note or live active note).
    public var detachedPreviewTitle: String {
        if isPreviewWindowPinned, let path = pinnedPreviewRelativePath {
            let name = (path as NSString).lastPathComponent
            return name.hasSuffix(".md") ? String(name.dropLast(3)) : name
        }
        return activeDocument?.title ?? "Live Preview"
    }

    public var detachedPreviewRelativePath: String? {
        isPreviewWindowPinned ? pinnedPreviewRelativePath : activeDocument?.relativePath
    }

    public var detachedPreviewMarkdown: String {
        if isPreviewWindowPinned {
            if let path = pinnedPreviewRelativePath, isNoteLocked(relativePath: path) {
                return ""
            }
            return pinnedPreviewText
        }
        if let doc = activeDocument, isNoteLocked(document: doc) {
            return ""
        }
        return activeDocument?.rawText ?? ""
    }

    // MARK: - Vault Switching

    /// Resets per-vault workspace tabs and history and opens the initial note of the active vault.
    public func handleVaultSwitch() {
        pendingIndexTask?.cancel()
        pendingIndexTask = nil
        pendingIndexPath = nil
        lockAllEncryptedNotes()
        externalConflicts.removeAll()
        ocrIndexingTask?.cancel()
        ocrIndexingTask = nil
        isIndexingMediaOCR = false
        mediaOCRProgressText = nil
        ocrIndex.configure(databaseURL: vaultManager.indexDatabaseURL)
        restartVaultFileWatcher()
        openTabs.removeAll()
        activeTabID = nil
        backHistory.removeAll()
        forwardHistory.removeAll()
        splitMode = .none
        secondaryNoteDocument = nil
        centerMode = .editor
        isPreviewWindowPinned = false
        pinnedPreviewRelativePath = nil
        pinnedPreviewText = ""
        searchResults.removeAll()
        openInitialNoteIfAvailable()
        relatedMatchesTask?.cancel()
        relatedMatchesTask = nil
        relatedMatches.removeAll()
        if searchIncludeMediaOCR {
            startMediaOCRIndexing()
        }
        if settings.isPluginEnabled(.semanticSearch) {
            refreshSemanticIndex()
        }
        reindexActiveVaultSpotlight()
        #if os(macOS)
        if settings.isPluginEnabled(.mcpBridge) && !mcpServerStatus.isRunning {
            startMCPServer()
        }
        #elseif os(iOS)
        watchSyncManager.scheduleSync(immediate: true)
        #endif
    }

    /// Switches immediately to a previously connected vault and reloads open tabs.
    public func switchToVault(_ descriptor: VaultDescriptor) {
        guard vaultManager.activeVault?.id != descriptor.id else { return }
        do {
            try vaultManager.openSavedVault(descriptor, syntax: settings.syntaxExtensions)
            lastErrorMessage = nil
            handleVaultSwitch()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Opening & Navigating Notes

    public func openInitialNoteIfAvailable() {
        guard openTabs.isEmpty, vaultManager.activeVaultURL != nil else { return }
        if let startHere = vaultManager.linkIndex.resolveWikilink("00 - Start Here") {
            openNote(relativePath: startHere, recordHistory: false)
        } else if let welcome = vaultManager.linkIndex.resolveWikilink("Welcome") {
            openNote(relativePath: welcome, recordHistory: false)
        } else if let firstNote = firstMarkdownPath(in: vaultManager.rootNodes) {
            openNote(relativePath: firstNote, recordHistory: false)
        }
    }

    public func openNote(
        relativePath: String,
        atLine line: Int? = nil,
        recordHistory: Bool = true,
        highlightTarget: Bool = false
    ) {
        if recordHistory, let currentPath = activeDocument?.relativePath, currentPath != relativePath {
            backHistory.append(currentPath)
            forwardHistory.removeAll()
        }

        let shouldHighlight = highlightTarget || line != nil

        if let existingIdx = openTabs.firstIndex(where: { $0.document.relativePath == relativePath }) {
            activeTabID = openTabs[existingIdx].id
            if let line {
                openTabs[existingIdx].scrollTargetLine = line
            }
            if shouldHighlight {
                openTabs[existingIdx].navigationHighlightLine = line
                openTabs[existingIdx].navigationHighlightToken = UUID()
            }
            return
        }

        do {
            let doc = try resolvedDocumentForUI(relativePath: relativePath)
            let diskHash = vaultManager.rawFileContentAndMetadata(relativePath: relativePath).map {
                ExternalConflictHelper.sha256Hex(of: $0.data)
            }
            let newTab = EditorTab(
                document: doc,
                editorMode: settings.defaultEditorMode,
                standardSubMode: settings.defaultStandardSubMode,
                scrollTargetLine: line,
                navigationHighlightLine: shouldHighlight ? line : nil,
                navigationHighlightToken: shouldHighlight ? UUID() : nil,
                lastKnownDiskHash: diskHash
            )
            openTabs.append(newTab)
            activeTabID = newTab.id
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func openWikilink(_ reference: WikilinkReference) {
        let cleanedTarget = reference.target
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))

        if cleanedTarget.isEmpty, let current = activeDocument {
            // Same-note block or heading jump
            if let blockID = reference.blockID, !blockID.isEmpty,
               let line = blockLine(blockID: blockID, in: current.relativePath) {
                jumpToLine(line)
            } else if let heading = reference.heading {
                jumpToHeading(title: heading, in: current.relativePath)
            }
            return
        }

        if let resolved = vaultManager.linkIndex.resolveWikilink(cleanedTarget)
            ?? resolveVaultFilePath(named: cleanedTarget, in: vaultManager.rootNodes)
            ?? VaultAssetResolver.resolveAssetRelativePath(
                reference.target,
                fromNotePath: activeDocument?.relativePath,
                allVaultFiles: vaultManager.allRelativeFilePaths(),
                vaultRootURL: vaultManager.activeVaultURL
            )
        {
            let targetWithFragment = reference.heading.map { "\(reference.target)#\($0)" } ?? reference.target
            let targetLine: Int?
            if VaultAssetResolver.isPDFPath(resolved) {
                targetLine = VaultAssetResolver.parseTargetFragment(targetWithFragment).pageNumber
            } else if let blockID = reference.blockID, !blockID.isEmpty {
                targetLine = blockLine(blockID: blockID, in: resolved)
            } else {
                targetLine = reference.heading.flatMap { headingLine(titleOrAnchor: $0, in: resolved) }
            }
            openNote(
                relativePath: resolved,
                atLine: targetLine,
                recordHistory: true,
                highlightTarget: true
            )
        } else {
            // Create note on demand just like Obsidian when clicking an unresolved [[link]].
            if let slashIdx = cleanedTarget.lastIndex(of: "/") {
                let folder = String(cleanedTarget[..<slashIdx]).trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                let fileName = String(cleanedTarget[cleanedTarget.index(after: slashIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !fileName.isEmpty {
                    createAndOpenNote(named: fileName, inFolder: folder.isEmpty ? nil : folder)
                }
            } else {
                createAndOpenNote(named: cleanedTarget)
            }
        }
    }

    private func blockLine(blockID: String, in relativePath: String) -> Int? {
        let rawText: String
        if let activeDoc = activeDocument, activeDoc.relativePath == relativePath {
            rawText = activeDoc.rawText
        } else if let diskDoc = try? vaultManager.readNote(relativePath: relativePath) {
            rawText = diskDoc.rawText
        } else {
            return nil
        }
        return BlockEmbedResolver.extractBlock(
            blockID: blockID,
            from: rawText,
            syntax: settings.syntaxExtensions
        ).map { $0.contentLineRange.lowerBound + 1 }
    }

    private func headingLine(titleOrAnchor query: String, in relativePath: String) -> Int? {
        let headings: [HeadingItem]
        if let activeDoc = activeDocument, activeDoc.relativePath == relativePath {
            let liveHeadings = MarkdownParser.parseCached(activeDoc.rawText, syntax: settings.syntaxExtensions).headings
            headings = liveHeadings.isEmpty ? vaultManager.linkIndex.outline(for: relativePath) : liveHeadings
        } else {
            headings = vaultManager.linkIndex.outline(for: relativePath)
        }
        return MarkdownParser.findHeadingLine(matchingAnchor: query, in: headings)
    }

    private func resolveVaultFilePath(named target: String, in nodes: [VaultNode]) -> String? {
        let lowered = target.lowercased()
        for node in nodes {
            if node.kind == .folder, let children = node.children {
                if let match = resolveVaultFilePath(named: target, in: children) {
                    return match
                }
            } else {
                let relLower = node.relativePath.lowercased()
                let nameLower = node.name.lowercased()
                let displayLower = node.displayName.lowercased()
                if relLower == lowered || nameLower == lowered || displayLower == lowered {
                    return node.relativePath
                }
            }
        }
        return nil
    }

    public func jumpToHeading(title: String, in relativePath: String) {
        if let line = headingLine(titleOrAnchor: title, in: relativePath) {
            jumpToLine(line)
        }
    }

    public func jumpToLine(_ line: Int) {
        guard let idx = activeTabIndex else { return }
        openTabs[idx].scrollTargetLine = line
        openTabs[idx].navigationHighlightLine = line
        openTabs[idx].navigationHighlightToken = UUID()
    }

    public func closeTab(_ id: UUID) {
        guard let idx = openTabs.firstIndex(where: { $0.id == id }) else { return }
        let closingDoc = openTabs[idx].document
        if closingDoc.isDirty {
            saveTab(at: idx)
        }
        if closingDoc.isEncrypted {
            encryptionSessions.lock(closingDoc.relativePath)
        }
        openTabs.remove(at: idx)
        outlinerTabIDs.remove(id)
        activeCursorLineByTabID.removeValue(forKey: id)
        activeOutlinerRangeByTabID.removeValue(forKey: id)
        kanbanRawSourceTabIDs.remove(id)
        if activeTabID == id {
            let fallbackIdx = min(idx, openTabs.count - 1)
            activeTabID = fallbackIdx >= 0 ? openTabs[fallbackIdx].id : nil
        }
    }

    public func moveTab(fromID: UUID, toID: UUID) {
        guard fromID != toID,
              let fromIdx = openTabs.firstIndex(where: { $0.id == fromID }),
              let toIdx = openTabs.firstIndex(where: { $0.id == toID })
        else { return }
        let moved = openTabs.remove(at: fromIdx)
        openTabs.insert(moved, at: toIdx)
    }

    public func goBack() {
        guard let prev = backHistory.popLast() else { return }
        if let current = activeDocument?.relativePath {
            forwardHistory.append(current)
        }
        openNote(relativePath: prev, recordHistory: false)
    }

    public func goForward() {
        guard let next = forwardHistory.popLast() else { return }
        if let current = activeDocument?.relativePath {
            backHistory.append(current)
        }
        openNote(relativePath: next, recordHistory: false)
    }

    // MARK: - Editing & Saving

    public func updateActiveText(_ newText: String) {
        guard let idx = activeTabIndex else { return }
        let path = openTabs[idx].document.relativePath
        let isEncrypted = openTabs[idx].document.isEncrypted
        if isEncrypted && !encryptionSessions.isUnlocked(path) {
            return
        }
        guard openTabs[idx].document.rawText != newText else { return }

        openTabs[idx].document.rawText = newText
        openTabs[idx].document.isDirty = true

        if isEncrypted {
            encryptionSessions.touch(path)
        } else {
            scheduleDebouncedIndexUpdate(forPath: path)
        }

        if isPreviewWindowPinned && pinnedPreviewRelativePath == path {
            pinnedPreviewText = newText
        }

        scheduleDebouncedSave(forTabID: openTabs[idx].id)
    }

    private func scheduleDebouncedIndexUpdate(forPath path: String) {
        pendingIndexPath = path
        pendingIndexTask?.cancel()
        pendingIndexTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            self.flushPendingIndexUpdate()
        }
    }

    public func flushPendingIndexUpdate() {
        pendingIndexTask?.cancel()
        pendingIndexTask = nil
        guard let path = pendingIndexPath else { return }
        pendingIndexPath = nil
        if let tab = openTabs.first(where: { $0.document.relativePath == path }),
           !tab.document.isEncrypted {
            vaultManager.linkIndex.updateNote(
                relativePath: path,
                rawText: tab.document.rawText,
                syntax: settings.syntaxExtensions
            )
        }
        blockSyncRevision &+= 1
    }

    public func toggleTaskCheckbox(atLine lineNumber: Int) {
        guard let doc = activeDocument else { return }
        let updated = MarkdownSerializer.togglingTask(atLine: lineNumber, in: doc.rawText)
        updateActiveText(updated)
    }

    public var globalEditorMode: EditorMode {
        get { settings.defaultEditorMode }
        set {
            settings.defaultEditorMode = newValue
            for idx in openTabs.indices {
                openTabs[idx].editorMode = newValue
            }
        }
    }

    public var globalStandardSubMode: StandardEditorSubMode {
        get { settings.defaultStandardSubMode }
        set {
            settings.defaultStandardSubMode = newValue
            for idx in openTabs.indices {
                openTabs[idx].standardSubMode = newValue
            }
        }
    }

    public func setActiveEditorMode(_ mode: EditorMode) {
        globalEditorMode = mode
    }

    public func setActiveStandardSubMode(_ subMode: StandardEditorSubMode) {
        globalEditorMode = .standard
        globalStandardSubMode = subMode
    }

    public var canUseSplitPreviewForActiveDocument: Bool {
        activeDocument?.fileKind == .markdown
    }

    public var canFitSplitPreview: Bool {
        switch splitOrientation {
        case .horizontal:
            return effectiveCenterWidth >= 680
        case .vertical:
            return effectiveCenterWidth >= Self.minEditorWidth && workspaceContentHeight >= 460
        }
    }

    public var canFitRightSidebar: Bool {
        let reservedLeft: CGFloat = isLeftSidebarVisible ? (Self.minLeftSidebarWidth + Self.panelDividerWidth) : 0
        return (workspaceContentWidth - reservedLeft) >= (Self.minEditorWidth + Self.minRightSidebarWidth + Self.panelDividerWidth)
    }

    public var canFitLeftSidebar: Bool {
        let reservedRight: CGFloat = isRightSidebarVisible ? (Self.minRightSidebarWidth + Self.panelDividerWidth) : 0
        return (workspaceContentWidth - reservedRight) >= (Self.minEditorWidth + Self.minLeftSidebarWidth + Self.panelDividerWidth)
    }

    /// Updates live window metrics and automatically collapses secondary panes if the center editor would clip.
    public func updateLayoutMetrics(contentWidth: CGFloat, contentHeight: CGFloat, effectiveCenterWidth: CGFloat) {
        let changed = abs(workspaceContentWidth - contentWidth) > 0.5
            || abs(workspaceContentHeight - contentHeight) > 0.5
            || abs(self.effectiveCenterWidth - effectiveCenterWidth) > 0.5
        if changed {
            workspaceContentWidth = contentWidth
            workspaceContentHeight = contentHeight
            self.effectiveCenterWidth = effectiveCenterWidth
        }

        if splitMode == .linkedPreview && (!canFitSplitPreview || !canUseSplitPreviewForActiveDocument) {
            splitMode = .none
        }
        if isRightSidebarVisible && !canFitRightSidebar {
            isRightSidebarVisible = false
        }
        if isLeftSidebarVisible && !canFitLeftSidebar {
            isLeftSidebarVisible = false
        }
    }

    public func toggleLeftSidebar() {
        if isLeftSidebarVisible {
            isLeftSidebarVisible = false
        } else if canFitLeftSidebar {
            isLeftSidebarVisible = true
        }
    }

    public func toggleRightSidebar() {
        if isRightSidebarVisible {
            isRightSidebarVisible = false
        } else if canFitRightSidebar {
            isRightSidebarVisible = true
        }
    }

    public func reconcileSplitPreviewForActiveDocument() {
        if splitMode == .linkedPreview && !canUseSplitPreviewForActiveDocument {
            splitMode = .none
        }
    }

    public func toggleSplitPreview() {
        if splitMode == .linkedPreview {
            splitMode = .none
        } else if canUseSplitPreviewForActiveDocument && canFitSplitPreview {
            splitMode = .linkedPreview
        }
    }

    public func openInSplitPane(relativePath: String) {
        do {
            secondaryNoteDocument = try resolvedDocumentForUI(relativePath: relativePath)
            splitMode = .secondaryNote(relativePath)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func updateSecondaryNoteText(_ newText: String) {
        guard var sec = secondaryNoteDocument else { return }
        if sec.isEncrypted && !encryptionSessions.isUnlocked(sec.relativePath) {
            return
        }
        sec.rawText = newText
        sec.isDirty = true
        secondaryNoteDocument = sec
        if sec.isEncrypted, let session = encryptionSessions.session(for: sec.relativePath) {
            encryptionSessions.touch(sec.relativePath)
            if let sealed = try? NoteEncryptionEngine.encryptWithDerivedKey(
                plaintext: newText,
                key: session.key,
                salt: session.salt,
                iterations: session.iterations,
                hint: session.hint
            ) {
                try? vaultManager.writeNote(relativePath: sec.relativePath, content: sealed, syntax: settings.syntaxExtensions)
            }
        } else {
            vaultManager.linkIndex.updateNote(relativePath: sec.relativePath, rawText: newText, syntax: settings.syntaxExtensions)
            try? vaultManager.writeNote(relativePath: sec.relativePath, content: newText, syntax: settings.syntaxExtensions)
        }
        blockSyncRevision &+= 1
    }

    public func pinDetachedPreviewToCurrentNote() {
        guard let doc = activeDocument else { return }
        isPreviewWindowPinned = true
        pinnedPreviewRelativePath = doc.relativePath
        pinnedPreviewText = isNoteLocked(document: doc) ? "" : doc.rawText
    }

    public func unpinDetachedPreview() {
        isPreviewWindowPinned = false
        pinnedPreviewRelativePath = nil
        pinnedPreviewText = ""
    }

    public func updateDetachedPreviewText(_ newText: String) {
        if isPreviewWindowPinned, let path = pinnedPreviewRelativePath {
            if isNoteLocked(relativePath: path) { return }
            guard pinnedPreviewText != newText else { return }
            pinnedPreviewText = newText
            if let session = encryptionSessions.session(for: path) {
                encryptionSessions.touch(path)
                if let sealed = try? NoteEncryptionEngine.encryptWithDerivedKey(
                    plaintext: newText,
                    key: session.key,
                    salt: session.salt,
                    iterations: session.iterations,
                    hint: session.hint
                ) {
                    try? vaultManager.writeNote(relativePath: path, content: sealed, syntax: settings.syntaxExtensions)
                }
            } else {
                vaultManager.linkIndex.updateNote(relativePath: path, rawText: newText, syntax: settings.syntaxExtensions)
                try? vaultManager.writeNote(relativePath: path, content: newText, syntax: settings.syntaxExtensions)
            }
            if let idx = openTabs.firstIndex(where: { $0.document.relativePath == path }) {
                openTabs[idx].document.rawText = newText
                openTabs[idx].document.isDirty = false
                openTabs[idx].document.lastSavedAt = Date()
            }
        } else {
            updateActiveText(newText)
        }
    }

    public func toggleDetachedTaskCheckbox(atLine lineNumber: Int) {
        let updated = MarkdownSerializer.togglingTask(atLine: lineNumber, in: detachedPreviewMarkdown)
        updateDetachedPreviewText(updated)
    }

    // MARK: - Vault Actions

    public func createAndOpenNote(named name: String? = nil, inFolder folder: String? = nil) {
        let baseName = name ?? uniqueUntitledName(inFolder: folder, ext: "md", prefix: "Untitled")
        var initialContent: String?

        // Auto-apply folder template rule if Templater is enabled and a rule matches this folder.
        if settings.isPluginEnabled(.templater),
           let rule = TemplaterEngine.matchingTemplate(forFolder: folder, rules: settings.folderTemplateRules),
           let templateDoc = try? vaultManager.readNote(relativePath: rule.templateRelativePath) {
            initialContent = TemplaterEngine.render(
                templateDoc.rawText,
                noteTitle: baseName,
                folderPath: folder ?? ""
            ).renderedText
        }

        do {
            let relPath = try vaultManager.createNote(
                named: baseName,
                inFolder: folder,
                initialContent: initialContent,
                syntax: settings.syntaxExtensions
            )
            openNote(relativePath: relPath)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func openPeriodicNote(for date: Date = Date(), granularity: PeriodicGranularity) {
        do {
            let relPath = try vaultManager.openOrCreatePeriodicNote(
                for: date,
                granularity: granularity,
                dailyFolder: settings.dailyNotesFolder,
                syntax: settings.syntaxExtensions
            )
            openNote(relativePath: relPath)
            centerMode = .editor
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func toggleVaultTask(_ task: VaultTask) {
        do {
            let note = try vaultManager.readNote(relativePath: task.relativePath)
            let updated = TasksEngine.toggleTask(task, in: note.rawText)
            try vaultManager.writeNote(
                relativePath: task.relativePath,
                content: updated,
                syntax: settings.syntaxExtensions
            )
            refreshOpenTabsFromDisk(paths: [task.relativePath])
            #if os(iOS)
            watchSyncManager.scheduleSync()
            #endif
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func quickAddTask(
        title: String,
        dueDate: Date?,
        priority: TaskPriority,
        recurrence: String?
    ) {
        do {
            let relPath = try vaultManager.openOrCreateDailyNote(
                for: Date(),
                folderName: settings.dailyNotesFolder,
                syntax: settings.syntaxExtensions
            )
            let note = try vaultManager.readNote(relativePath: relPath)
            let taskLine = TasksEngine.formatTaskLine(
                title: title,
                dueDate: dueDate,
                priority: priority,
                recurrence: recurrence
            )
            let separator = note.rawText.hasSuffix("\n") || note.rawText.isEmpty ? "" : "\n"
            let updated = note.rawText + separator + taskLine + "\n"
            try vaultManager.writeNote(relativePath: relPath, content: updated, syntax: settings.syntaxExtensions)
            refreshOpenTabsFromDisk(paths: [relPath])
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func insertTemplateContent(_ rendered: String) {
        guard let doc = activeDocument else { return }
        let separator = doc.rawText.isEmpty || doc.rawText.hasSuffix("\n") ? "" : "\n\n"
        updateActiveText(doc.rawText + separator + rendered)
    }

    public func createNoteFromTemplate(title: String, content: String) {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = cleaned.isEmpty ? uniqueUntitledName(inFolder: nil, ext: "md", prefix: "Untitled") : cleaned
        do {
            let relPath = try vaultManager.createNote(
                named: finalTitle,
                inFolder: nil,
                initialContent: content,
                syntax: settings.syntaxExtensions
            )
            openNote(relativePath: relPath)
            centerMode = .editor
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func createClippedNote(title: String, markdown: String, inFolder folder: String?) -> String? {
        lastErrorMessage = nil
        let normalizedFolder = folder?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ").union(.whitespacesAndNewlines))
        let folderParam = (normalizedFolder?.isEmpty == false) ? normalizedFolder : nil
        let baseTitle = WebClipperEngine.sanitizeFilename(title)
        let uniqueTitle = uniqueUntitledName(inFolder: folderParam, ext: "md", prefix: baseTitle)
        do {
            let relPath = try vaultManager.createNote(
                named: uniqueTitle,
                inFolder: folderParam,
                initialContent: markdown,
                syntax: settings.syntaxExtensions
            )
            openNote(relativePath: relPath)
            centerMode = .editor
            showStatusBanner("Clipped: \(uniqueTitle)")
            return relPath
        } catch {
            lastErrorMessage = error.localizedDescription
            return nil
        }
    }

    public func createAndOpenCanvas(named name: String? = nil, inFolder folder: String? = nil) {
        let baseName = name ?? uniqueUntitledName(inFolder: folder, ext: "canvas", prefix: "Canvas")
        do {
            let relPath = try vaultManager.createCanvas(named: baseName, inFolder: folder, syntax: settings.syntaxExtensions)
            openNote(relativePath: relPath)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func createAndOpenSketch(named name: String? = nil, inFolder folder: String? = nil) {
        let baseName = name ?? uniqueUntitledName(inFolder: folder, ext: "textrasketch", prefix: "Sketch")
        do {
            let relPath = try vaultManager.createSketch(named: baseName, inFolder: folder, syntax: settings.syntaxExtensions)
            openNote(relativePath: relPath)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func createAndOpenKanbanBoard(named name: String? = nil, inFolder folder: String? = nil) {
        let baseName = name ?? uniqueUntitledName(inFolder: folder, ext: "md", prefix: "Kanban Board")
        do {
            let relPath = try vaultManager.createKanbanBoard(
                named: baseName,
                inFolder: folder,
                syntax: settings.syntaxExtensions
            )
            openNote(relativePath: relPath)
            centerMode = .editor
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func openOrCreateFolderNote(folderRelativePath: String) {
        guard settings.enableFolderNotes else { return }
        do {
            let relPath = try vaultManager.openOrCreateFolderNote(
                forFolder: folderRelativePath,
                syntax: settings.syntaxExtensions
            )
            openNote(relativePath: relPath)
            centerMode = .editor
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func isOutlinerActive(for tabID: UUID) -> Bool {
        settings.isPluginEnabled(.outlinerTablesQuickAdd) && outlinerTabIDs.contains(tabID)
    }

    public func toggleOutliner(for tabID: UUID) {
        if outlinerTabIDs.contains(tabID) {
            outlinerTabIDs.remove(tabID)
            activeOutlinerRangeByTabID.removeValue(forKey: tabID)
            return
        }

        guard let tabIdx = openTabs.firstIndex(where: { $0.id == tabID }) else { return }
        let rawText = openTabs[tabIdx].document.rawText
        let cursorLine = activeCursorLineByTabID[tabID]

        if let existingList = OutlinerEngine.extractList(from: rawText, atLine: cursorLine) {
            activeOutlinerRangeByTabID[tabID] = existingList.startLine...existingList.endLine
        } else {
            let inserted = OutlinerEngine.insertList(
                in: rawText,
                atLine: cursorLine,
                outputFormat: settings.outlinerTablesOutputFormat
            )
            updateActiveText(inserted.updatedMarkdown)
            activeOutlinerRangeByTabID[tabID] = inserted.range
        }
        outlinerTabIDs.insert(tabID)
    }

    public func isShowingKanbanBoard(for tab: EditorTab) -> Bool {
        settings.isPluginEnabled(.kanban)
            && KanbanEngine.isKanbanDocument(tab.document.rawText)
            && !kanbanRawSourceTabIDs.contains(tab.id)
    }

    public func toggleKanbanSource(for tabID: UUID) {
        if kanbanRawSourceTabIDs.contains(tabID) {
            kanbanRawSourceTabIDs.remove(tabID)
        } else {
            kanbanRawSourceTabIDs.insert(tabID)
        }
    }

    public func openTableEditorForActiveCursor() {
        let cursorLine = activeTabID.flatMap { activeCursorLineByTabID[$0] }
        if let doc = activeDocument,
           let existing = AdvancedTablesEngine.extractTable(from: doc.rawText, atLine: cursorLine)
        {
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
                    ["", "", ""],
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
        let cursorLine = activeTabID.flatMap { activeCursorLineByTabID[$0] }
        if let doc = activeDocument,
           let parsed = AdvancedTablesEngine.extractTable(from: doc.rawText, atLine: cursorLine)
        {
            return parsed
        }
        return EditableMarkdownTable(
            headers: ["Column 1", "Column 2", "Column 3"],
            alignments: [.left, .left, .left],
            rows: [
                ["", "", ""],
                ["", "", ""],
            ],
            outputFormat: settings.outlinerTablesOutputFormat
        )
    }

    public func applyEditedTable(_ table: EditableMarkdownTable) {
        guard let doc = activeDocument else { return }
        let updated = AdvancedTablesEngine.replaceTable(
            in: doc.rawText,
            targetRange: activeTableEditContext?.existingRange,
            insertAtLine: activeTableEditContext?.insertAtLine,
            with: table
        )
        activeTableEditContext = nil
        updateActiveText(updated)
    }

    public func performQuickAdd(
        text: String,
        destination: QuickAddDestination,
        newNoteTitle: String,
        asTask: Bool,
        includeTimestamp: Bool
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var payload = trimmed
        if includeTimestamp {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            payload = "\(formatter.string(from: Date())) — \(payload)"
        }
        let line = asTask ? "- [ ] \(payload)" : "- \(payload)"

        do {
            switch destination {
            case .dailyNote:
                let relPath = try vaultManager.openOrCreateDailyNote(
                    for: Date(),
                    folderName: settings.dailyNotesFolder,
                    syntax: settings.syntaxExtensions
                )
                let note = try vaultManager.readNote(relativePath: relPath)
                let sep = note.rawText.hasSuffix("\n") || note.rawText.isEmpty ? "" : "\n"
                let updated = note.rawText + sep + line + "\n"
                try vaultManager.writeNote(relativePath: relPath, content: updated, syntax: settings.syntaxExtensions)
                refreshOpenTabsFromDisk(paths: [relPath])

            case .activeNote:
                guard let doc = activeDocument else { return }
                let sep = doc.rawText.hasSuffix("\n") || doc.rawText.isEmpty ? "" : "\n"
                updateActiveText(doc.rawText + sep + line + "\n")

            case .newNote:
                let cleanTitle = newNoteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalTitle = cleanTitle.isEmpty ? uniqueUntitledName(inFolder: nil, ext: "md", prefix: "Quick Note") : cleanTitle
                let initial = "# \(finalTitle)\n\n\(line)\n"
                let relPath = try vaultManager.createNote(
                    named: finalTitle,
                    inFolder: nil,
                    initialContent: initial,
                    syntax: settings.syntaxExtensions
                )
                openNote(relativePath: relPath)
                centerMode = .editor
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func createFolder(named name: String, inFolder folder: String? = nil) {
        do {
            try vaultManager.createFolder(named: name, inFolder: folder, syntax: settings.syntaxExtensions)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func renameNoteOrFolder(from oldPath: String, to newName: String) {
        do {
            let newPath = try vaultManager.renameNode(from: oldPath, toNewName: newName, syntax: settings.syntaxExtensions)
            encryptionSessions.handlePathChange(from: oldPath, to: newPath)
            for idx in openTabs.indices {
                if openTabs[idx].document.relativePath == oldPath {
                    let refreshed = try resolvedDocumentForUI(relativePath: newPath)
                    openTabs[idx].document = refreshed
                } else if let reloaded = try? resolvedDocumentForUI(relativePath: openTabs[idx].document.relativePath) {
                    // Refresh tabs whose [[wikilinks]] were updated on disk.
                    if !openTabs[idx].document.isDirty {
                        openTabs[idx].document = reloaded
                    }
                }
            }
            if let vaultID = vaultManager.activeVault?.id {
                #if canImport(CoreSpotlight)
                spotlightIndexer.removeNote(vaultID: vaultID, relativePath: oldPath)
                #endif
                if let doc = try? vaultManager.readNote(relativePath: newPath) {
                    upsertSpotlightForDocument(doc)
                }
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func moveNode(from oldPath: String, toFolder destinationFolder: String?) {
        do {
            let newPath = try vaultManager.moveNode(
                from: oldPath,
                toFolder: destinationFolder,
                syntax: settings.syntaxExtensions
            )
            guard newPath != oldPath else { return }
            encryptionSessions.handlePathChange(from: oldPath, to: newPath)

            for idx in openTabs.indices {
                let tabPath = openTabs[idx].document.relativePath
                if tabPath == oldPath {
                    if let refreshed = try? resolvedDocumentForUI(relativePath: newPath) {
                        openTabs[idx].document = refreshed
                    }
                } else if tabPath.hasPrefix(oldPath + "/") {
                    let suffix = String(tabPath.dropFirst(oldPath.count))
                    let updatedTabPath = newPath + suffix
                    if let refreshed = try? resolvedDocumentForUI(relativePath: updatedTabPath) {
                        openTabs[idx].document = refreshed
                    }
                }
            }

            if let pinned = pinnedPreviewRelativePath {
                if pinned == oldPath {
                    pinnedPreviewRelativePath = newPath
                } else if pinned.hasPrefix(oldPath + "/") {
                    pinnedPreviewRelativePath = newPath + String(pinned.dropFirst(oldPath.count))
                }
            }
            if let vaultID = vaultManager.activeVault?.id {
                #if canImport(CoreSpotlight)
                spotlightIndexer.removeNote(vaultID: vaultID, relativePath: oldPath)
                #endif
                if let doc = try? vaultManager.readNote(relativePath: newPath) {
                    upsertSpotlightForDocument(doc)
                }
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func deleteNode(relativePath: String) {
        do {
            if let tab = openTabs.first(where: { $0.document.relativePath == relativePath }) {
                closeTab(tab.id)
            }
            encryptionSessions.lock(relativePath)
            try vaultManager.deleteNode(relativePath: relativePath, syntax: settings.syntaxExtensions)
            #if canImport(CoreSpotlight)
            if let vaultID = vaultManager.activeVault?.id {
                spotlightIndexer.removeNote(vaultID: vaultID, relativePath: relativePath)
            }
            #endif
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func openDailyNote() {
        do {
            let relPath = try vaultManager.openOrCreateDailyNote(
                folderName: settings.dailyNotesFolder,
                syntax: settings.syntaxExtensions
            )
            openNote(relativePath: relPath)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func convertUnlinkedMention(_ match: BacklinkMatch, targetTitle: String) {
        guard let rootURL = vaultManager.activeVaultURL else { return }
        let fileURL = rootURL.appendingPathComponent(match.sourceRelativePath)
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { return }

        var lines = content.components(separatedBy: "\n")
        let idx = match.lineNumber - 1
        guard lines.indices.contains(idx),
              let range = lines[idx].range(of: targetTitle, options: [.caseInsensitive]) else {
            return
        }
        let matchedText = String(lines[idx][range])
        let replacement = matchedText == targetTitle ? "[[\(targetTitle)]]" : "[[\(targetTitle)|\(matchedText)]]"
        lines[idx].replaceSubrange(range, with: replacement)
        let updated = lines.joined(separator: "\n")

        try? vaultManager.writeNote(relativePath: match.sourceRelativePath, content: updated, syntax: settings.syntaxExtensions)
        if let tabIdx = openTabs.firstIndex(where: { $0.document.relativePath == match.sourceRelativePath }) {
            openTabs[tabIdx].document.rawText = updated
        }
    }

    public func addOrUpdateYAMLProperty(key: String, value: String, kind: PropertyValueKind = .text) {
        guard let idx = activeTabIndex else { return }
        var doc = MarkdownParser.parse(openTabs[idx].document.rawText, syntax: settings.syntaxExtensions)
        if let propIdx = doc.frontmatter.firstIndex(where: { $0.key == key }) {
            doc.frontmatter[propIdx].value = value
            doc.frontmatter[propIdx].kind = kind
        } else {
            doc.frontmatter.append(YAMLProperty(key: key, value: value, kind: kind))
        }
        let serialized = MarkdownSerializer.serialize(doc)
        updateActiveText(serialized)
    }

    public func removeYAMLProperty(key: String) {
        guard let idx = activeTabIndex else { return }
        var doc = MarkdownParser.parse(openTabs[idx].document.rawText, syntax: settings.syntaxExtensions)
        doc.frontmatter.removeAll { $0.key == key }
        let serialized = MarkdownSerializer.serialize(doc)
        updateActiveText(serialized)
    }

    public func toggleMediaOCRSearch() {
        searchIncludeMediaOCR.toggle()
        if searchIncludeMediaOCR {
            startMediaOCRIndexing()
        } else {
            ocrIndexingTask?.cancel()
            ocrIndexingTask = nil
            isIndexingMediaOCR = false
            mediaOCRProgressText = nil
        }
        runSearch()
    }

    public func startMediaOCRIndexing() {
        guard let rootURL = vaultManager.activeVaultURL else { return }
        let mediaPaths = vaultManager.allMediaAssetPaths()
        guard !mediaPaths.isEmpty else {
            isIndexingMediaOCR = false
            mediaOCRProgressText = nil
            return
        }

        ocrIndexingTask?.cancel()
        isIndexingMediaOCR = true
        mediaOCRProgressText = "Preparing OCR index..."
        let targetIndex = ocrIndex
        let progressCallback: @MainActor @Sendable (Int, Int) -> Void = { [weak self] completed, total in
            guard let self else { return }
            self.mediaOCRProgressText = total > 0 ? "OCR \(completed)/\(total)" : nil
        }
        ocrIndexingTask = Task { @MainActor [weak self] in
            await targetIndex.indexVaultMedia(rootURL: rootURL, mediaPaths: mediaPaths, onProgress: progressCallback)
            guard !Task.isCancelled, let self else { return }
            self.isIndexingMediaOCR = false
            self.mediaOCRProgressText = nil
            self.runSearch()
        }
    }

    public func runSearch() {
        flushPendingIndexUpdate()
        var combined = vaultManager.linkIndex.search(
            query: searchQuery,
            isRegex: searchIsRegex,
            caseSensitive: searchCaseSensitive,
            useOmnisearchRanking: settings.isPluginEnabled(.omnisearchIconizeThemes)
        )

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if searchIncludeMediaOCR, !trimmed.isEmpty {
            let ocrHits = ocrIndex.search(
                query: trimmed,
                isRegex: searchIsRegex,
                caseSensitive: searchCaseSensitive
            )
            let allFiles = vaultManager.allRelativeFilePaths()
            let rootURL = vaultManager.activeVaultURL

            for hit in ocrHits {
                let assetFilename = (hit.relativePath as NSString).lastPathComponent
                let pagePrefix = hit.pageNumber.map { "p.\($0) · " } ?? ""

                for entry in vaultManager.linkIndex.entriesByPath.values {
                    for link in entry.wikilinks where link.isEmbed {
                        let linkTarget = link.heading.map { "\(link.target)#\($0)" } ?? link.target
                        let resolved = VaultAssetResolver.resolveAssetRelativePath(
                            linkTarget,
                            fromNotePath: entry.relativePath,
                            allVaultFiles: allFiles,
                            vaultRootURL: rootURL
                        )
                        if resolved == hit.relativePath {
                            combined.append(VaultSearchResult(
                                relativePath: entry.relativePath,
                                title: entry.title,
                                lineNumber: link.lineNumber,
                                snippet: "[\(assetFilename)] \(pagePrefix)\(hit.snippet)",
                                matchScore: hit.matchScore + 15,
                                matchedAssetPath: hit.relativePath,
                                matchedPageNumber: hit.pageNumber
                            ))
                        }
                    }
                }

                combined.append(VaultSearchResult(
                    relativePath: hit.relativePath,
                    title: assetFilename,
                    lineNumber: hit.pageNumber ?? 1,
                    snippet: "\(pagePrefix)\(hit.snippet)",
                    matchScore: hit.matchScore,
                    matchedAssetPath: hit.relativePath,
                    matchedPageNumber: hit.pageNumber
                ))
            }

            combined.sort { lhs, rhs in
                if lhs.matchScore != rhs.matchScore {
                    return lhs.matchScore > rhs.matchScore
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }

        searchResults = combined
    }

    public func filterSearchByTag(_ tag: String) {
        searchIsRegex = false
        searchQuery = "tag:\(tag)"
        leftSidebarTab = .search
        isLeftSidebarVisible = true
        runSearch()
    }

    public func performReplaceInActiveNote() {
        guard let activePath = activeDocument?.relativePath else { return }
        saveActiveTabImmediately()
        do {
            let summary = try vaultManager.replaceInVault(
                find: searchQuery,
                replacement: replaceQuery,
                isRegex: searchIsRegex,
                caseSensitive: searchCaseSensitive,
                targetRelativePath: activePath,
                syntax: settings.syntaxExtensions
            )
            refreshOpenTabsFromDisk(paths: [activePath])
            runSearch()
            lastReplaceSummaryMessage = "Replaced \(summary.replacementsMade) occurrence(s) in \(activePath)."
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func performReplaceInVault() {
        saveActiveTabImmediately()
        do {
            let summary = try vaultManager.replaceInVault(
                find: searchQuery,
                replacement: replaceQuery,
                isRegex: searchIsRegex,
                caseSensitive: searchCaseSensitive,
                targetRelativePath: nil,
                syntax: settings.syntaxExtensions
            )
            let allPaths = openTabs.map(\.document.relativePath)
            refreshOpenTabsFromDisk(paths: allPaths)
            runSearch()
            lastReplaceSummaryMessage = "Replaced \(summary.replacementsMade) occurrence(s) across \(summary.filesModified) file(s)."
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func captureManualRecoverySnapshot() {
        guard let vaultID = vaultManager.activeVault?.id,
              let doc = activeDocument,
              !doc.isEncrypted else { return }
        vaultManager.recoveryStore.captureSnapshotIfNeeded(
            vaultID: vaultID,
            relativePath: doc.relativePath,
            content: doc.rawText,
            force: true
        )
    }

    public func restoreSnapshot(_ snapshot: FileSnapshot) {
        do {
            if snapshot.action == .created {
                if let vaultID = vaultManager.activeVault?.id,
                   let current = try? vaultManager.readNote(relativePath: snapshot.relativePath),
                   current.fileKind == .markdown || current.fileKind == .canvas || current.fileKind == .sketch {
                    vaultManager.recoveryStore.captureSnapshotIfNeeded(
                        vaultID: vaultID,
                        relativePath: snapshot.relativePath,
                        content: current.rawText,
                        force: true,
                        origin: .user,
                        action: .deleted,
                        label: "Reverted AI-created file"
                    )
                }
                let tabsToClose = openTabs.filter { $0.document.relativePath == snapshot.relativePath }.map(\.id)
                for tabID in tabsToClose {
                    closeTab(tabID)
                }
                if case .secondaryNote(let secPath) = splitMode, secPath == snapshot.relativePath {
                    splitMode = .none
                    secondaryNoteDocument = nil
                }
                if isPreviewWindowPinned, pinnedPreviewRelativePath == snapshot.relativePath {
                    unpinDetachedPreview()
                }
                if let rootURL = vaultManager.activeVaultURL {
                    let fileURL = rootURL.appendingPathComponent(snapshot.relativePath)
                    if FileManager.default.fileExists(atPath: fileURL.path) {
                        try vaultManager.deleteNode(relativePath: snapshot.relativePath, syntax: settings.syntaxExtensions)
                    }
                }
                showStatusBanner("Reverted AI-created file: \(snapshot.relativePath)")
                return
            }

            let restoredText = try vaultManager.recoveryStore.readSnapshot(snapshot)
            if let vaultID = vaultManager.activeVault?.id,
               let current = try? vaultManager.readNote(relativePath: snapshot.relativePath) {
                vaultManager.recoveryStore.captureSnapshotIfNeeded(
                    vaultID: vaultID,
                    relativePath: snapshot.relativePath,
                    content: current.rawText,
                    force: true,
                    origin: .user,
                    action: .modified,
                    label: "Before restoring snapshot"
                )
            }
            try vaultManager.writeRawFile(
                relativePath: snapshot.relativePath,
                content: restoredText,
                syntax: settings.syntaxExtensions
            )
            didApplyMCPMutation(relativePath: snapshot.relativePath, newRelativePath: nil, deleted: false)
            openNote(relativePath: snapshot.relativePath, recordHistory: false)
            showStatusBanner("Restored snapshot: \(snapshot.relativePath)")
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func refreshOpenTabsFromDisk(paths: [String]) {
        let pathSet = Set(paths)
        for idx in openTabs.indices where pathSet.contains(openTabs[idx].document.relativePath) {
            if let reloaded = try? resolvedDocumentForUI(relativePath: openTabs[idx].document.relativePath) {
                openTabs[idx].document = reloaded
            }
        }
    }

    public func reindexActiveVault() {
        vaultManager.visibilityConfig = settings.vaultVisibilityConfig
        vaultManager.refreshTreeAndIndex(syntax: settings.syntaxExtensions)
        ocrIndex.configure(databaseURL: vaultManager.indexDatabaseURL)
        if searchIncludeMediaOCR {
            startMediaOCRIndexing()
        }
        if settings.isPluginEnabled(.semanticSearch) {
            refreshSemanticIndex()
        }
        reindexActiveVaultSpotlight()
        runSearch()
    }

    /// Applies updated global or per-source visibility rules, refreshes index, and closes hidden tabs.
    public func applyVisibilityRulesChanged() {
        vaultManager.visibilityConfig = settings.vaultVisibilityConfig
        reindexActiveVault()

        let hiddenPaths = vaultManager.hiddenItems.map(\.relativePath)
        guard !hiddenPaths.isEmpty else { return }

        let tabsToClose = openTabs
            .filter { VaultVisibilityMatcher.isPath($0.document.relativePath, coveredByAnyTarget: hiddenPaths) }
            .map(\.id)
        for tabID in tabsToClose {
            closeTab(tabID)
        }

        if case .secondaryNote(let secondaryPath) = splitMode,
           VaultVisibilityMatcher.isPath(secondaryPath, coveredByAnyTarget: hiddenPaths) {
            splitMode = .none
            secondaryNoteDocument = nil
        }

        if let pinnedPath = pinnedPreviewRelativePath,
           VaultVisibilityMatcher.isPath(pinnedPath, coveredByAnyTarget: hiddenPaths) {
            isPreviewWindowPinned = false
            pinnedPreviewRelativePath = nil
            pinnedPreviewText = ""
        }
    }

    /// Adds a file or folder to the current source's manual blacklist.
    public func hideNodeInActiveVault(relativePath: String) {
        guard let vaultID = vaultManager.activeVault?.id.uuidString else { return }
        settings.hideManually(relativePath: relativePath, inVaultID: vaultID)
        applyVisibilityRulesChanged()
        let name = (relativePath as NSString).lastPathComponent
        showStatusBanner("Hidden '\(name)' in this source")
    }

    /// Removes a file or folder from the current source's manual blacklist.
    public func unhideNodeInActiveVault(relativePath: String) {
        guard let vaultID = vaultManager.activeVault?.id.uuidString else { return }
        settings.unhideManually(relativePath: relativePath, inVaultID: vaultID)
        applyVisibilityRulesChanged()
        let name = (relativePath as NSString).lastPathComponent
        showStatusBanner("Restored '\(name)' in this source")
    }

    public func showStatusBanner(_ message: String) {
        statusBannerTask?.cancel()
        statusBannerMessage = message
        statusBannerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled, let self else { return }
            if self.statusBannerMessage == message {
                self.statusBannerMessage = nil
            }
        }
    }

    @discardableResult
    public func lintActiveDocument(showBanner: Bool = true) -> MarkdownLintResult? {
        guard settings.isPluginEnabled(.linter),
              let idx = activeTabIndex,
              openTabs[idx].document.fileKind == .markdown else {
            return nil
        }
        let result = MarkdownLinterEngine.lint(
            openTabs[idx].document.rawText,
            settings: settings.linterSettings
        )
        if result.didChange {
            updateActiveText(result.formattedText)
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

    // MARK: - HTML ↔ Markdown Converter Plugin

    public func openHTMLConverter(
        direction: HTMLConversionDirection = .htmlToMarkdown,
        selectionText: String? = nil,
        selectionRange: NSRange? = nil
    ) {
        htmlConverterInitialDirection = direction
        htmlConverterSelectionText = selectionText
        htmlConverterSelectionRange = selectionRange
        isHTMLConverterPresented = true
    }

    @discardableResult
    public func quickConvertActiveNote(
        direction: HTMLConversionDirection,
        overrideSettings: HTMLConverterSettings? = nil
    ) -> HTMLConversionResult? {
        guard settings.isPluginEnabled(.htmlMarkdownConverter),
              let idx = activeTabIndex,
              openTabs[idx].document.fileKind == .markdown else {
            return nil
        }
        let result = HTMLMarkdownConverterEngine.convert(
            openTabs[idx].document.rawText,
            direction: direction,
            settings: overrideSettings ?? settings.htmlConverterSettings
        )
        if result.didChange {
            updateActiveText(result.convertedText)
            showStatusBanner(L10n.fmt("converter.singleAppliedBanner", direction.displayTitle, result.replacementCount))
        } else {
            showStatusBanner(L10n.tr("converter.noChangesBanner"))
        }
        return result
    }

    @discardableResult
    public func convertSelectionInActiveNote(
        direction: HTMLConversionDirection,
        selectedText: String,
        range: NSRange,
        overrideSettings: HTMLConverterSettings? = nil
    ) -> HTMLConversionResult? {
        guard settings.isPluginEnabled(.htmlMarkdownConverter),
              let idx = activeTabIndex,
              openTabs[idx].document.fileKind == .markdown else {
            return nil
        }
        let result = HTMLMarkdownConverterEngine.convert(
            selectedText,
            direction: direction,
            settings: overrideSettings ?? settings.htmlConverterSettings
        )
        guard result.didChange else {
            showStatusBanner(L10n.tr("converter.noChangesBanner"))
            return result
        }
        let nsCurrent = openTabs[idx].document.rawText as NSString
        guard range.location >= 0 && range.location + range.length <= nsCurrent.length else {
            return result
        }
        let updated = nsCurrent.replacingCharacters(in: range, with: result.convertedText)
        updateActiveText(updated)
        showStatusBanner(L10n.fmt("converter.singleAppliedBanner", direction.displayTitle, result.replacementCount))
        return result
    }

    public func previewBatchHTMLConversion(
        direction: HTMLConversionDirection,
        folderRelativePath: String?,
        settings converterSettings: HTMLConverterSettings
    ) -> [(relativePath: String, replacements: Int, skippedAttrs: Int)] {
        let paths = markdownPathsForBatchConversion(folderRelativePath: folderRelativePath)
        var preview: [(String, Int, Int)] = []
        for path in paths {
            guard let doc = try? vaultManager.readNote(relativePath: path),
                  doc.fileKind == .markdown,
                  !doc.isEncrypted else {
                continue
            }
            let res = HTMLMarkdownConverterEngine.convert(doc.rawText, direction: direction, settings: converterSettings)
            if res.didChange {
                preview.append((path, res.replacementCount, res.skippedDueToAttributesCount))
            }
        }
        return preview
    }

    @discardableResult
    public func applyBatchHTMLConversion(
        direction: HTMLConversionDirection,
        folderRelativePath: String?,
        settings converterSettings: HTMLConverterSettings
    ) -> (updatedCount: Int, totalReplacements: Int, skippedEncryptedCount: Int) {
        let paths = markdownPathsForBatchConversion(folderRelativePath: folderRelativePath)
        let vaultID = vaultManager.activeVault?.id
        var updatedPaths: [String] = []
        var totalReplacements = 0
        var skippedEncrypted = 0

        for path in paths {
            guard let doc = try? vaultManager.readNote(relativePath: path),
                  doc.fileKind == .markdown else {
                continue
            }
            if doc.isEncrypted {
                skippedEncrypted += 1
                continue
            }
            let res = HTMLMarkdownConverterEngine.convert(doc.rawText, direction: direction, settings: converterSettings)
            guard res.didChange else { continue }
            if let vaultID {
                vaultManager.recoveryStore.captureSnapshotIfNeeded(
                    vaultID: vaultID,
                    relativePath: path,
                    content: doc.rawText,
                    force: true,
                    origin: .user,
                    action: .modified,
                    label: "Before HTML ↔ Markdown conversion"
                )
            }
            if (try? vaultManager.writeNote(relativePath: path, content: res.convertedText, syntax: settings.syntaxExtensions)) != nil {
                updatedPaths.append(path)
                totalReplacements += res.replacementCount
            }
        }

        if !updatedPaths.isEmpty {
            refreshOpenTabsFromDisk(paths: updatedPaths)
            reindexActiveVault()
        }
        return (updatedPaths.count, totalReplacements, skippedEncrypted)
    }

    private func markdownPathsForBatchConversion(folderRelativePath: String?) -> [String] {
        let allMD = vaultManager.allRelativeFilePaths()
            .filter { $0.lowercased().hasSuffix(".md") }
            .sorted()
        guard let folderRelativePath else { return allMD }
        let cleanFolder = folderRelativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if cleanFolder.isEmpty {
            // Root folder only when user explicitly selected Root in folder mode
            return allMD.filter { !$0.contains("/") }
        }
        let prefix = cleanFolder + "/"
        return allMD.filter { $0.hasPrefix(prefix) }
    }

    public func saveActiveTabImmediately() {
        guard let idx = activeTabIndex else { return }
        if settings.isPluginEnabled(.linter)
            && settings.linterSettings.lintOnManualSave
            && openTabs[idx].document.fileKind == .markdown {
            let result = MarkdownLinterEngine.lint(
                openTabs[idx].document.rawText,
                settings: settings.linterSettings
            )
            if result.didChange {
                openTabs[idx].document.rawText = result.formattedText
                let path = openTabs[idx].document.relativePath
                if openTabs[idx].document.isEncrypted {
                    encryptionSessions.touch(path)
                } else {
                    vaultManager.linkIndex.updateNote(
                        relativePath: path,
                        rawText: result.formattedText,
                        syntax: settings.syntaxExtensions
                    )
                }
                if isPreviewWindowPinned && pinnedPreviewRelativePath == path {
                    pinnedPreviewText = result.formattedText
                }
                showStatusBanner("Linted & Saved")
            }
        }
        saveTab(at: idx)
    }

    // MARK: - On-device RAG (Semantic Related Notes)

    public func refreshRelatedMatchesForActiveNote() {
        relatedMatchesTask?.cancel()
        relatedMatchesTask = nil

        guard settings.isPluginEnabled(.semanticSearch),
              let doc = activeDocument,
              doc.fileKind == .markdown,
              !doc.isEncrypted else {
            relatedMatches = []
            return
        }

        let targetPath = doc.relativePath
        let linkIndex = vaultManager.linkIndex
        let entriesSnapshot = linkIndex.entriesByPath
        let semanticSettings = settings.semanticSearchSettings

        relatedMatchesTask = Task { [weak self] in
            let matches = await Task.detached(priority: .utility) {
                let embeddings = linkIndex.fetchAllEmbeddings()
                guard !embeddings.isEmpty else { return [SemanticNoteMatch]() }
                return SemanticRelatedEngine.findRelatedNotes(
                    for: targetPath,
                    embeddings: embeddings,
                    entriesByPath: entriesSnapshot,
                    settings: semanticSettings
                )
            }.value

            guard !Task.isCancelled,
                  let self,
                  self.activeDocument?.relativePath == targetPath else {
                return
            }
            self.relatedMatches = matches
        }
    }

    public func refreshSemanticIndex(forceRebuild: Bool = false) {
        guard settings.isPluginEnabled(.semanticSearch),
              vaultManager.activeVaultURL != nil else {
            relatedMatches = []
            return
        }

        semanticIndexingTask?.cancel()
        if forceRebuild {
            vaultManager.linkIndex.clearAllEmbeddings()
        }

        nonisolated struct EmbeddingInput: Sendable {
            let relativePath: String
            let title: String
            let rawText: String
            let tags: [String]
        }

        let existing = Dictionary(
            vaultManager.linkIndex.fetchAllEmbeddings().map { ($0.relativePath, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let preferContextual = settings.semanticSearchSettings.preferContextualEmbeddings

        var workItems: [EmbeddingInput] = []
        for entry in vaultManager.linkIndex.entriesByPath.values {
            let rawText = vaultManager.linkIndex.rawText(for: entry.relativePath, cacheResult: false) ?? ""
            let hash = SemanticRelatedEngine.contentHash(title: entry.title, rawText: rawText, tags: entry.tags)
            if !forceRebuild,
               let cached = existing[entry.relativePath],
               cached.contentHash == hash {
                continue
            }
            workItems.append(EmbeddingInput(
                relativePath: entry.relativePath,
                title: entry.title,
                rawText: rawText,
                tags: entry.tags
            ))
        }

        if workItems.isEmpty {
            refreshRelatedMatchesForActiveNote()
            return
        }

        isIndexingSemanticEmbeddings = true
        let linkIndex = vaultManager.linkIndex
        let pendingWorkItems = workItems
        semanticIndexingTask = Task { [weak self] in
            let computed: [StoredNoteEmbedding] = await Task.detached(priority: .utility) {
                pendingWorkItems.map { item in
                    SemanticRelatedEngine.computeEmbedding(
                        relativePath: item.relativePath,
                        title: item.title,
                        rawText: item.rawText,
                        tags: item.tags,
                        preferContextual: preferContextual
                    )
                }
            }.value

            guard !Task.isCancelled, let self else { return }
            for emb in computed {
                linkIndex.upsertEmbedding(emb)
            }
            self.isIndexingSemanticEmbeddings = false
            self.refreshRelatedMatchesForActiveNote()
        }
    }

    public func insertWikilinkToActiveNote(targetTitle: String) {
        guard let doc = activeDocument, doc.fileKind == .markdown else { return }
        let token = "[[\(targetTitle)]]"
        if doc.rawText.contains(token) {
            showStatusBanner("Link \(token) already in note")
            return
        }
        let separator = doc.rawText.isEmpty || doc.rawText.hasSuffix("\n") ? "" : "\n\n"
        updateActiveText(doc.rawText + separator + "Related: \(token)\n")
        showStatusBanner("Inserted \(token)")
    }

    // MARK: - Selection Flashcards & Unified Image Occlusion

    public func openCreateFlashcard(seedText: String? = nil) {
        var resolvedSeed = seedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        #if os(macOS)
        if resolvedSeed.isEmpty,
           let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
            let sel = textView.selectedRange()
            if sel.length > 0 {
                resolvedSeed = (textView.string as NSString)
                    .substring(with: sel)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        #endif
        flashcardSeedText = resolvedSeed
        isCreateFlashcardPresented = true
    }

    public func saveGeneratedFlashcard(
        cardSyntax: String,
        destinationRelativePath: String?,
        newDeckName: String?,
        deckTag: String
    ) {
        let trimmed = cardSyntax.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        do {
            if let destPath = destinationRelativePath, !destPath.isEmpty {
                let currentText: String
                if let tabIdx = openTabs.firstIndex(where: { $0.document.relativePath == destPath }) {
                    currentText = openTabs[tabIdx].document.rawText
                } else {
                    currentText = try vaultManager.readNote(relativePath: destPath).rawText
                }
                let updated = SpacedRepetitionEngine.appendFlashcard(
                    to: currentText,
                    cardSyntax: trimmed,
                    deckTag: deckTag
                )
                if let tabIdx = openTabs.firstIndex(where: { $0.document.relativePath == destPath }) {
                    openTabs[tabIdx].document.rawText = updated
                    openTabs[tabIdx].document.isDirty = true
                }
                try vaultManager.writeNote(relativePath: destPath, content: updated, syntax: settings.syntaxExtensions)
                refreshOpenTabsFromDisk(paths: [destPath])
                showStatusBanner("Flashcard saved to \((destPath as NSString).lastPathComponent)")
            } else {
                let cleanedName = WebClipperEngine.sanitizeFilename(newDeckName ?? "Flashcards Deck")
                let uniqueName = uniqueUntitledName(inFolder: "Flashcards", ext: "md", prefix: cleanedName)
                let initialBody = SpacedRepetitionEngine.appendFlashcard(
                    to: "# \(uniqueName)\n\n#\(deckTag.trimmingCharacters(in: CharacterSet(charactersIn: "# ")))\n",
                    cardSyntax: trimmed,
                    deckTag: deckTag
                )
                let relPath = try vaultManager.createNote(
                    named: uniqueName,
                    inFolder: "Flashcards",
                    initialContent: initialBody,
                    syntax: settings.syntaxExtensions
                )
                openNote(relativePath: relPath)
                showStatusBanner("Created deck \(uniqueName)")
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func createOrOpenImageOcclusionSketch(forImageRelativePath imageRelPath: String) {
        guard let rootURL = vaultManager.activeVaultURL else { return }

        // Check if any existing `.textrasketch` already targets this image.
        let sketchPaths = vaultManager.allRelativeFilePaths().filter { $0.lowercased().hasSuffix(".textrasketch") }
        for path in sketchPaths {
            if let doc = loadSketchDocument(relativePath: path),
               doc.backgroundImagePath == imageRelPath {
                preferredSketchToolByPath[path] = .occlusion
                openNote(relativePath: path)
                centerMode = .editor
                return
            }
        }

        let imageURL = rootURL.appendingPathComponent(imageRelPath)
        let folder = (imageRelPath as NSString).deletingLastPathComponent
        let baseName = ((imageRelPath as NSString).lastPathComponent as NSString).deletingPathExtension
        let targetPrefix = "\(baseName) Occlusion"
        let uniqueName = uniqueUntitledName(inFolder: folder.isEmpty ? nil : folder, ext: "textrasketch", prefix: targetPrefix)

        var bgWidth: Double?
        var bgHeight: Double?
        if let decodedImage = TextraImageLoader.decodeImage(at: imageURL) {
            let natural = TextraImageLoader.pixelSize(of: decodedImage)
            if natural.width > 0, natural.height > 0 {
                let maxW = 920.0
                let scale = Double(natural.width) > maxW ? (maxW / Double(natural.width)) : 1.0
                bgWidth = Double(natural.width) * scale
                bgHeight = Double(natural.height) * scale
            }
        }

        do {
            let folderParam = folder.isEmpty ? nil : folder
            let relPath = try vaultManager.createSketch(
                named: uniqueName,
                inFolder: folderParam,
                syntax: settings.syntaxExtensions
            )
            let initialDoc = SketchDocument(
                version: 1,
                elements: [],
                backgroundImagePath: imageRelPath,
                backgroundImageWidth: bgWidth,
                backgroundImageHeight: bgHeight,
                occlusionHideAll: true,
                deckTag: "flashcards"
            )
            let json = SketchCodec.encode(initialDoc)
            try vaultManager.writeNote(relativePath: relPath, content: json, syntax: settings.syntaxExtensions)
            preferredSketchToolByPath[relPath] = .occlusion
            openNote(relativePath: relPath)
            centerMode = .editor
            showStatusBanner("Image Occlusion ready — draw masks over image")
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func loadSketchDocument(relativePath: String) -> SketchDocument? {
        if let openTab = openTabs.first(where: { $0.document.relativePath == relativePath }) {
            return SketchCodec.decode(openTab.document.rawText)
        }
        guard let rootURL = vaultManager.activeVaultURL else { return nil }
        let fileURL = rootURL.appendingPathComponent(relativePath)
        guard let raw = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return nil
        }
        return SketchCodec.decode(raw)
    }

    public func allVaultOcclusionFlashcards() -> [FlashcardItem] {
        let sketchPaths = vaultManager.allRelativeFilePaths().filter { $0.lowercased().hasSuffix(".textrasketch") }
        let pairs: [(relativePath: String, title: String, document: SketchDocument)] = sketchPaths.compactMap { relPath in
            guard let doc = loadSketchDocument(relativePath: relPath) else { return nil }
            let filename = (relPath as NSString).lastPathComponent
            let title = filename.lowercased().hasSuffix(".textrasketch")
                ? String(filename.dropLast(13))
                : filename
            return (relPath, title, doc)
        }
        return SpacedRepetitionEngine.extractOcclusionCards(from: pairs)
    }

    // MARK: - Bidirectional Block Embeds (`![[Note#^block]]`)

    /// Builds a shared `ReadingPluginContext` wired to live two-way block transclusion.
    public func makeReadingPluginContext() -> ReadingPluginContext {
        ReadingPluginContext(
            vaultEntries: Array(vaultManager.linkIndex.entriesByPath.values),
            enabledPlugins: settings.enabledPlugins,
            blockSyncRevision: blockSyncRevision,
            visitedBlockEmbedKeys: [],
            onOpenNoteAtLine: { [weak self] path, line in
                self?.openNote(relativePath: path, atLine: line, highlightTarget: true)
            },
            onToggleVaultTask: { [weak self] task in
                self?.toggleVaultTask(task)
            },
            readLiveNoteText: { [weak self] path in
                self?.liveNoteRawText(forRelativePath: path)
            },
            resolveWikilinkPath: { [weak self] target in
                self?.vaultManager.linkIndex.resolveWikilink(target)
            },
            onUpdateEmbeddedBlock: { [weak self] path, blockID, updatedCleanMarkdown in
                self?.updateEmbeddedBlock(
                    noteRelativePath: path,
                    blockID: blockID,
                    updatedCleanMarkdown: updatedCleanMarkdown
                )
            }
        )
    }

    /// Reads the latest text for a note (unsaved open tab first, then secondary split, then index/disk).
    public func liveNoteRawText(forRelativePath targetOrPath: String) -> String? {
        let resolved = vaultManager.linkIndex.resolveWikilink(targetOrPath) ?? targetOrPath
        if isNoteLocked(relativePath: resolved) {
            return nil
        }
        if let tab = openTabs.first(where: { $0.document.relativePath == resolved }) {
            return tab.document.rawText
        }
        if let sec = secondaryNoteDocument, sec.relativePath == resolved {
            return sec.rawText
        }
        if let indexed = vaultManager.linkIndex.rawText(for: resolved) {
            return indexed
        }
        if let rootURL = vaultManager.activeVaultURL {
            let fileURL = rootURL.appendingPathComponent(resolved)
            return try? String(contentsOf: fileURL, encoding: .utf8)
        }
        return nil
    }

    /// Applies an edit made inside an embedded `![[Note#^block]]` frame back to the source note cleanly.
    public func updateEmbeddedBlock(
        noteRelativePath: String,
        blockID: String,
        updatedCleanMarkdown: String
    ) {
        let resolved = vaultManager.linkIndex.resolveWikilink(noteRelativePath) ?? noteRelativePath
        guard let currentText = liveNoteRawText(forRelativePath: resolved),
              let patched = BlockEmbedResolver.replaceBlock(
                blockID: blockID,
                in: currentText,
                withNewCleanMarkdown: updatedCleanMarkdown,
                syntax: settings.syntaxExtensions
              ) else {
            return
        }
        guard patched != currentText else { return }

        if let tabIdx = openTabs.firstIndex(where: { $0.document.relativePath == resolved }) {
            openTabs[tabIdx].document.rawText = patched
            openTabs[tabIdx].document.isDirty = true
            if !openTabs[tabIdx].document.isEncrypted {
                vaultManager.linkIndex.updateNote(
                    relativePath: resolved,
                    rawText: patched,
                    syntax: settings.syntaxExtensions
                )
            } else {
                encryptionSessions.touch(resolved)
            }
            if isPreviewWindowPinned && pinnedPreviewRelativePath == resolved {
                pinnedPreviewText = patched
            }
            scheduleDebouncedSave(forTabID: openTabs[tabIdx].id)
        } else {
            do {
                try vaultManager.writeNote(
                    relativePath: resolved,
                    content: patched,
                    syntax: settings.syntaxExtensions
                )
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }

        if var sec = secondaryNoteDocument, sec.relativePath == resolved {
            sec.rawText = patched
            secondaryNoteDocument = sec
        }

        blockSyncRevision &+= 1
    }

    /// Assigns a `^block-id` if needed for the block at `lineNumber` (0-based) and copies `![[Note#^block]]`.
    public func copySyncedBlockEmbed(forBlockAtLine zeroBasedLine: Int? = nil) {
        guard let idx = activeTabIndex,
              openTabs[idx].document.fileKind == .markdown else {
            return
        }
        let doc = openTabs[idx].document
        guard !doc.rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showStatusBanner("Cannot copy embed from an empty note")
            return
        }

        var targetZeroBased = zeroBasedLine
        #if os(macOS)
        if targetZeroBased == nil,
           let textView = NSApp.keyWindow?.firstResponder as? TextraNSTextView {
            let nsString = textView.string as NSString
            let loc = min(textView.selectedRange().location, nsString.length)
            var lineIdx = 0
            var pos = 0
            while pos < loc {
                let lineRange = nsString.lineRange(for: NSRange(location: pos, length: 0))
                if NSMaxRange(lineRange) <= loc {
                    lineIdx += 1
                    pos = NSMaxRange(lineRange)
                } else {
                    break
                }
            }
            targetZeroBased = lineIdx
        }
        #endif

        let oneBasedLine = max(0, targetZeroBased ?? activeCursorLineByTabID[openTabs[idx].id] ?? 0) + 1
        let ensured = BlockEmbedResolver.ensureBlockID(
            atLine: oneBasedLine,
            in: doc.rawText,
            syntax: settings.syntaxExtensions
        )
        if ensured.updatedMarkdown != doc.rawText {
            updateActiveText(ensured.updatedMarkdown)
        }
        let embedSyntax = "![[\(doc.title)#^\(ensured.blockID)]]"
        TextraPasteboard.copyString(embedSyntax)
        showStatusBanner("Copied synced embed \(embedSyntax)")
    }

    // MARK: - Private Helpers

    /// Immediately persists all tabs that currently have unsaved edits.
    public func flushAllDirtySaves() {
        flushPendingIndexUpdate()
        saveTask?.cancel()
        for idx in openTabs.indices where openTabs[idx].document.isDirty {
            saveTab(at: idx)
        }
    }

    private func scheduleDebouncedSave(forTabID tabID: UUID) {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            if let idx = self.openTabs.firstIndex(where: { $0.id == tabID }) {
                self.saveTab(at: idx)
            }
        }
    }

    private func saveTab(at index: Int) {
        flushPendingIndexUpdate()
        guard openTabs.indices.contains(index) else { return }
        let doc = openTabs[index].document
        do {
            if doc.isEncrypted {
                guard let session = encryptionSessions.session(for: doc.relativePath) else {
                    return
                }
                let encryptedEnvelope = try NoteEncryptionEngine.encryptWithDerivedKey(
                    plaintext: doc.rawText,
                    key: session.key,
                    salt: session.salt,
                    iterations: session.iterations,
                    hint: session.hint
                )
                try vaultManager.writeNote(
                    relativePath: doc.relativePath,
                    content: encryptedEnvelope,
                    syntax: settings.syntaxExtensions
                )
                encryptionSessions.touch(doc.relativePath)
                openTabs[index].document.isDirty = false
                openTabs[index].document.lastSavedAt = Date()
                openTabs[index].lastKnownDiskHash = ExternalConflictHelper.sha256Hex(ofUTF8: encryptedEnvelope)
                externalConflicts.removeValue(forKey: doc.relativePath)
                return
            }

            try vaultManager.writeNote(
                relativePath: doc.relativePath,
                content: doc.rawText,
                syntax: settings.syntaxExtensions
            )
            if let vaultID = vaultManager.activeVault?.id {
                vaultManager.recoveryStore.captureSnapshotIfNeeded(
                    vaultID: vaultID,
                    relativePath: doc.relativePath,
                    content: doc.rawText,
                    force: false
                )
            }
            openTabs[index].document.isDirty = false
            openTabs[index].document.lastSavedAt = Date()
            openTabs[index].lastKnownDiskHash = ExternalConflictHelper.sha256Hex(ofUTF8: doc.rawText)
            externalConflicts.removeValue(forKey: doc.relativePath)
            if doc.fileKind == .markdown {
                upsertSpotlightForDocument(doc)
            }
            #if os(iOS)
            watchSyncManager.scheduleSync()
            #endif

            if settings.isPluginEnabled(.semanticSearch), doc.fileKind == .markdown {
                let path = doc.relativePath
                let title = doc.title
                let rawText = doc.rawText
                let tags = vaultManager.linkIndex.entriesByPath[path]?.tags ?? []
                let preferContextual = settings.semanticSearchSettings.preferContextualEmbeddings
                let linkIndex = vaultManager.linkIndex
                Task { @MainActor [weak self] in
                    let computed = await Task.detached(priority: .utility) {
                        SemanticRelatedEngine.computeEmbedding(
                            relativePath: path,
                            title: title,
                            rawText: rawText,
                            tags: tags,
                            preferContextual: preferContextual
                        )
                    }.value
                    linkIndex.upsertEmbedding(computed)
                    if self?.activeDocument?.relativePath == path {
                        self?.refreshRelatedMatchesForActiveNote()
                    }
                }
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func firstMarkdownPath(in nodes: [VaultNode]) -> String? {
        for node in nodes {
            if node.kind == .markdown { return node.relativePath }
            if let children = node.children, let nested = firstMarkdownPath(in: children) {
                return nested
            }
        }
        return nil
    }

    private func uniqueUntitledName(inFolder folder: String?, ext: String = "md", prefix: String = "Untitled") -> String {
        let fm = FileManager.default
        var counter = 1
        while true {
            let candidate = counter == 1 ? prefix : "\(prefix) \(counter)"
            let relPath = (folder?.isEmpty == false) ? "\(folder!)/\(candidate).\(ext)" : "\(candidate).\(ext)"
            if let root = vaultManager.activeVaultURL {
                let target = root.appendingPathComponent(relPath)
                if !fm.fileExists(atPath: target.path) {
                    return candidate
                }
            } else if !vaultManager.linkIndex.entriesByPath.keys.contains(relPath) {
                return candidate
            }
            counter += 1
        }
    }

    #if os(macOS)
    // MARK: - MCP Bridge Lifecycle & Live Adapter

    public func startMCPServer() {
        if mcpProtocolHandler == nil {
            let adapter = LiveWorkspaceMCPAdapter(workspace: self)
            mcpProtocolHandler = MCPProtocolHandler(adapter: adapter)
        }
        guard let handler = mcpProtocolHandler else { return }
        let mcpSettings = settings.mcpBridgeSettings
        mcpServer.start(
            port: mcpSettings.port,
            requireBearerAuth: mcpSettings.requireBearerAuth,
            bearerToken: mcpSettings.bearerToken,
            executor: { body in
                await handler.handleHTTPBody(body)
            },
            onStatusChange: { [weak self] newStatus in
                self?.mcpServerStatus = newStatus
            }
        )
    }

    public func stopMCPServer() {
        mcpServer.stop(notify: true)
    }

    public func restartMCPServer() {
        stopMCPServer()
        if settings.isPluginEnabled(.mcpBridge) {
            startMCPServer()
        }
    }

    public func syncMCPServerWithSettings() {
        let mcpSettings = settings.mcpBridgeSettings
        mcpServer.updateSecurityConfig(
            requireBearerAuth: mcpSettings.requireBearerAuth,
            bearerToken: mcpSettings.bearerToken
        )
        if settings.isPluginEnabled(.mcpBridge) {
            if !mcpServerStatus.isRunning {
                startMCPServer()
            }
        } else {
            stopMCPServer()
        }
    }

    public func clearMCPActivityLog() {
        mcpActivityLog.removeAll()
    }

    fileprivate func activeEditorSnapshotForMCP() -> (relativePath: String, fileKind: VaultFileKind, content: String, isDirty: Bool)? {
        guard let doc = activeDocument else { return nil }
        return (doc.relativePath, doc.fileKind, doc.rawText, doc.isDirty)
    }

    fileprivate func flushDirtyBufferBeforeAIEdit(relativePath: String) {
        if let tabIdx = openTabs.firstIndex(where: { $0.document.relativePath == relativePath && $0.document.isDirty }) {
            let doc = openTabs[tabIdx].document
            if doc.isEncrypted {
                saveTab(at: tabIdx)
            } else {
                if let vaultID = vaultManager.activeVault?.id {
                    vaultManager.recoveryStore.captureSnapshotIfNeeded(
                        vaultID: vaultID,
                        relativePath: doc.relativePath,
                        content: doc.rawText,
                        force: true,
                        origin: .user,
                        action: .modified,
                        label: "Auto-saved before AI edit"
                    )
                }
                try? vaultManager.writeRawFile(
                    relativePath: doc.relativePath,
                    content: doc.rawText,
                    syntax: settings.syntaxExtensions
                )
                openTabs[tabIdx].document.isDirty = false
                openTabs[tabIdx].document.lastSavedAt = Date()
            }
        }

        if let sec = secondaryNoteDocument, sec.relativePath == relativePath, sec.isDirty {
            if sec.isEncrypted, let session = encryptionSessions.session(for: sec.relativePath),
               let sealed = try? NoteEncryptionEngine.encryptWithDerivedKey(
                   plaintext: sec.rawText,
                   key: session.key,
                   salt: session.salt,
                   iterations: session.iterations,
                   hint: session.hint
               ) {
                try? vaultManager.writeRawFile(
                    relativePath: sec.relativePath,
                    content: sealed,
                    syntax: settings.syntaxExtensions
                )
            } else if !sec.isEncrypted {
                if let vaultID = vaultManager.activeVault?.id {
                    vaultManager.recoveryStore.captureSnapshotIfNeeded(
                        vaultID: vaultID,
                        relativePath: sec.relativePath,
                        content: sec.rawText,
                        force: true,
                        origin: .user,
                        action: .modified,
                        label: "Auto-saved before AI edit"
                    )
                }
                try? vaultManager.writeRawFile(
                    relativePath: sec.relativePath,
                    content: sec.rawText,
                    syntax: settings.syntaxExtensions
                )
            }
            secondaryNoteDocument?.isDirty = false
        }
    }
    #endif

    fileprivate func didApplyMCPMutation(relativePath: String, newRelativePath: String?, deleted: Bool) {
        if deleted {
            encryptionSessions.lock(relativePath)
            let tabsToClose = openTabs.filter { $0.document.relativePath == relativePath }.map(\.id)
            for tabID in tabsToClose {
                closeTab(tabID)
            }
            if case .secondaryNote(let secPath) = splitMode, secPath == relativePath {
                splitMode = .none
                secondaryNoteDocument = nil
            }
            if isPreviewWindowPinned, pinnedPreviewRelativePath == relativePath {
                unpinDetachedPreview()
            }
            blockSyncRevision &+= 1
            return
        }

        if let newRelativePath, newRelativePath != relativePath {
            encryptionSessions.handlePathChange(from: relativePath, to: newRelativePath)
            for idx in openTabs.indices where openTabs[idx].document.relativePath == relativePath {
                if let reloaded = try? resolvedDocumentForUI(relativePath: newRelativePath) {
                    openTabs[idx].document = reloaded
                }
            }
            if case .secondaryNote(let secPath) = splitMode, secPath == relativePath {
                splitMode = .secondaryNote(newRelativePath)
                secondaryNoteDocument = try? resolvedDocumentForUI(relativePath: newRelativePath)
            }
            if isPreviewWindowPinned, pinnedPreviewRelativePath == relativePath {
                pinnedPreviewRelativePath = newRelativePath
                if !isNoteLocked(relativePath: newRelativePath),
                   let reloaded = try? resolvedDocumentForUI(relativePath: newRelativePath) {
                    pinnedPreviewText = reloaded.rawText
                }
            }
        } else {
            refreshOpenTabsFromDisk(paths: [relativePath])
            if let sec = secondaryNoteDocument, sec.relativePath == relativePath,
               let reloaded = try? resolvedDocumentForUI(relativePath: relativePath) {
                secondaryNoteDocument = reloaded
            }
            if isPreviewWindowPinned, pinnedPreviewRelativePath == relativePath,
               !isNoteLocked(relativePath: relativePath),
               let reloaded = try? resolvedDocumentForUI(relativePath: relativePath) {
                pinnedPreviewText = reloaded.rawText
            }
        }

        let targetPath = newRelativePath ?? relativePath
        if settings.isPluginEnabled(.semanticSearch) {
            if let entry = vaultManager.linkIndex.entriesByPath[targetPath],
               let rawText = vaultManager.linkIndex.rawText(for: targetPath) {
                let preferContextual = settings.semanticSearchSettings.preferContextualEmbeddings
                let linkIndex = vaultManager.linkIndex
                Task { @MainActor [weak self] in
                    let computed = await Task.detached(priority: .utility) {
                        SemanticRelatedEngine.computeEmbedding(
                            relativePath: targetPath,
                            title: entry.title,
                            rawText: rawText,
                            tags: entry.tags,
                            preferContextual: preferContextual
                        )
                    }.value
                    linkIndex.upsertEmbedding(computed)
                    if self?.activeDocument?.relativePath == targetPath {
                        self?.refreshRelatedMatchesForActiveNote()
                    }
                }
            }
        }
        blockSyncRevision &+= 1
    }

    #if os(macOS)
    fileprivate func recordMCPActivity(_ entry: MCPActivityEntry) {
        mcpActivityLog.insert(entry, at: 0)
        if mcpActivityLog.count > 100 {
            mcpActivityLog.removeLast(mcpActivityLog.count - 100)
        }
    }

    fileprivate func listConnectedSourcesForMCP() -> [MCPSourceSummary] {
        let activeID = vaultManager.activeVault?.id
        var list = vaultManager.savedVaults.map { descriptor in
            MCPSourceSummary(
                id: descriptor.id.uuidString,
                name: descriptor.name,
                isActive: descriptor.id == activeID
            )
        }
        if let active = vaultManager.activeVault,
           !list.contains(where: { $0.id == active.id.uuidString }) {
            list.insert(
                MCPSourceSummary(id: active.id.uuidString, name: active.name, isActive: true),
                at: 0
            )
        }
        return list
    }

    fileprivate func switchActiveSourceForMCP(idOrName: String) throws -> MCPSourceSummary {
        let query = idOrName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            throw VaultError.noActiveVault
        }
        guard let descriptor = vaultManager.savedVaults.first(where: {
            $0.id.uuidString.caseInsensitiveCompare(query) == .orderedSame
                || $0.name.caseInsensitiveCompare(query) == .orderedSame
        }) else {
            throw NSError(
                domain: "TextraMCP",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Connected Source '\(query)' was not found."]
            )
        }
        if vaultManager.activeVault?.id != descriptor.id {
            try vaultManager.openSavedVault(descriptor, syntax: settings.syntaxExtensions)
            lastErrorMessage = nil
            handleVaultSwitch()
        }
        return MCPSourceSummary(id: descriptor.id.uuidString, name: descriptor.name, isActive: true)
    }

    fileprivate func currentUIStateForMCP() -> MCPWorkspaceUIState {
        let centerName: String
        let basesFolder: String?
        switch centerMode {
        case .editor:
            centerName = "editor"
            basesFolder = nil
        case .globalGraph:
            centerName = "globalGraph"
            basesFolder = nil
        case .tasksDashboard:
            centerName = "tasksDashboard"
            basesFolder = nil
        case .bases(let folder):
            centerName = "bases"
            basesFolder = folder
        case .flashcards:
            centerName = "flashcards"
            basesFolder = nil
        }

        let splitName: String
        let secondaryPath: String?
        switch splitMode {
        case .none:
            splitName = "none"
            secondaryPath = nil
        case .linkedPreview:
            splitName = "linkedPreview"
            secondaryPath = nil
        case .secondaryNote(let path):
            splitName = "secondaryNote"
            secondaryPath = path
        }

        return MCPWorkspaceUIState(
            activeSourceName: vaultManager.activeVault?.name,
            activeSourceID: vaultManager.activeVault?.id.uuidString,
            activeNotePath: activeDocument?.relativePath,
            openTabs: openTabs.map(\.document.relativePath),
            editorMode: (activeTab?.editorMode ?? globalEditorMode).rawValue,
            standardSubMode: (activeTab?.standardSubMode ?? globalStandardSubMode).rawValue,
            centerMode: centerName,
            basesFolder: basesFolder,
            isLeftSidebarVisible: isLeftSidebarVisible,
            leftSidebarTab: leftSidebarTab.rawValue,
            isRightSidebarVisible: isRightSidebarVisible,
            rightSidebarTab: rightSidebarTab.rawValue,
            splitMode: splitName,
            secondaryNotePath: secondaryPath,
            splitOrientation: splitOrientation.rawValue
        )
    }

    fileprivate func applyUIControlForMCP(_ update: MCPWorkspaceUIUpdate) throws -> MCPWorkspaceUIState {
        if let path = update.openNotePath {
            openNote(
                relativePath: path,
                atLine: update.lineNumber,
                recordHistory: true,
                highlightTarget: update.lineNumber != nil
            )
        }
        if let mode = update.editorMode {
            setActiveEditorMode(mode)
        }
        if let subMode = update.standardSubMode {
            setActiveStandardSubMode(subMode)
        }
        if let center = update.centerMode {
            switch center {
            case "editor":
                centerMode = .editor
            case "globalGraph":
                centerMode = .globalGraph
            case "tasksDashboard":
                centerMode = .tasksDashboard
            case "bases":
                let folder = (update.basesFolder?.isEmpty == false) ? update.basesFolder : nil
                centerMode = .bases(folder: folder)
            case "flashcards":
                centerMode = .flashcards
            default:
                break
            }
        } else if let basesFolder = update.basesFolder {
            centerMode = .bases(folder: basesFolder.isEmpty ? nil : basesFolder)
        }
        if let leftVis = update.isLeftSidebarVisible {
            isLeftSidebarVisible = leftVis
        }
        if let rawLeftTab = update.leftSidebarTab, let leftTab = LeftSidebarTab(rawValue: rawLeftTab) {
            leftSidebarTab = leftTab
        }
        if let rightVis = update.isRightSidebarVisible {
            isRightSidebarVisible = rightVis
        }
        if let rawRightTab = update.rightSidebarTab, let rightTab = RightSidebarTab(rawValue: rawRightTab) {
            rightSidebarTab = rightTab
        }
        if let rawOrientation = update.splitOrientation, let orientation = SplitOrientation(rawValue: rawOrientation) {
            splitOrientation = orientation
        }
        if let rawSplit = update.splitMode {
            switch rawSplit {
            case "none":
                splitMode = .none
            case "linkedPreview":
                if canUseSplitPreviewForActiveDocument {
                    splitMode = .linkedPreview
                }
            case "secondaryNote":
                if let secPath = update.secondaryNotePath {
                    openInSplitPane(relativePath: secPath)
                }
            default:
                break
            }
        }
        return currentUIStateForMCP()
    }
    #endif

    // MARK: - Password-Protected Encrypted Notes & Live MCP Approvals

    private func resolvedDocumentForUI(relativePath: String) throws -> NoteDocument {
        var doc = try vaultManager.readNote(relativePath: relativePath)
        if doc.isEncrypted,
           let session = encryptionSessions.session(for: relativePath),
           let decrypted = try? NoteEncryptionEngine.decryptWithDerivedKey(rawText: doc.rawText, key: session.key) {
            doc.rawText = decrypted.plaintext
            encryptionSessions.touch(relativePath)
        }
        return doc
    }

    public func isNoteLocked(document: NoteDocument) -> Bool {
        document.isEncrypted && !encryptionSessions.isUnlocked(document.relativePath)
    }

    public func isNoteLocked(relativePath: String) -> Bool {
        if let tab = openTabs.first(where: { $0.document.relativePath == relativePath }) {
            return isNoteLocked(document: tab.document)
        }
        if let entry = vaultManager.linkIndex.entriesByPath[relativePath] {
            return entry.isEncrypted && !encryptionSessions.isUnlocked(relativePath)
        }
        return false
    }

    public func beginEncryptNote(relativePath: String) {
        if !settings.hasDismissedEncryptionNotice {
            pendingEncryptNoticePath = relativePath
        } else {
            encryptSheetTargetPath = relativePath
        }
    }

    public func confirmFirstTimeEncryptionNotice(dontShowAgain: Bool) {
        if dontShowAgain {
            settings.hasDismissedEncryptionNotice = true
        }
        let target = pendingEncryptNoticePath
        pendingEncryptNoticePath = nil
        if let target {
            encryptSheetTargetPath = target
        }
    }

    public func cancelFirstTimeEncryptionNotice() {
        pendingEncryptNoticePath = nil
    }

    public func encryptNote(
        relativePath: String,
        password: String,
        hint: String?,
        purgePlaintextSnapshots: Bool = true
    ) throws {
        let plaintext: String
        if let tabIdx = openTabs.firstIndex(where: { $0.document.relativePath == relativePath }) {
            if openTabs[tabIdx].document.isEncrypted && !encryptionSessions.isUnlocked(relativePath) {
                throw NoteEncryptionError.invalidFormat
            }
            plaintext = openTabs[tabIdx].document.rawText
        } else {
            let doc = try vaultManager.readNote(relativePath: relativePath)
            if doc.isEncrypted {
                throw NoteEncryptionError.invalidFormat
            }
            plaintext = doc.rawText
        }

        let sealed = try NoteEncryptionEngine.encrypt(
            plaintext: plaintext,
            password: password,
            hint: hint
        )
        try vaultManager.writeNote(
            relativePath: relativePath,
            content: sealed.markdown,
            syntax: settings.syntaxExtensions
        )
        if purgePlaintextSnapshots {
            vaultManager.purgeRecoverySnapshots(relativePath: relativePath)
        }
        #if canImport(CoreSpotlight)
        if let vaultID = vaultManager.activeVault?.id {
            spotlightIndexer.removeNote(vaultID: vaultID, relativePath: relativePath)
        }
        #endif

        let cleanedHint = hint?.trimmingCharacters(in: .whitespacesAndNewlines)
        encryptionSessions.unlock(
            relativePath: relativePath,
            key: sealed.key,
            salt: sealed.salt,
            iterations: sealed.iterations,
            hint: cleanedHint?.isEmpty == false ? cleanedHint : nil
        )

        for idx in openTabs.indices where openTabs[idx].document.relativePath == relativePath {
            openTabs[idx].document.isEncrypted = true
            openTabs[idx].document.rawText = plaintext
            openTabs[idx].document.isDirty = false
            openTabs[idx].document.lastSavedAt = Date()
            openTabs[idx].lastKnownDiskHash = ExternalConflictHelper.sha256Hex(ofUTF8: sealed.markdown)
        }
        externalConflicts.removeValue(forKey: relativePath)
        if var sec = secondaryNoteDocument, sec.relativePath == relativePath {
            sec.isEncrypted = true
            sec.rawText = plaintext
            sec.isDirty = false
            secondaryNoteDocument = sec
        }

        vaultManager.refreshTreeAndIndex(syntax: settings.syntaxExtensions)
        refreshRelatedMatchesForActiveNote()
        showStatusBanner("Encrypted '\((relativePath as NSString).lastPathComponent)'")
    }

    public func unlockNote(relativePath: String, password: String) throws {
        let diskDoc = try vaultManager.readNote(relativePath: relativePath)
        guard diskDoc.isEncrypted else { return }
        let decrypted = try NoteEncryptionEngine.decrypt(rawText: diskDoc.rawText, password: password)
        guard let saltData = Data(base64Encoded: decrypted.header.envelope.salt) else {
            throw NoteEncryptionError.invalidFormat
        }
        encryptionSessions.unlock(
            relativePath: relativePath,
            key: decrypted.key,
            salt: saltData,
            iterations: decrypted.header.envelope.iterations,
            hint: decrypted.header.hint
        )

        for idx in openTabs.indices where openTabs[idx].document.relativePath == relativePath {
            openTabs[idx].document.isEncrypted = true
            openTabs[idx].document.rawText = decrypted.plaintext
            openTabs[idx].document.isDirty = false
        }
        if var sec = secondaryNoteDocument, sec.relativePath == relativePath {
            sec.isEncrypted = true
            sec.rawText = decrypted.plaintext
            sec.isDirty = false
            secondaryNoteDocument = sec
        }
        if isPreviewWindowPinned && pinnedPreviewRelativePath == relativePath {
            pinnedPreviewText = decrypted.plaintext
        }
        blockSyncRevision &+= 1
    }

    public func lockNote(relativePath: String) {
        if let tabIdx = openTabs.firstIndex(where: { $0.document.relativePath == relativePath }),
           openTabs[tabIdx].document.isDirty {
            saveTab(at: tabIdx)
        }
        encryptionSessions.lock(relativePath)
        for idx in openTabs.indices where openTabs[idx].document.relativePath == relativePath {
            if let envelopeDoc = try? vaultManager.readNote(relativePath: relativePath) {
                openTabs[idx].document = envelopeDoc
            } else {
                openTabs[idx].document.rawText = ""
                openTabs[idx].document.isDirty = false
            }
        }
        if let sec = secondaryNoteDocument, sec.relativePath == relativePath {
            if let envelopeDoc = try? vaultManager.readNote(relativePath: relativePath) {
                secondaryNoteDocument = envelopeDoc
            } else {
                secondaryNoteDocument?.rawText = ""
            }
        }
        if isPreviewWindowPinned && pinnedPreviewRelativePath == relativePath {
            pinnedPreviewText = ""
        }
        blockSyncRevision &+= 1
    }

    public func lockAllEncryptedNotes() {
        for idx in openTabs.indices where openTabs[idx].document.isEncrypted && openTabs[idx].document.isDirty {
            saveTab(at: idx)
        }
        let previouslyUnlocked = Array(encryptionSessions.unlockedPaths)
        encryptionSessions.lockAll()
        for path in previouslyUnlocked {
            for idx in openTabs.indices where openTabs[idx].document.relativePath == path {
                if let envelopeDoc = try? vaultManager.readNote(relativePath: path) {
                    openTabs[idx].document = envelopeDoc
                } else {
                    openTabs[idx].document.rawText = ""
                    openTabs[idx].document.isDirty = false
                }
            }
            if let sec = secondaryNoteDocument, sec.relativePath == path {
                if let envelopeDoc = try? vaultManager.readNote(relativePath: path) {
                    secondaryNoteDocument = envelopeDoc
                } else {
                    secondaryNoteDocument?.rawText = ""
                }
            }
            if isPreviewWindowPinned && pinnedPreviewRelativePath == path {
                pinnedPreviewText = ""
            }
        }
        if !previouslyUnlocked.isEmpty {
            blockSyncRevision &+= 1
            showStatusBanner("Locked all encrypted notes")
        }
    }

    public func changeNotePassword(
        relativePath: String,
        currentPassword: String,
        newPassword: String,
        newHint: String?
    ) throws {
        if let tabIdx = openTabs.firstIndex(where: { $0.document.relativePath == relativePath }),
           openTabs[tabIdx].document.isDirty,
           encryptionSessions.isUnlocked(relativePath) {
            saveTab(at: tabIdx)
        }
        let diskDoc = try vaultManager.readNote(relativePath: relativePath)
        guard diskDoc.isEncrypted else {
            throw NoteEncryptionError.invalidFormat
        }
        let decrypted = try NoteEncryptionEngine.decrypt(rawText: diskDoc.rawText, password: currentPassword)
        let sealed = try NoteEncryptionEngine.encrypt(
            plaintext: decrypted.plaintext,
            password: newPassword,
            hint: newHint
        )
        try vaultManager.writeNote(
            relativePath: relativePath,
            content: sealed.markdown,
            syntax: settings.syntaxExtensions
        )
        let cleanedHint = newHint?.trimmingCharacters(in: .whitespacesAndNewlines)
        encryptionSessions.unlock(
            relativePath: relativePath,
            key: sealed.key,
            salt: sealed.salt,
            iterations: sealed.iterations,
            hint: cleanedHint?.isEmpty == false ? cleanedHint : nil
        )
        showStatusBanner("Password updated for '\((relativePath as NSString).lastPathComponent)'")
    }

    public func decryptNotePermanently(relativePath: String, password: String) throws {
        if let tabIdx = openTabs.firstIndex(where: { $0.document.relativePath == relativePath }),
           openTabs[tabIdx].document.isDirty,
           encryptionSessions.isUnlocked(relativePath) {
            saveTab(at: tabIdx)
        }
        let diskDoc = try vaultManager.readNote(relativePath: relativePath)
        guard diskDoc.isEncrypted else { return }
        let decrypted = try NoteEncryptionEngine.decrypt(rawText: diskDoc.rawText, password: password)

        encryptionSessions.lock(relativePath)
        try vaultManager.writeNote(
            relativePath: relativePath,
            content: decrypted.plaintext,
            syntax: settings.syntaxExtensions
        )
        for idx in openTabs.indices where openTabs[idx].document.relativePath == relativePath {
            openTabs[idx].document.isEncrypted = false
            openTabs[idx].document.rawText = decrypted.plaintext
            openTabs[idx].document.isDirty = false
            openTabs[idx].document.lastSavedAt = Date()
            openTabs[idx].lastKnownDiskHash = ExternalConflictHelper.sha256Hex(ofUTF8: decrypted.plaintext)
        }
        externalConflicts.removeValue(forKey: relativePath)
        if var sec = secondaryNoteDocument, sec.relativePath == relativePath {
            sec.isEncrypted = false
            sec.rawText = decrypted.plaintext
            sec.isDirty = false
            secondaryNoteDocument = sec
        }
        vaultManager.refreshTreeAndIndex(syntax: settings.syntaxExtensions)
        if settings.isPluginEnabled(.semanticSearch) {
            refreshSemanticIndex()
        }
        if let doc = try? vaultManager.readNote(relativePath: relativePath) {
            upsertSpotlightForDocument(doc)
        }
        showStatusBanner("Removed encryption from '\((relativePath as NSString).lastPathComponent)'")
    }

    public func openExportSheet() {
        guard let doc = activeDocument, doc.fileKind == .markdown else {
            showStatusBanner("Open a Markdown note to export or print")
            return
        }
        if isNoteLocked(document: doc) {
            showStatusBanner("Unlock the encrypted note before exporting or printing")
            return
        }
        isExportSheetPresented = true
    }

    public func openVoiceRecorder() {
        guard settings.isPluginEnabled(.voiceNotes) else {
            showStatusBanner("Enable Voice Notes & Local Dictation in Settings → Built-in Plugins")
            return
        }
        guard let doc = activeDocument, doc.fileKind == .markdown else {
            showStatusBanner("Open a Markdown note to record a voice note or dictate text")
            return
        }
        if isNoteLocked(document: doc) {
            showStatusBanner("Unlock the encrypted note before dictating into it")
            return
        }
        isVoiceRecorderPresented = true
    }

    public func insertVoiceCaptureResult(
        mode: VoiceCaptureMode,
        stagedAudioURL: URL?,
        transcript: String
    ) {
        guard let doc = activeDocument,
              doc.fileKind == .markdown,
              !isNoteLocked(document: doc),
              let vaultRoot = vaultManager.activeVaultURL else {
            if let stagedAudioURL {
                try? FileManager.default.removeItem(at: stagedAudioURL)
            }
            return
        }

        var savedAudioRelPath: String?
        if mode == .audioAndTranscript, let stagedAudioURL {
            let folderRaw = settings.voiceAttachmentsFolder
                .replacingOccurrences(of: "\\", with: "/")
                .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            let targetFolder = folderRaw.isEmpty ? "Attachments" : folderRaw
            let filename = VoiceNoteMarkdownFormatter.makeAudioFilename()
            let relPath = "\(targetFolder)/\(filename)"
            let destDir = vaultRoot.appendingPathComponent(targetFolder, isDirectory: true)
            let destURL = vaultRoot.appendingPathComponent(relPath)

            do {
                try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
                recordInternalVaultWrite(relativePath: relPath)
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.moveItem(at: stagedAudioURL, to: destURL)
                savedAudioRelPath = relPath
                vaultManager.refreshTreeAndIndex(syntax: settings.syntaxExtensions)
            } catch {
                try? FileManager.default.removeItem(at: stagedAudioURL)
                lastErrorMessage = error.localizedDescription
                return
            }
        }

        let insertion = VoiceNoteMarkdownFormatter.formatMarkdownInsertion(
            mode: mode,
            audioRelativePath: savedAudioRelPath,
            transcript: transcript
        )
        let cleanedInsertion = insertion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedInsertion.isEmpty else { return }

        let current = doc.rawText
        let sep: String
        if current.isEmpty {
            sep = ""
        } else if current.hasSuffix("\n\n") {
            sep = ""
        } else if current.hasSuffix("\n") {
            sep = "\n"
        } else {
            sep = "\n\n"
        }

        updateActiveText(current + sep + cleanedInsertion + "\n")
        showStatusBanner(savedAudioRelPath != nil ? "Inserted voice note & transcript" : "Inserted dictated text")
    }

    public func renderedExportHTML(palette: TextraThemePalette? = nil) -> String? {
        guard let doc = activeDocument,
              doc.fileKind == .markdown,
              !isNoteLocked(document: doc) else {
            return nil
        }
        let appColors = palette.map { WebKitExportPrintController.exportPalette(from: $0) }
            ?? WebKitExportPrintController.resolveAppPalette(for: settings)
        return NoteHTMLExporter.exportHTML(
            title: doc.title,
            rawMarkdown: doc.rawText,
            relativePath: doc.relativePath,
            options: exportOptions,
            appPalette: appColors,
            syntaxSettings: settings.syntaxExtensions,
            vaultRootURL: vaultManager.activeVaultURL,
            allVaultFiles: vaultManager.allRelativeFilePaths()
        )
    }

    public func printActiveNoteNow() {
        guard let doc = activeDocument,
              doc.fileKind == .markdown,
              !isNoteLocked(document: doc),
              let html = renderedExportHTML(palette: nil) else {
            showStatusBanner("Open an unlocked Markdown note to print")
            return
        }
        WebKitExportPrintController.shared.presentNativePrintSheet(
            html: html,
            jobTitle: doc.title,
            options: exportOptions,
            onError: { [weak self] err in
                self?.lastErrorMessage = err
            }
        )
    }

    public func exportOfflineDecryptorHTML() {
        #if os(macOS)
        let panel = NSSavePanel()
        panel.title = "Export Textra Offline Decryptor"
        panel.nameFieldStringValue = "textra-offline-decryptor.html"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let targetURL = panel.url else { return }
        do {
            try NoteEncryptionEngine.generateOfflineDecryptorHTML()
                .write(to: targetURL, atomically: true, encoding: .utf8)
            showStatusBanner("Exported offline HTML decryptor")
        } catch {
            lastErrorMessage = error.localizedDescription
        }
        #elseif os(iOS)
        do {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("textra-offline-decryptor.html")
            try NoteEncryptionEngine.generateOfflineDecryptorHTML()
                .write(to: url, atomically: true, encoding: .utf8)
            WebKitExportPrintController.shared.presentShareSheet(for: url)
            showStatusBanner("Prepared offline HTML decryptor")
        } catch {
            lastErrorMessage = error.localizedDescription
        }
        #endif
    }

    #if os(macOS)
    @MainActor
    fileprivate func enqueueMCPApproval(_ request: MCPApprovalRequest) async -> MCPApprovalDecision {
        await withCheckedContinuation { continuation in
            if activeMCPApprovalRequest == nil && activeMCPApprovalContinuation == nil {
                presentMCPApproval(request, continuation: continuation)
            } else {
                mcpApprovalQueue.append((request, continuation))
            }
        }
    }

    @MainActor
    private func presentMCPApproval(
        _ request: MCPApprovalRequest,
        continuation: CheckedContinuation<MCPApprovalDecision, Never>
    ) {
        activeMCPApprovalContinuation = continuation
        activeMCPApprovalRequest = request
        #if os(macOS)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.requestUserAttention(.informationalRequest)
        #endif
        mcpApprovalTimeoutTask?.cancel()
        mcpApprovalTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(90))
            guard !Task.isCancelled, let self else { return }
            self.resolveActiveMCPApproval(.deny(reason: "Timed out waiting for user confirmation in Textra."))
        }
    }

    @MainActor
    public func resolveActiveMCPApproval(_ decision: MCPApprovalDecision) {
        guard let cont = activeMCPApprovalContinuation else { return }
        activeMCPApprovalContinuation = nil
        activeMCPApprovalRequest = nil
        mcpApprovalTimeoutTask?.cancel()
        mcpApprovalTimeoutTask = nil
        cont.resume(returning: decision)

        if !mcpApprovalQueue.isEmpty {
            let next = mcpApprovalQueue.removeFirst()
            presentMCPApproval(next.request, continuation: next.continuation)
        }
    }

    public func verifyPasswordForMCPApproval(relativePath: String, password: String) -> String? {
        guard let rootURL = vaultManager.activeVaultURL else {
            return "No active vault is open."
        }
        let fileURL = rootURL.appendingPathComponent(relativePath)
        guard let rawDisk = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return "Could not read encrypted note '\(relativePath)'."
        }
        do {
            _ = try NoteEncryptionEngine.decrypt(rawText: rawDisk, password: password)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
    #endif

    private func startEncryptionAutoLockMonitoring() {
        autoLockTask?.cancel()
        relatedMatchesTask?.cancel()
        semanticIndexingTask?.cancel()
        autoLockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self else { break }
                let timeoutMinutes = self.settings.encryptedNoteAutoLockMinutes
                let expired = self.encryptionSessions.lockExpiredSessions(timeoutMinutes: timeoutMinutes)
                for path in expired {
                    self.lockNote(relativePath: path)
                }
            }
        }
        #if os(macOS)
        let nc = NSWorkspace.shared.notificationCenter
        let screenToken = nc.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.settings.lockEncryptedNotesOnSystemSleep else { return }
                self.lockAllEncryptedNotes()
            }
        }
        let sleepToken = nc.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.settings.lockEncryptedNotesOnSystemSleep else { return }
                self.lockAllEncryptedNotes()
            }
        }
        sleepObserverTokens = [screenToken, sleepToken]
        #elseif os(iOS)
        let nc = NotificationCenter.default
        let bgToken = nc.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.flushAllDirtySaves()
                if self.settings.lockEncryptedNotesOnSystemSleep {
                    self.lockAllEncryptedNotes()
                }
            }
        }
        let fgToken = nc.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.vaultManager.refreshTreeAndIndex(syntax: self?.settings.syntaxExtensions ?? .allEnabled)
            }
        }
        sleepObserverTokens = [bgToken, fgToken]
        #endif
    }

    // MARK: - External File Watcher & Conflict Resolution

    public func recordInternalVaultWrite(relativePath: String) {
        fileWatcher?.recordInternalWrite(relativePath: relativePath)
    }

    public func restartVaultFileWatcher() {
        fileWatcher?.stop()
        fileWatcher = nil
        guard let rootURL = vaultManager.activeVaultURL else { return }
        let watcher = VaultFileWatcher(vaultRootURL: rootURL) { [weak self] batch in
            Task { @MainActor [weak self] in
                self?.handleExternalVaultChanges(batch)
            }
        }
        watcher.start()
        fileWatcher = watcher
    }

    public func handleExternalVaultChanges(_ batch: VaultFileChangeBatch) {
        guard vaultManager.activeVaultURL != nil else { return }

        let oldLinks = Set(vaultManager.linkIndex.entriesByPath.keys)
        vaultManager.refreshTreeAndIndex(syntax: settings.syntaxExtensions)
        let newLinks = Set(vaultManager.linkIndex.entriesByPath.keys)
        let allRelevantPaths = batch.changedRelativePaths
            .union(oldLinks.symmetricDifference(newLinks))

        var pathsToInspect = batch.requiresFullTreeRefresh
            ? Set(openTabs.map(\.document.relativePath)).union(allRelevantPaths)
            : allRelevantPaths

        if let pinned = pinnedPreviewRelativePath {
            pathsToInspect.insert(pinned)
        }
        if let sec = secondaryNoteDocument?.relativePath {
            pathsToInspect.insert(sec)
        }

        var didReloadAnyVisible = false

        for idx in openTabs.indices {
            let path = openTabs[idx].document.relativePath
            guard pathsToInspect.contains(path) else { continue }

            guard let raw = vaultManager.rawFileContentAndMetadata(relativePath: path) else {
                // If an open file disappeared on disk, surface a non-destructive conflict banner.
                externalConflicts[path] = ExternalFileConflict(
                    relativePath: path,
                    detectedAt: Date(),
                    diskModifiedAt: nil,
                    isDiskDeleted: true,
                    isDiskEncrypted: openTabs[idx].document.isEncrypted,
                    diskContentHash: nil
                )
                continue
            }

            let diskHash = ExternalConflictHelper.sha256Hex(of: raw.data)
            if diskHash == openTabs[idx].lastKnownDiskHash {
                // No content change relative to what Textra loaded/saved.
                if externalConflicts[path]?.isDiskDeleted == true {
                    externalConflicts.removeValue(forKey: path)
                }
                continue
            }

            let utf8DiskText = String(data: raw.data, encoding: .utf8) ?? ""
            let isDiskEncrypted = (openTabs[idx].document.fileKind == .markdown)
                && NoteEncryptionEngine.isEncryptedMarkdown(utf8DiskText)

            if openTabs[idx].document.isDirty {
                externalConflicts[path] = ExternalFileConflict(
                    relativePath: path,
                    detectedAt: Date(),
                    diskModifiedAt: raw.modifiedAt,
                    isDiskDeleted: false,
                    isDiskEncrypted: isDiskEncrypted,
                    diskContentHash: diskHash
                )
            } else {
                if isDiskEncrypted {
                    encryptionSessions.lock(path)
                }
                if let reloaded = try? resolvedDocumentForUI(relativePath: path) {
                    openTabs[idx].document = reloaded
                    openTabs[idx].lastKnownDiskHash = diskHash
                    externalConflicts.removeValue(forKey: path)
                    didReloadAnyVisible = true
                }
            }
        }

        if let pinned = pinnedPreviewRelativePath,
           pathsToInspect.contains(pinned),
           let doc = try? resolvedDocumentForUI(relativePath: pinned),
           !isNoteLocked(document: doc) {
            pinnedPreviewText = doc.rawText
            didReloadAnyVisible = true
        }

        if let sec = secondaryNoteDocument,
           pathsToInspect.contains(sec.relativePath),
           let reloadedSec = try? resolvedDocumentForUI(relativePath: sec.relativePath) {
            secondaryNoteDocument = reloadedSec
            didReloadAnyVisible = true
        }

        if didReloadAnyVisible {
            blockSyncRevision &+= 1
            reconcileSplitPreviewForActiveDocument()
            refreshRelatedMatchesForActiveNote()
        }
        if settings.spotlightIndexingEnabled, let vaultID = vaultManager.activeVault?.id {
            for changedPath in allRelevantPaths {
                if let doc = try? vaultManager.readNote(relativePath: changedPath), doc.fileKind == .markdown {
                    upsertSpotlightForDocument(doc)
                } else {
                    #if canImport(CoreSpotlight)
                    spotlightIndexer.removeNote(vaultID: vaultID, relativePath: changedPath)
                    #endif
                }
            }
        }
    }

    public func resolveConflictReloadFromDisk(relativePath: String) {
        guard let raw = vaultManager.rawFileContentAndMetadata(relativePath: relativePath) else {
            // File no longer exists on disk — close tab cleanly if user confirms reload-after-delete.
            externalConflicts.removeValue(forKey: relativePath)
            if let tab = openTabs.first(where: { $0.document.relativePath == relativePath }) {
                closeTab(tab.id)
            }
            return
        }

        let diskHash = ExternalConflictHelper.sha256Hex(of: raw.data)
        let utf8DiskText = String(data: raw.data, encoding: .utf8) ?? ""
        let isDiskEncrypted = NoteEncryptionEngine.isEncryptedMarkdown(utf8DiskText)
        if isDiskEncrypted {
            encryptionSessions.lock(relativePath)
        }

        if let reloaded = try? resolvedDocumentForUI(relativePath: relativePath) {
            for idx in openTabs.indices where openTabs[idx].document.relativePath == relativePath {
                openTabs[idx].document = reloaded
                openTabs[idx].lastKnownDiskHash = diskHash
            }
            externalConflicts.removeValue(forKey: relativePath)
            blockSyncRevision &+= 1
            reconcileSplitPreviewForActiveDocument()
            refreshRelatedMatchesForActiveNote()
            showStatusBanner("Reloaded '\((relativePath as NSString).lastPathComponent)' from disk")
        }
    }

    public func resolveConflictKeepLocal(relativePath: String) {
        guard let idx = openTabs.firstIndex(where: { $0.document.relativePath == relativePath }) else {
            externalConflicts.removeValue(forKey: relativePath)
            return
        }

        // Preserve external disk plaintext as a File Recovery snapshot before overwriting (never for encrypted files).
        if let raw = vaultManager.rawFileContentAndMetadata(relativePath: relativePath),
           let diskText = String(data: raw.data, encoding: .utf8),
           !NoteEncryptionEngine.isEncryptedMarkdown(diskText),
           !openTabs[idx].document.isEncrypted,
           let vaultID = vaultManager.activeVault?.id {
            vaultManager.recoveryStore.captureSnapshotIfNeeded(
                vaultID: vaultID,
                relativePath: relativePath,
                content: diskText,
                force: true
            )
        }

        externalConflicts.removeValue(forKey: relativePath)
        if openTabs[idx].document.fileKind == .markdown,
           vaultManager.rawFileContentAndMetadata(relativePath: relativePath) == nil {
            // Re-create deleted file on disk with local edits.
            try? vaultManager.writeRawFile(
                relativePath: relativePath,
                content: openTabs[idx].document.rawText,
                syntax: settings.syntaxExtensions
            )
            openTabs[idx].document.isDirty = false
            openTabs[idx].document.lastSavedAt = Date()
            openTabs[idx].lastKnownDiskHash = ExternalConflictHelper.sha256Hex(ofUTF8: openTabs[idx].document.rawText)
        } else {
            saveTab(at: idx)
        }
        showStatusBanner("Kept local edits for '\((relativePath as NSString).lastPathComponent)'")
    }

    public func resolveConflictSaveCopy(relativePath: String) {
        guard let idx = openTabs.firstIndex(where: { $0.document.relativePath == relativePath }) else {
            externalConflicts.removeValue(forKey: relativePath)
            return
        }

        let localText = openTabs[idx].document.rawText
        let copyPath = ExternalConflictHelper.conflictCopyPath(for: relativePath)

        do {
            let contentToWrite: String
            if openTabs[idx].document.isEncrypted,
               let session = encryptionSessions.session(for: relativePath) {
                contentToWrite = try NoteEncryptionEngine.encryptWithDerivedKey(
                    plaintext: localText,
                    key: session.key,
                    salt: session.salt,
                    iterations: session.iterations,
                    hint: session.hint
                )
            } else {
                contentToWrite = localText
            }
            try vaultManager.writeRawFile(
                relativePath: copyPath,
                content: contentToWrite,
                syntax: settings.syntaxExtensions
            )
        } catch {
            lastErrorMessage = error.localizedDescription
            return
        }

        if vaultManager.rawFileContentAndMetadata(relativePath: relativePath) != nil {
            resolveConflictReloadFromDisk(relativePath: relativePath)
        } else {
            externalConflicts.removeValue(forKey: relativePath)
        }
        vaultManager.refreshTreeAndIndex(syntax: settings.syntaxExtensions)
        openNote(relativePath: copyPath)
        showStatusBanner("Saved conflict copy '\((copyPath as NSString).lastPathComponent)'")
    }

    // MARK: - URL Scheme (`textra://`) & AppIntents Integration

    public func copyTextraLink(for relativePath: String, heading: String? = nil) {
        let vaultName = vaultManager.activeVault?.name
        guard let url = TextraURLRouter.makeOpenURL(
            vaultName: vaultName,
            relativePath: relativePath,
            heading: heading
        ) else {
            return
        }
        TextraPasteboard.copyString(url.absoluteString)
        showStatusBanner("Copied Textra link: \(url.absoluteString)")
    }

    public func handleIncomingURL(_ url: URL) {
        switch TextraURLRouter.parse(url) {
        case .failure(let error):
            lastErrorMessage = error.localizedDescription
        case .success(let action):
            if action.isWriteAction && settings.urlSchemeRequireWriteConfirmation {
                let targetDesc: String
                let preview: String?
                switch action {
                case .newNote(let vault, let title, let folder, let content, _):
                    let folderPrefix = folder.map { "\($0)/" } ?? ""
                    let vPrefix = vault.map { "[\($0)] " } ?? ""
                    targetDesc = "\(vPrefix)\(folderPrefix)\(title).md"
                    preview = content
                case .append(let vault, let file, let content, let heading, _):
                    let vPrefix = vault.map { "[\($0)] " } ?? ""
                    let hSuffix = heading.map { " → #\($0)" } ?? ""
                    targetDesc = "\(vPrefix)\(file)\(hSuffix)"
                    preview = content
                case .daily(let vault, let appendText, let heading):
                    let vPrefix = vault.map { "[\($0)] " } ?? ""
                    let hSuffix = heading.map { " → #\($0)" } ?? ""
                    targetDesc = "\(vPrefix)Today's Daily Note\(hSuffix)"
                    preview = appendText
                case .open, .search:
                    targetDesc = url.absoluteString
                    preview = nil
                }
                pendingURLWriteRequest = PendingURLWriteRequest(
                    rawURLString: url.absoluteString,
                    action: action,
                    targetDescription: targetDesc,
                    contentPreview: preview
                )
            } else {
                executeURLAction(action)
            }
        }
    }

    public func confirmPendingURLWrite() {
        guard let req = pendingURLWriteRequest else { return }
        pendingURLWriteRequest = nil
        executeURLAction(req.action)
    }

    public func cancelPendingURLWrite() {
        pendingURLWriteRequest = nil
    }

    private func switchVaultIfRequested(_ vaultQuery: String?) throws {
        guard let vaultQuery, !vaultQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            guard vaultManager.activeVaultURL != nil else { throw TextraIntentError.noActiveVault }
            return
        }
        let cleaned = vaultQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if let active = vaultManager.activeVault,
           active.name.caseInsensitiveCompare(cleaned) == .orderedSame
            || active.id.uuidString.caseInsensitiveCompare(cleaned) == .orderedSame {
            return
        }
        if let target = vaultManager.savedVaults.first(where: {
            $0.name.caseInsensitiveCompare(cleaned) == .orderedSame
            || $0.id.uuidString.caseInsensitiveCompare(cleaned) == .orderedSame
        }) {
            switchToVault(target)
        } else {
            throw VaultError.noActiveVault
        }
    }

    public func executeURLAction(_ action: TextraURLAction) {
        do {
            switch action {
            case .open(let vault, let file, let heading, let line):
                try switchVaultIfRequested(vault)
                if let file {
                    let targetPath = try resolveVisibleNotePathForIntegration(query: file, allowEncryptedForNavigation: true)
                    let resolvedLine: Int?
                    if let line {
                        resolvedLine = line
                    } else if let heading {
                        resolvedLine = headingLine(titleOrAnchor: heading, in: targetPath)
                    } else {
                        resolvedLine = nil
                    }
                    centerMode = .editor
                    openNote(relativePath: targetPath, atLine: resolvedLine, recordHistory: true, highlightTarget: true)
                }

            case .search(let vault, let query):
                try switchVaultIfRequested(vault)
                searchQuery = query
                leftSidebarTab = .search
                if !isLeftSidebarVisible {
                    toggleLeftSidebar()
                }
                runSearch()

            case .daily(let vault, let appendText, let heading):
                try switchVaultIfRequested(vault)
                let dailyPath = try vaultManager.openOrCreateDailyNote(
                    folderName: settings.dailyNotesFolder,
                    syntax: settings.syntaxExtensions
                )
                if let appendText, !appendText.isEmpty {
                    try appendTextToUnencryptedNote(
                        relativePath: dailyPath,
                        text: appendText,
                        heading: heading,
                        ensureNewline: true
                    )
                }
                centerMode = .editor
                openNote(relativePath: dailyPath)

            case .newNote(let vault, let title, let folder, let content, let openAfterCreate):
                try switchVaultIfRequested(vault)
                _ = try createAdditiveNoteForIntegration(
                    title: title,
                    folder: folder,
                    content: content,
                    openNoteInUI: openAfterCreate
                )

            case .append(let vault, let file, let content, let heading, let ensureNewline):
                try switchVaultIfRequested(vault)
                let targetPath = try resolveVisibleNotePathForIntegration(query: file, allowEncryptedForNavigation: false)
                try appendTextToUnencryptedNote(
                    relativePath: targetPath,
                    text: content,
                    heading: heading,
                    ensureNewline: ensureNewline
                )
                centerMode = .editor
                openNote(relativePath: targetPath)
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func resolveVisibleNotePathForIntegration(
        query: String,
        allowEncryptedForNavigation: Bool = false
    ) throws -> String {
        guard vaultManager.activeVaultURL != nil else { throw TextraIntentError.noActiveVault }
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw TextraIntentError.invalidPath(query) }
        guard let sanitized = TextraURLRouter.sanitizeRelativePath(cleaned) else {
            throw TextraIntentError.invalidPath(query)
        }

        let vaultID = vaultManager.activeVault?.id.uuidString
        let candidate: String?
        if let entry = vaultManager.linkIndex.entriesByPath[sanitized] {
            candidate = entry.relativePath
        } else if !sanitized.lowercased().hasSuffix(".md"),
                  let mdEntry = vaultManager.linkIndex.entriesByPath["\(sanitized).md"] {
            candidate = mdEntry.relativePath
        } else if let byTitle = vaultManager.linkIndex.resolveWikilink(sanitized) {
            candidate = byTitle
        } else {
            candidate = nil
        }

        guard let resolvedPath = candidate,
              VaultVisibilityMatcher.isRelativePathVisible(
                  resolvedPath,
                  vaultID: vaultID,
                  config: vaultManager.visibilityConfig
              ) else {
            throw TextraIntentError.noteNotFound(query)
        }

        let isEncrypted = vaultManager.linkIndex.entriesByPath[resolvedPath]?.isEncrypted == true
            || (try? vaultManager.readNote(relativePath: resolvedPath).isEncrypted) == true
        if isEncrypted && !allowEncryptedForNavigation {
            throw TextraIntentError.encryptedNoteBlocked(resolvedPath)
        }
        return resolvedPath
    }

    @discardableResult
    public func createAdditiveNoteForIntegration(
        title: String,
        folder: String?,
        content: String?,
        openNoteInUI: Bool
    ) throws -> String {
        let vaultID = vaultManager.activeVault?.id.uuidString
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        let effectiveTitle = cleanTitle.isEmpty ? "Untitled" : cleanTitle

        let candidatePath = (folder?.isEmpty == false)
            ? "\(folder!)/\(effectiveTitle).md"
            : "\(effectiveTitle).md"
        guard VaultVisibilityMatcher.isRelativePathVisible(
            candidatePath,
            vaultID: vaultID,
            config: vaultManager.visibilityConfig
        ) else {
            throw TextraIntentError.invalidPath(candidatePath)
        }

        // Additive-only collision avoidance: append counter instead of overwriting existing note.
        let existingPaths = Set(vaultManager.allRelativeFilePaths().map { $0.lowercased() })
        var uniqueTitle = effectiveTitle
        var counter = 2
        while existingPaths.contains(
            ((folder?.isEmpty == false) ? "\(folder!)/\(uniqueTitle).md" : "\(uniqueTitle).md").lowercased()
        ) {
            uniqueTitle = "\(effectiveTitle) \(counter)"
            counter += 1
        }

        let body = content ?? "# \(uniqueTitle)\n\n"
        let createdPath = try vaultManager.createNote(
            named: uniqueTitle,
            inFolder: folder,
            initialContent: body,
            syntax: settings.syntaxExtensions
        )
        if let doc = try? vaultManager.readNote(relativePath: createdPath) {
            upsertSpotlightForDocument(doc)
        }
        if openNoteInUI {
            centerMode = .editor
            openNote(relativePath: createdPath)
        }
        return createdPath
    }

    public func appendTextToUnencryptedNote(
        relativePath: String,
        text: String,
        heading: String?,
        ensureNewline: Bool
    ) throws {
        let vaultID = vaultManager.activeVault?.id.uuidString
        guard VaultVisibilityMatcher.isRelativePathVisible(
            relativePath,
            vaultID: vaultID,
            config: vaultManager.visibilityConfig
        ) else {
            throw TextraIntentError.noteNotFound(relativePath)
        }

        let doc = try vaultManager.readNote(relativePath: relativePath)
        if doc.isEncrypted {
            throw TextraIntentError.encryptedNoteBlocked(relativePath)
        }

        let baseText: String
        if let openTab = openTabs.first(where: { $0.document.relativePath == relativePath }) {
            baseText = openTab.document.rawText
        } else {
            baseText = doc.rawText
        }

        let updated: String
        if let heading, !heading.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated = insertTextUnderHeading(text, headingQuery: heading, in: baseText, ensureNewline: ensureNewline)
        } else {
            if baseText.isEmpty {
                updated = text
            } else if ensureNewline && !baseText.hasSuffix("\n") {
                updated = baseText + "\n" + text
            } else {
                updated = baseText + text
            }
        }

        try vaultManager.writeNote(relativePath: relativePath, content: updated, syntax: settings.syntaxExtensions)
        if let reloadedDoc = try? vaultManager.readNote(relativePath: relativePath) {
            upsertSpotlightForDocument(reloadedDoc)
        }
        if let vaultID = vaultManager.activeVault?.id {
            vaultManager.recoveryStore.captureSnapshotIfNeeded(
                vaultID: vaultID,
                relativePath: relativePath,
                content: updated,
                force: false
            )
        }
        let newHash = ExternalConflictHelper.sha256Hex(ofUTF8: updated)
        for idx in openTabs.indices where openTabs[idx].document.relativePath == relativePath {
            openTabs[idx].document.rawText = updated
            openTabs[idx].document.isDirty = false
            openTabs[idx].document.lastSavedAt = Date()
            openTabs[idx].lastKnownDiskHash = newHash
        }
        externalConflicts.removeValue(forKey: relativePath)
        blockSyncRevision &+= 1
    }

    public func toggleMatchingTaskForIntegration(relativePath: String, matching taskQuery: String) throws -> String {
        let doc = try vaultManager.readNote(relativePath: relativePath)
        if doc.isEncrypted {
            throw TextraIntentError.encryptedNoteBlocked(relativePath)
        }
        guard let entry = vaultManager.linkIndex.entriesByPath[relativePath] else {
            throw TextraIntentError.noteNotFound(relativePath)
        }
        let tasks = TasksEngine.extractTasks(from: entry)
        let needle = taskQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = tasks.first(where: {
            $0.cleanText.localizedCaseInsensitiveContains(needle)
        }) else {
            throw TextraIntentError.taskNotFound
        }

        let currentText = openTabs.first(where: { $0.document.relativePath == relativePath })?.document.rawText ?? doc.rawText
        let updated = TasksEngine.toggleTask(target, in: currentText)
        try vaultManager.writeNote(relativePath: relativePath, content: updated, syntax: settings.syntaxExtensions)
        if let reloadedDoc = try? vaultManager.readNote(relativePath: relativePath) {
            upsertSpotlightForDocument(reloadedDoc)
        }

        let newHash = ExternalConflictHelper.sha256Hex(ofUTF8: updated)
        for idx in openTabs.indices where openTabs[idx].document.relativePath == relativePath {
            openTabs[idx].document.rawText = updated
            openTabs[idx].document.isDirty = false
            openTabs[idx].document.lastSavedAt = Date()
            openTabs[idx].lastKnownDiskHash = newHash
        }
        blockSyncRevision &+= 1
        return target.isCompleted ? "Unchecked: \(target.cleanText)" : "Checked: \(target.cleanText)"
    }

    private func insertTextUnderHeading(
        _ insertion: String,
        headingQuery: String,
        in markdown: String,
        ensureNewline: Bool
    ) -> String {
        let parsed = MarkdownParser.parse(markdown, syntax: settings.syntaxExtensions)
        let needle = headingQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let matchedHeading = parsed.headings.first(where: {
            $0.title.localizedCaseInsensitiveCompare(needle) == .orderedSame
        }) ?? parsed.headings.first(where: {
            $0.title.localizedCaseInsensitiveContains(needle)
        }) else {
            let prefix = (ensureNewline && !markdown.isEmpty && !markdown.hasSuffix("\n")) ? "\n" : ""
            return "\(markdown)\(prefix)\n## \(needle)\n\(insertion)"
        }

        let nextPeerLine = parsed.headings.first(where: {
            $0.lineNumber > matchedHeading.lineNumber && $0.level <= matchedHeading.level
        })?.lineNumber

        var lines = markdown.components(separatedBy: "\n")
        let insertIndex: Int
        if let nextPeerLine {
            var idx = max(matchedHeading.lineNumber, nextPeerLine - 1)
            while idx > matchedHeading.lineNumber && lines[idx - 1].trimmingCharacters(in: .whitespaces).isEmpty {
                idx -= 1
            }
            insertIndex = min(idx, lines.count)
        } else {
            insertIndex = lines.count
        }
        lines.insert(insertion, at: insertIndex)
        return lines.joined(separator: "\n")
    }

    // MARK: - macOS Spotlight (`CoreSpotlight`)

    public func reindexActiveVaultSpotlight() {
        #if canImport(CoreSpotlight)
        spotlightIndexTask?.cancel()
        guard settings.spotlightIndexingEnabled else {
            spotlightIndexer.clearAll()
            return
        }
        guard let vaultID = vaultManager.activeVault?.id,
              let rootURL = vaultManager.activeVaultURL else {
            return
        }
        let visibilityConfig = vaultManager.visibilityConfig
        let candidateSnapshots: [(relativePath: String, title: String, tags: [String], isEncrypted: Bool)] =
            vaultManager.linkIndex.entriesByPath.values.map {
                ($0.relativePath, $0.title, $0.tags, $0.isEncrypted)
            }
        let indexer = spotlightIndexer

        spotlightIndexTask = Task.detached(priority: .utility) {
            var descriptors: [SpotlightNoteDescriptor] = []
            descriptors.reserveCapacity(candidateSnapshots.count)
            let fm = FileManager.default

            for item in candidateSnapshots {
                if Task.isCancelled { return }
                guard !item.isEncrypted else { continue }
                let fileURL = rootURL.appendingPathComponent(item.relativePath)
                guard let rawText = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
                let attrs = try? fm.attributesOfItem(atPath: fileURL.path)
                let modDate = attrs?[.modificationDate] as? Date
                if let descriptor = SpotlightDescriptorBuilder.build(
                    vaultID: vaultID,
                    relativePath: item.relativePath,
                    title: item.title,
                    rawText: rawText,
                    tags: item.tags,
                    isEncrypted: false,
                    modifiedAt: modDate,
                    visibilityConfig: visibilityConfig
                ) {
                    descriptors.append(descriptor)
                }
            }

            if Task.isCancelled { return }
            indexer.indexVault(vaultID: vaultID, descriptors: descriptors)
        }
        #endif
    }

    public func clearSpotlightIndex() {
        #if canImport(CoreSpotlight)
        spotlightIndexTask?.cancel()
        spotlightIndexer.clearAll()
        showStatusBanner("Cleared Spotlight index for Textra")
        #endif
    }

    private func upsertSpotlightForDocument(_ doc: NoteDocument) {
        #if canImport(CoreSpotlight)
        guard settings.spotlightIndexingEnabled,
              let vaultID = vaultManager.activeVault?.id else {
            return
        }
        let tags = vaultManager.linkIndex.entriesByPath[doc.relativePath]?.tags ?? []
        if let descriptor = SpotlightDescriptorBuilder.build(
            vaultID: vaultID,
            relativePath: doc.relativePath,
            title: doc.title,
            rawText: doc.rawText,
            tags: tags,
            isEncrypted: doc.isEncrypted,
            modifiedAt: doc.lastSavedAt,
            visibilityConfig: vaultManager.visibilityConfig
        ) {
            spotlightIndexer.upsert(descriptor)
        } else {
            spotlightIndexer.removeNote(vaultID: vaultID, relativePath: doc.relativePath)
        }
        #endif
    }

    public func handleSpotlightUserActivity(_ userActivity: NSUserActivity) {
        #if canImport(CoreSpotlight)
        guard let identifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let target = SpotlightIdentifierCodec.decode(identifier) else {
            return
        }
        if vaultManager.activeVault?.id != target.vaultID,
           let savedVault = vaultManager.savedVaults.first(where: { $0.id == target.vaultID }) {
            switchToVault(savedVault)
        }
        let vaultID = vaultManager.activeVault?.id.uuidString
        guard VaultVisibilityMatcher.isRelativePathVisible(
            target.relativePath,
            vaultID: vaultID,
            config: vaultManager.visibilityConfig
        ) else {
            return
        }
        centerMode = .editor
        openNote(relativePath: target.relativePath, recordHistory: true, highlightTarget: true)
        #endif
    }
}

#if os(macOS)
private final class LiveWorkspaceMCPAdapter: MCPWorkspaceAdapter, @unchecked Sendable {
    private weak var workspace: WorkspaceState?
    private let fetcher = MCPSafeWebFetcher()

    init(workspace: WorkspaceState) {
        self.workspace = workspace
    }

    var appSettings: AppSettings {
        workspace!.settings
    }

    var vaultManager: VaultManager {
        workspace!.vaultManager
    }

    var ocrIndex: VaultOCRIndex {
        workspace!.ocrIndex
    }

    var spacedRepetitionStore: SpacedRepetitionStore {
        workspace!.spacedRepetitionStore
    }

    func activeEditorSnapshot() -> (relativePath: String, fileKind: VaultFileKind, content: String, isDirty: Bool)? {
        workspace?.activeEditorSnapshotForMCP()
    }

    func openFileInEditor(relativePath: String, lineNumber: Int?) -> Bool {
        guard let workspace else { return false }
        workspace.openNote(
            relativePath: relativePath,
            atLine: lineNumber,
            recordHistory: true,
            highlightTarget: lineNumber != nil
        )
        return true
    }

    func trashVaultItem(relativePath: String) throws {
        guard let workspace else { throw VaultError.noActiveVault }
        try workspace.vaultManager.deleteNode(
            relativePath: relativePath,
            syntax: workspace.settings.syntaxExtensions
        )
    }

    func flushDirtyBufferIfNeeded(relativePath: String) {
        workspace?.flushDirtyBufferBeforeAIEdit(relativePath: relativePath)
    }

    func didMutateVaultFile(relativePath: String, newRelativePath: String?, deleted: Bool) {
        workspace?.didApplyMCPMutation(relativePath: relativePath, newRelativePath: newRelativePath, deleted: deleted)
    }

    func storedSemanticEmbeddings() -> [StoredNoteEmbedding] {
        guard let ws = workspace else { return [] }
        var existing = Dictionary(
            ws.vaultManager.linkIndex.fetchAllEmbeddings().map { ($0.relativePath, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let preferContextual = ws.settings.semanticSearchSettings.preferContextualEmbeddings
        for (path, entry) in ws.vaultManager.linkIndex.entriesByPath where existing[path] == nil {
            let rawText = ws.vaultManager.linkIndex.rawText(for: path) ?? ""
            let computed = SemanticRelatedEngine.computeEmbedding(
                relativePath: path,
                title: entry.title,
                rawText: rawText,
                tags: entry.tags,
                preferContextual: preferContextual
            )
            ws.vaultManager.linkIndex.upsertEmbedding(computed)
            existing[path] = computed
        }
        return Array(existing.values)
    }

    func fetchPublicURL(_ url: URL, maxBytes: Int) async throws -> (Data, URL) {
        try await fetcher.fetchData(from: url, maxBytes: maxBytes)
    }

    func recordActivity(_ entry: MCPActivityEntry) {
        workspace?.recordMCPActivity(entry)
    }

    func listConnectedSources() -> [MCPSourceSummary] {
        workspace?.listConnectedSourcesForMCP() ?? []
    }

    func switchActiveSource(idOrName: String) throws -> MCPSourceSummary {
        guard let workspace else { throw VaultError.noActiveVault }
        return try workspace.switchActiveSourceForMCP(idOrName: idOrName)
    }

    func currentUIState() -> MCPWorkspaceUIState {
        workspace?.currentUIStateForMCP() ?? MCPWorkspaceUIState()
    }

    func applyUIControl(_ update: MCPWorkspaceUIUpdate) throws -> MCPWorkspaceUIState {
        guard let workspace else { throw VaultError.noActiveVault }
        return try workspace.applyUIControlForMCP(update)
    }

    func requestUserApproval(_ request: MCPApprovalRequest) async -> MCPApprovalDecision {
        guard let workspace else {
            return .deny(reason: "Textra workspace is unavailable.")
        }
        return await workspace.enqueueMCPApproval(request)
    }

    func unlockedEncryptedNoteSession(for relativePath: String) -> UnlockedNoteSession? {
        workspace?.encryptionSessions.session(for: relativePath)
    }
}
#endif
