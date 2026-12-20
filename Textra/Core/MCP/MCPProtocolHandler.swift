//
//  MCPProtocolHandler.swift
//  Textra
//
//  JSON-RPC 2.0 & Streamable HTTP MCP 2025-03-26 request router and tool executor
//  connecting Textra's Vault, Search, RAG, Tasks, Dataview, Block Sync, Periodic Notes,
//  Templater, Canvas, Sketch, Flashcards, Web Clipper, and AI Recovery systems.
//

import Foundation

/// Bridge between platform-independent `MCPProtocolHandler` and either a headless Core adapter
/// (used in unit tests) or live `WorkspaceState` (used in the running macOS app).
public protocol MCPWorkspaceAdapter: AnyObject, Sendable {
    var appSettings: AppSettings { get }
    var vaultManager: VaultManager { get }
    var ocrIndex: VaultOCRIndex { get }
    var spacedRepetitionStore: SpacedRepetitionStore { get }

    /// Snapshot of the currently active editor tab, including unsaved buffer edits.
    func activeEditorSnapshot() -> (relativePath: String, fileKind: VaultFileKind, content: String, isDirty: Bool)?

    /// Opens `relativePath` in the active workspace editor, optionally scrolling to 1-based `lineNumber`.
    func openFileInEditor(relativePath: String, lineNumber: Int?) -> Bool

    /// Moves `relativePath` to Trash (or removes in headless test runner when sandbox Trash is unavailable).
    func trashVaultItem(relativePath: String) throws

    /// Flushes any unsaved user buffer for `relativePath` to disk with a `.user` recovery snapshot before AI mutates it.
    func flushDirtyBufferIfNeeded(relativePath: String)

    /// Notifies the live workspace UI to reload open tabs / splits / sync embeds after MCP mutates or moves a file.
    func didMutateVaultFile(relativePath: String, newRelativePath: String?, deleted: Bool)

    /// Returns stored embeddings in the active vault's index, computing any missing ones if desired.
    func storedSemanticEmbeddings() -> [StoredNoteEmbedding]

    /// Fetches a public URL safely with SSRF & redirect validation.
    func fetchPublicURL(_ url: URL, maxBytes: Int) async throws -> (Data, URL)

    /// Appends an entry to the visible MCP Activity Log.
    func recordActivity(_ entry: MCPActivityEntry)

    /// Lists all connected Textra Sources (already-authorized vaults).
    func listConnectedSources() -> [MCPSourceSummary]

    /// Switches the active Source to an already-connected Source matching `idOrName`.
    func switchActiveSource(idOrName: String) throws -> MCPSourceSummary

    /// Returns a snapshot of Textra's live UI layout and editor modes.
    func currentUIState() -> MCPWorkspaceUIState

    /// Applies UI control updates to Textra's workspace and returns the resulting UI state.
    func applyUIControl(_ update: MCPWorkspaceUIUpdate) throws -> MCPWorkspaceUIState

    /// Requests interactive confirmation (and optional password unlock) from the user before accessing a guarded or encrypted item.
    func requestUserApproval(_ request: MCPApprovalRequest) async -> MCPApprovalDecision

    /// Returns an active in-memory unlock session for `relativePath` if already unlocked in Textra's workspace.
    func unlockedEncryptedNoteSession(for relativePath: String) -> UnlockedNoteSession?
}

/// Headless Core-only adapter suitable for standalone tests and background execution.
public final class CoreMCPVaultAdapter: MCPWorkspaceAdapter, @unchecked Sendable {
    public let appSettings: AppSettings
    public let vaultManager: VaultManager
    public let ocrIndex: VaultOCRIndex
    public let spacedRepetitionStore: SpacedRepetitionStore
    public var activityLog: [MCPActivityEntry] = []
    public var openedPaths: [(relativePath: String, lineNumber: Int?)] = []
    public var removeDirectlyInTests: Bool = false
    public var activeSnapshotOverride: (relativePath: String, fileKind: VaultFileKind, content: String, isDirty: Bool)?
    public var flushHandler: ((String) -> Void)?
    public var customFetcher: ((URL, Int) async throws -> (Data, URL))?
    public var mockUIState = MCPWorkspaceUIState()
    public var approvalHandler: (@Sendable (MCPApprovalRequest) async -> MCPApprovalDecision)?
    public var unlockedSessions: [String: UnlockedNoteSession] = [:]

    private let safeFetcher = MCPSafeWebFetcher()

    public init(
        appSettings: AppSettings,
        vaultManager: VaultManager,
        ocrIndex: VaultOCRIndex = VaultOCRIndex(),
        spacedRepetitionStore: SpacedRepetitionStore? = nil
    ) {
        self.appSettings = appSettings
        self.vaultManager = vaultManager
        self.ocrIndex = ocrIndex
        if let spacedRepetitionStore {
            self.spacedRepetitionStore = spacedRepetitionStore
        } else {
            let tempSRS = FileManager.default.temporaryDirectory
                .appendingPathComponent("textra-mcp-srs-\(UUID().uuidString).json")
            self.spacedRepetitionStore = SpacedRepetitionStore(storageURL: tempSRS)
        }
    }

    public func activeEditorSnapshot() -> (relativePath: String, fileKind: VaultFileKind, content: String, isDirty: Bool)? {
        activeSnapshotOverride
    }

    public func openFileInEditor(relativePath: String, lineNumber: Int?) -> Bool {
        openedPaths.append((relativePath: relativePath, lineNumber: lineNumber))
        return true
    }

    public func trashVaultItem(relativePath: String) throws {
        if removeDirectlyInTests, let rootURL = vaultManager.activeVaultURL {
            let targetURL = rootURL.appendingPathComponent(relativePath)
            try FileManager.default.removeItem(at: targetURL)
            vaultManager.refreshTreeAndIndex(syntax: appSettings.syntaxExtensions)
        } else {
            try vaultManager.deleteNode(relativePath: relativePath, syntax: appSettings.syntaxExtensions)
        }
    }

    public func flushDirtyBufferIfNeeded(relativePath: String) {
        flushHandler?(relativePath)
    }

    public func didMutateVaultFile(relativePath: String, newRelativePath: String?, deleted: Bool) {
        // No UI tabs attached in headless core mode.
    }

    public func storedSemanticEmbeddings() -> [StoredNoteEmbedding] {
        var existing = Dictionary(
            vaultManager.linkIndex.fetchAllEmbeddings().map { ($0.relativePath, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let semanticSettings = appSettings.semanticSearchSettings
        for (path, entry) in vaultManager.linkIndex.entriesByPath where existing[path] == nil {
            let body = vaultManager.linkIndex.rawText(for: path) ?? ""
            let computed = SemanticRelatedEngine.computeEmbedding(
                relativePath: path,
                title: entry.title,
                rawText: body,
                tags: entry.tags,
                preferContextual: semanticSettings.preferContextualEmbeddings
            )
            vaultManager.linkIndex.upsertEmbedding(computed)
            existing[path] = computed
        }
        return Array(existing.values)
    }

    public func fetchPublicURL(_ url: URL, maxBytes: Int) async throws -> (Data, URL) {
        if let customFetcher {
            return try await customFetcher(url, maxBytes)
        }
        return try await safeFetcher.fetchData(from: url, maxBytes: maxBytes)
    }

    public func recordActivity(_ entry: MCPActivityEntry) {
        activityLog.insert(entry, at: 0)
        if activityLog.count > 100 {
            activityLog.removeLast(activityLog.count - 100)
        }
    }

    public func listConnectedSources() -> [MCPSourceSummary] {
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

    public func switchActiveSource(idOrName: String) throws -> MCPSourceSummary {
        let query = idOrName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            throw VaultError.noActiveVault
        }
        guard let target = vaultManager.savedVaults.first(where: {
            $0.id.uuidString.caseInsensitiveCompare(query) == .orderedSame
                || $0.name.caseInsensitiveCompare(query) == .orderedSame
        }) else {
            throw NSError(
                domain: "TextraMCP",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Connected Source '\(query)' was not found."]
            )
        }
        if vaultManager.activeVault?.id != target.id {
            try vaultManager.openSavedVault(target, syntax: appSettings.syntaxExtensions)
        }
        mockUIState.activeSourceName = target.name
        mockUIState.activeSourceID = target.id.uuidString
        return MCPSourceSummary(id: target.id.uuidString, name: target.name, isActive: true)
    }

    public func currentUIState() -> MCPWorkspaceUIState {
        var state = mockUIState
        state.activeSourceName = vaultManager.activeVault?.name
        state.activeSourceID = vaultManager.activeVault?.id.uuidString
        return state
    }

    public func applyUIControl(_ update: MCPWorkspaceUIUpdate) throws -> MCPWorkspaceUIState {
        if let path = update.openNotePath {
            _ = openFileInEditor(relativePath: path, lineNumber: update.lineNumber)
            mockUIState.activeNotePath = path
            if !mockUIState.openTabs.contains(path) {
                mockUIState.openTabs.append(path)
            }
            mockUIState.centerMode = "editor"
        }
        if let mode = update.editorMode {
            mockUIState.editorMode = mode.rawValue
        }
        if let sub = update.standardSubMode {
            mockUIState.editorMode = EditorMode.standard.rawValue
            mockUIState.standardSubMode = sub.rawValue
        }
        if let center = update.centerMode {
            mockUIState.centerMode = center
            mockUIState.basesFolder = center == "bases" ? update.basesFolder : nil
        }
        if let leftVis = update.isLeftSidebarVisible {
            mockUIState.isLeftSidebarVisible = leftVis
        }
        if let leftTab = update.leftSidebarTab {
            mockUIState.leftSidebarTab = leftTab
        }
        if let rightVis = update.isRightSidebarVisible {
            mockUIState.isRightSidebarVisible = rightVis
        }
        if let rightTab = update.rightSidebarTab {
            mockUIState.rightSidebarTab = rightTab
        }
        if let split = update.splitMode {
            mockUIState.splitMode = split
            mockUIState.secondaryNotePath = split == "secondaryNote" ? update.secondaryNotePath : nil
        }
        if let orientation = update.splitOrientation {
            mockUIState.splitOrientation = orientation
        }
        return currentUIState()
    }

    public func requestUserApproval(_ request: MCPApprovalRequest) async -> MCPApprovalDecision {
        if let approvalHandler {
            return await approvalHandler(request)
        }
        return .deny(reason: "Interactive user approval is unavailable in headless mode.")
    }

    public func unlockedEncryptedNoteSession(for relativePath: String) -> UnlockedNoteSession? {
        unlockedSessions[relativePath]
    }
}

/// Result returned by `MCPProtocolHandler.handleHTTPBody(_:)`.
public nonisolated enum MCPDispatchOutcome: Equatable, Sendable {
    case jsonResponse(statusCode: Int, data: Data)
    case acceptedNotification
}

/// Stateless JSON-RPC 2.0 & MCP 2025-03-26 protocol router.
public final class MCPProtocolHandler: @unchecked Sendable {
    public static let supportedProtocolVersions = ["2025-03-26", "2024-11-05"]
    private static let maxDataviewQueryLength = 4000

    private enum ToolError: LocalizedError {
        case invalidParams(String)
        case permissionDenied(String)
        case executionFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidParams(let msg): return msg
            case .permissionDenied(let msg): return msg
            case .executionFailed(let msg): return msg
            }
        }
    }

    public let adapter: MCPWorkspaceAdapter
    private var canvasTempIDMaps: [String: [String: String]] = [:]

    public init(adapter: MCPWorkspaceAdapter) {
        self.adapter = adapter
    }

    public func handleHTTPBody(_ body: Data) async -> MCPDispatchOutcome {
        guard !body.isEmpty else {
            return encodeError(id: .null, code: -32700, message: "Empty JSON-RPC payload.", httpStatus: 400)
        }

        let decoder = JSONDecoder()
        let request: MCPJSONRPCRequest
        do {
            request = try decoder.decode(MCPJSONRPCRequest.self, from: body)
        } catch {
            return encodeError(id: .null, code: -32700, message: "Parse error: \(error.localizedDescription)", httpStatus: 400)
        }

        guard request.jsonrpc == "2.0" else {
            return encodeError(id: request.id ?? .null, code: -32600, message: "Invalid JSON-RPC version (expected '2.0').", httpStatus: 400)
        }

        let started = Date()

        // JSON-RPC notifications (no `id`) return 202 Accepted cleanly per Streamable HTTP spec.
        if request.id == nil {
            if request.method == "notifications/initialized" || request.method == "notifications/cancelled" {
                return .acceptedNotification
            }
            return .acceptedNotification
        }

        let rpcID = request.id ?? .null
        let params = request.params ?? [:]

        switch request.method {
        case "initialize":
            let requestedVersion = params["protocolVersion"]?.stringValue
            let negotiatedVersion = (requestedVersion != nil && Self.supportedProtocolVersions.contains(requestedVersion!))
                ? requestedVersion!
                : Self.supportedProtocolVersions[0]
            let result: MCPJSONValue = .object([
                "protocolVersion": .string(negotiatedVersion),
                "capabilities": .object([
                    "tools": .object(["listChanged": .bool(false)]),
                    "resources": .object(["subscribe": .bool(false), "listChanged": .bool(false)]),
                    "prompts": .object(["listChanged": .bool(false)])
                ]),
                "serverInfo": .object([
                    "name": .string("Textra"),
                    "version": .string("1.0")
                ]),
                "instructions": .string("Textra local knowledge base MCP bridge. Paths are vault-relative; hidden vault rules are enforced.")
            ])
            adapter.recordActivity(MCPActivityEntry(
                method: "initialize",
                summary: "Client connected (protocol \(negotiatedVersion))",
                status: .ok,
                durationMs: elapsedMs(since: started)
            ))
            return encodeResult(id: rpcID, result: result)

        case "ping":
            return encodeResult(id: rpcID, result: .object([:]))

        case "tools/list":
            let mcpSettings = adapter.appSettings.mcpBridgeSettings
            let webClipperEnabled = adapter.appSettings.isPluginEnabled(.webClipper)
            let tools = MCPToolCatalog.visibleTools(for: mcpSettings, webClipperPluginEnabled: webClipperEnabled)
            let result: MCPJSONValue = .object([
                "tools": .array(tools.map { $0.toMCPWireObject() })
            ])
            adapter.recordActivity(MCPActivityEntry(
                method: "tools/list",
                summary: "Listed \(tools.count) permitted tools",
                status: .ok,
                durationMs: elapsedMs(since: started)
            ))
            return encodeResult(id: rpcID, result: result)

        case "resources/list":
            let resources = listVisibleResources()
            let result: MCPJSONValue = .object([
                "resources": .array(resources.map { $0.toMCPWireObject() })
            ])
            adapter.recordActivity(MCPActivityEntry(
                method: "resources/list",
                summary: "Listed \(resources.count) resources",
                status: .ok,
                durationMs: elapsedMs(since: started)
            ))
            return encodeResult(id: rpcID, result: result)

        case "resources/read":
            guard let uri = params["uri"]?.stringValue else {
                return encodeError(id: rpcID, code: -32602, message: "Missing required 'uri' parameter.", httpStatus: 200)
            }
            do {
                let resourcePayload = try await readResource(uri: uri)
                adapter.recordActivity(MCPActivityEntry(
                    method: "resources/read",
                    targetPath: uri,
                    summary: "Read resource",
                    status: .ok,
                    durationMs: elapsedMs(since: started)
                ))
                return encodeResult(id: rpcID, result: resourcePayload)
            } catch {
                let status: MCPActivityStatus = (error as? ToolError).map {
                    if case .permissionDenied = $0 { return .denied }
                    return .error
                } ?? .error
                adapter.recordActivity(MCPActivityEntry(
                    method: "resources/read",
                    targetPath: uri,
                    summary: error.localizedDescription,
                    status: status,
                    durationMs: elapsedMs(since: started)
                ))
                return encodeError(id: rpcID, code: -32001, message: error.localizedDescription, httpStatus: 200)
            }

        case "prompts/list":
            let promptsList = listAvailablePrompts()
            adapter.recordActivity(MCPActivityEntry(
                method: "prompts/list",
                summary: "Listed \(promptsList.count) prompts",
                status: .ok,
                durationMs: elapsedMs(since: started)
            ))
            return encodeResult(id: rpcID, result: .object(["prompts": .array(promptsList)]))

        case "prompts/get":
            guard let promptName = params["name"]?.stringValue, !promptName.isEmpty else {
                return encodeError(id: rpcID, code: -32602, message: "Missing required 'name' parameter.", httpStatus: 200)
            }
            let promptArgs = params["arguments"]?.objectValue ?? [:]
            do {
                let promptPayload = try resolvePrompt(named: promptName, arguments: promptArgs)
                adapter.recordActivity(MCPActivityEntry(
                    method: "prompts/get",
                    targetPath: promptName,
                    summary: "Resolved prompt",
                    status: .ok,
                    durationMs: elapsedMs(since: started)
                ))
                return encodeResult(id: rpcID, result: promptPayload)
            } catch {
                adapter.recordActivity(MCPActivityEntry(
                    method: "prompts/get",
                    targetPath: promptName,
                    summary: error.localizedDescription,
                    status: .error,
                    durationMs: elapsedMs(since: started)
                ))
                return encodeError(id: rpcID, code: -32602, message: error.localizedDescription, httpStatus: 200)
            }

        case "tools/call":
            guard let toolName = params["name"]?.stringValue, !toolName.isEmpty else {
                return encodeError(id: rpcID, code: -32602, message: "Missing required tool 'name'.", httpStatus: 200)
            }
            let arguments = params["arguments"]?.objectValue ?? [:]
            let targetHint = arguments["relative_path"]?.stringValue
                ?? arguments["url"]?.stringValue
                ?? arguments["title"]?.stringValue
                ?? arguments["query"]?.stringValue

            guard let def = MCPToolCatalog.tool(named: toolName) else {
                adapter.recordActivity(MCPActivityEntry(
                    method: "tools/call",
                    toolName: toolName,
                    targetPath: targetHint,
                    summary: "Unknown tool '\(toolName)'",
                    status: .error,
                    durationMs: elapsedMs(since: started)
                ))
                return encodeError(id: rpcID, code: -32601, message: "Unknown MCP tool '\(toolName)'.", httpStatus: 200)
            }

            let mcpSettings = adapter.appSettings.mcpBridgeSettings
            let webClipperEnabled = adapter.appSettings.isPluginEnabled(.webClipper)
            if let denial = MCPToolCatalog.isToolPermitted(def, settings: mcpSettings, webClipperPluginEnabled: webClipperEnabled) {
                adapter.recordActivity(MCPActivityEntry(
                    method: "tools/call",
                    toolName: toolName,
                    targetPath: targetHint,
                    summary: denial,
                    status: .denied,
                    durationMs: elapsedMs(since: started)
                ))
                return encodeToolResult(id: rpcID, text: denial, isError: true)
            }

            do {
                let payload = try await executeTool(name: toolName, args: arguments)
                adapter.recordActivity(MCPActivityEntry(
                    method: "tools/call",
                    toolName: toolName,
                    targetPath: targetHint,
                    summary: "Completed",
                    status: .ok,
                    durationMs: elapsedMs(since: started)
                ))
                return encodeToolResult(id: rpcID, text: payload.prettyJSONString(), isError: false)
            } catch let err as ToolError {
                let logStatus: MCPActivityStatus
                if case .permissionDenied = err {
                    logStatus = .denied
                } else {
                    logStatus = .error
                }
                adapter.recordActivity(MCPActivityEntry(
                    method: "tools/call",
                    toolName: toolName,
                    targetPath: targetHint,
                    summary: err.localizedDescription,
                    status: logStatus,
                    durationMs: elapsedMs(since: started)
                ))
                return encodeToolResult(id: rpcID, text: err.localizedDescription, isError: true)
            } catch {
                adapter.recordActivity(MCPActivityEntry(
                    method: "tools/call",
                    toolName: toolName,
                    targetPath: targetHint,
                    summary: error.localizedDescription,
                    status: .error,
                    durationMs: elapsedMs(since: started)
                ))
                return encodeToolResult(id: rpcID, text: error.localizedDescription, isError: true)
            }

        default:
            return encodeError(id: rpcID, code: -32601, message: "Method not found: '\(request.method)'.", httpStatus: 200)
        }
    }

    // MARK: - Path Validation & AI Recovery Helpers

    private func isActiveVaultHidden() -> Bool {
        adapter.appSettings.mcpBridgeSettings.isVaultHidden(id: adapter.vaultManager.activeVault?.id)
    }

    private func requireActiveVault() throws -> (rootURL: URL, vaultID: UUID, descriptor: VaultDescriptor) {
        guard let rootURL = adapter.vaultManager.activeVaultURL,
              let descriptor = adapter.vaultManager.activeVault else {
            throw ToolError.executionFailed("No active vault is currently open in Textra.")
        }
        if adapter.appSettings.mcpBridgeSettings.isVaultHidden(id: descriptor.id) {
            throw ToolError.permissionDenied("Active vault is hidden from MCP.")
        }
        return (rootURL, descriptor.id, descriptor)
    }

    private func validatePath(
        _ rawPath: String,
        isWrite: Bool,
        allowFolderTarget: Bool = false
    ) throws -> String {
        try validatePath(
            rawPath,
            access: isWrite ? .write : .readContent,
            allowFolderTarget: allowFolderTarget
        )
    }

    private func validatePath(
        _ rawPath: String,
        access: MCPPathAccessMode,
        allowFolderTarget: Bool = false
    ) throws -> String {
        let vault = try requireActiveVault()
        let result = MCPPathGuard.validateRelativePath(
            rawPath,
            access: access,
            allowFolderTarget: allowFolderTarget,
            vaultRootURL: vault.rootURL,
            vaultID: vault.vaultID.uuidString,
            visibilityConfig: adapter.vaultManager.visibilityConfig,
            mcpSettings: adapter.appSettings.mcpBridgeSettings
        )
        switch result {
        case .success(let normalized):
            return normalized
        case .failure(let guardError):
            throw ToolError.permissionDenied(guardError.localizedDescription)
        }
    }

    private func isFileEncrypted(relativePath: String) -> Bool {
        if let entry = adapter.vaultManager.linkIndex.entriesByPath[relativePath] {
            return entry.isEncrypted
        }
        let ext = (relativePath as NSString).pathExtension.lowercased()
        guard (ext == "md" || ext == "markdown"),
              let rootURL = adapter.vaultManager.activeVaultURL else {
            return false
        }
        let fileURL = rootURL.appendingPathComponent(relativePath)
        guard let raw = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return false
        }
        return NoteEncryptionEngine.isEncryptedMarkdown(raw)
    }

    private func isListablePath(_ relPath: String) -> Bool {
        guard !isActiveVaultHidden() else { return false }
        guard let rootURL = adapter.vaultManager.activeVaultURL else { return false }
        guard MCPPathGuard.isPathListable(
            relativePath: relPath,
            vaultRootURL: rootURL,
            vaultID: adapter.vaultManager.activeVault?.id.uuidString,
            visibilityConfig: adapter.vaultManager.visibilityConfig,
            mcpSettings: adapter.appSettings.mcpBridgeSettings
        ) else {
            return false
        }
        if isFileEncrypted(relativePath: relPath),
           adapter.appSettings.mcpBridgeSettings.encryptedNotesPolicy == .invisible {
            return false
        }
        return true
    }

    private func isReadablePath(_ relPath: String) -> Bool {
        guard !isActiveVaultHidden() else { return false }
        guard let rootURL = adapter.vaultManager.activeVaultURL else { return false }
        guard MCPPathGuard.isPathReadable(
            relativePath: relPath,
            vaultRootURL: rootURL,
            vaultID: adapter.vaultManager.activeVault?.id.uuidString,
            visibilityConfig: adapter.vaultManager.visibilityConfig,
            mcpSettings: adapter.appSettings.mcpBridgeSettings
        ) else {
            return false
        }
        return !isFileEncrypted(relativePath: relPath)
    }

    private func resolveNoteAccess(
        rawPath: String,
        toolName: String,
        isWrite: Bool,
        allowFolderTarget: Bool = false
    ) async throws -> (path: String, encryptionSession: UnlockedNoteSession?, isEncrypted: Bool) {
        let safePath = try validatePath(
            rawPath,
            access: isWrite ? .write : .readContent,
            allowFolderTarget: allowFolderTarget
        )
        let mcpSettings = adapter.appSettings.mcpBridgeSettings
        let encrypted = isFileEncrypted(relativePath: safePath)
        var resolvedSession: UnlockedNoteSession?
        var approvedEncryptedWrite = false

        if encrypted {
            switch mcpSettings.encryptedNotesPolicy {
            case .invisible:
                throw ToolError.permissionDenied("Access denied: '\(safePath)' is not accessible via MCP.")
            case .titlesOnly:
                throw ToolError.permissionDenied("Access denied: '\(safePath)' is password-encrypted (MCP policy allows titles only).")
            case .askOnRequest:
                let existingSession = adapter.unlockedEncryptedNoteSession(for: safePath)
                let vault = try requireActiveVault()
                let fileURL = vault.rootURL.appendingPathComponent(safePath)
                let diskRaw = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let hint = NoteEncryptionEngine.extractHint(from: diskRaw)
                let request = MCPApprovalRequest(
                    toolName: toolName,
                    targetPath: safePath,
                    isWrite: isWrite,
                    reason: .encryptedNoteAccess,
                    noteHint: hint,
                    needsPasswordToUnlock: existingSession == nil,
                    summary: "MCP tool '\(toolName)' requested \(isWrite ? "write" : "read") access to encrypted note '\(safePath)'."
                )
                let decision = await adapter.requestUserApproval(request)
                switch decision {
                case .deny(let reason):
                    throw ToolError.permissionDenied(reason ?? "User denied MCP access to encrypted note '\(safePath)'.")
                case .allow(let suppliedPassword):
                    if let existingSession {
                        resolvedSession = existingSession
                    } else {
                        guard let pw = suppliedPassword, !pw.isEmpty else {
                            throw ToolError.permissionDenied("Password is required to access encrypted note '\(safePath)'.")
                        }
                        do {
                            let (_, key, header) = try NoteEncryptionEngine.decrypt(rawText: diskRaw, password: pw)
                            guard let saltData = Data(base64Encoded: header.envelope.salt) else {
                                throw ToolError.executionFailed("Invalid encrypted note salt for '\(safePath)'.")
                            }
                            resolvedSession = UnlockedNoteSession(
                                key: key,
                                salt: saltData,
                                iterations: header.envelope.iterations,
                                hint: header.hint
                            )
                        } catch let encErr as NoteEncryptionError {
                            throw ToolError.permissionDenied(encErr.localizedDescription)
                        }
                    }
                    if isWrite {
                        approvedEncryptedWrite = true
                    }
                }
            }
        }

        if isWrite && !approvedEncryptedWrite && MCPPathGuard.requiresWriteConfirmation(normalizedPath: safePath, mcpSettings: mcpSettings) {
            let confirmReq = MCPApprovalRequest(
                toolName: toolName,
                targetPath: safePath,
                isWrite: true,
                reason: .confirmWriteScope,
                noteHint: nil,
                needsPasswordToUnlock: false,
                summary: "MCP tool '\(toolName)' wants to modify guarded path '\(safePath)'."
            )
            let decision = await adapter.requestUserApproval(confirmReq)
            if case .deny(let reason) = decision {
                throw ToolError.permissionDenied(reason ?? "User denied MCP modification of '\(safePath)'.")
            }
        }

        return (safePath, resolvedSession, encrypted)
    }

    private func readNoteContentForMCP(path: String, session: UnlockedNoteSession?) throws -> String {
        if let session {
            let vault = try requireActiveVault()
            let fileURL = vault.rootURL.appendingPathComponent(path)
            let rawEnvelope = try String(contentsOf: fileURL, encoding: .utf8)
            return try NoteEncryptionEngine.decryptWithDerivedKey(rawText: rawEnvelope, key: session.key).plaintext
        }
        return try adapter.vaultManager.readNote(relativePath: path).rawText
    }

    private func writeNoteContentForMCP(path: String, plaintext: String, session: UnlockedNoteSession?) throws {
        if let session {
            let encryptedEnvelope = try NoteEncryptionEngine.encryptWithDerivedKey(
                plaintext: plaintext,
                key: session.key,
                salt: session.salt,
                iterations: session.iterations,
                hint: session.hint
            )
            try adapter.vaultManager.writeRawFile(
                relativePath: path,
                content: encryptedEnvelope,
                syntax: adapter.appSettings.syntaxExtensions
            )
            return
        }
        try adapter.vaultManager.writeRawFile(
            relativePath: path,
            content: plaintext,
            syntax: adapter.appSettings.syntaxExtensions
        )
    }

    private func captureAISnapshot(
        vaultID: UUID,
        relativePath: String,
        content: String,
        action: SnapshotActionKind,
        toolName: String,
        isEncrypted: Bool = false
    ) {
        guard !isEncrypted, !isFileEncrypted(relativePath: relativePath) else { return }
        guard adapter.appSettings.mcpBridgeSettings.autoCaptureAIRecoverySnapshots else { return }
        adapter.vaultManager.recoveryStore.captureSnapshotIfNeeded(
            vaultID: vaultID,
            relativePath: relativePath,
            content: content,
            force: true,
            origin: .ai,
            action: action,
            label: "MCP · \(toolName)"
        )
    }

    private func prepareWriteMutation(relativePath: String) throws -> (rootURL: URL, vaultID: UUID, existed: Bool, previousContent: String?) {
        let vault = try requireActiveVault()
        adapter.flushDirtyBufferIfNeeded(relativePath: relativePath)
        let targetURL = vault.rootURL.appendingPathComponent(relativePath)
        let existed = FileManager.default.fileExists(atPath: targetURL.path)
        let previousContent = existed ? (try? String(contentsOf: targetURL, encoding: .utf8)) : nil
        return (vault.rootURL, vault.vaultID, existed, previousContent)
    }

    // MARK: - Resources

    private func listVisibleResources() -> [MCPResourceDescriptor] {
        guard !isActiveVaultHidden() else { return [] }
        guard adapter.vaultManager.activeVaultURL != nil else { return [] }
        let files = adapter.vaultManager.allRelativeFilePaths()
        return files.compactMap { relPath in
            guard isReadablePath(relPath) else { return nil }
            let ext = (relPath as NSString).pathExtension.lowercased()
            let mime: String
            switch ext {
            case "md", "markdown": mime = "text/markdown"
            case "canvas": mime = "application/json"
            case "textrasketch": mime = "application/json"
            default: return nil
            }
            let encoded = relPath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? relPath
            return MCPResourceDescriptor(
                uri: "textra://vault/\(encoded)",
                name: relPath,
                mimeType: mime
            )
        }
    }

    private func readResource(uri: String) async throws -> MCPJSONValue {
        let prefix = "textra://vault/"
        guard uri.hasPrefix(prefix) else {
            throw ToolError.invalidParams("Unsupported resource URI scheme (expected 'textra://vault/<path>').")
        }
        let rawEscaped = String(uri.dropFirst(prefix.count))
        let decodedPath = rawEscaped.removingPercentEncoding ?? rawEscaped
        let resolved = try await resolveNoteAccess(rawPath: decodedPath, toolName: "resources/read", isWrite: false)
        let safePath = resolved.path
        let doc = try adapter.vaultManager.readNote(relativePath: safePath)
        let mime: String
        switch doc.fileKind {
        case .markdown: mime = "text/markdown"
        case .canvas, .sketch: mime = "application/json"
        default: throw ToolError.invalidParams("Resource '\(safePath)' is a binary asset; read text notes, canvases, or sketches.")
        }
        let text = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        return .object([
            "contents": .array([
                .object([
                    "uri": .string(uri),
                    "mimeType": .string(mime),
                    "text": .string(text)
                ])
            ])
        ])
    }

    // MARK: - Tool Dispatcher

    private func executeTool(name: String, args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        switch name {
        case "get_vault_info":
            return try handleGetVaultInfo()
        case "list_files":
            return try handleListFiles(args)
        case "read_note":
            return try await handleReadNote(args)
        case "read_note_outline":
            return try await handleReadNoteOutline(args)
        case "read_note_section":
            return try await handleReadNoteSection(args)
        case "get_active_note":
            return try await handleGetActiveNote()
        case "get_recent_changes":
            return try handleGetRecentChanges(args)
        case "search_notes":
            return try handleSearchNotes(args)
        case "semantic_search":
            return try handleSemanticSearch(args)
        case "grep_vault":
            return try await handleGrepVault(args)
        case "get_note_links":
            return try await handleGetNoteLinks(args)
        case "list_tags":
            return try handleListTags(args)
        case "list_tasks":
            return try handleListTasks(args)
        case "run_dataview_query":
            return try handleRunDataviewQuery(args)
        case "toggle_task":
            return try await handleToggleTask(args)
        case "create_note":
            return try await handleCreateNote(args)
        case "append_to_note":
            return try await handleAppendToNote(args)
        case "create_periodic_note":
            return try await handleCreatePeriodicNote(args)
        case "list_templates":
            return try handleListTemplates()
        case "create_note_from_template":
            return try await handleCreateNoteFromTemplate(args)
        case "update_note":
            return try await handleUpdateNote(args)
        case "patch_block":
            return try await handlePatchBlock(args)
        case "lint_note":
            return try await handleLintNote(args)
        case "rename_file":
            return try await handleRenameFile(args)
        case "move_file":
            return try await handleMoveFile(args)
        case "trash_file":
            return try await handleTrashFile(args)
        case "list_bookmarks":
            return try handleListBookmarks()
        case "set_bookmark":
            return try handleSetBookmark(args)
        case "read_canvas":
            return try await handleReadCanvas(args)
        case "edit_canvas":
            return try await handleEditCanvas(args)
        case "read_sketch":
            return try await handleReadSketch(args)
        case "edit_sketch":
            return try await handleEditSketch(args)
        case "create_flashcard":
            return try await handleCreateFlashcard(args)
        case "clip_web_page":
            return try await handleClipWebPage(args)
        case "list_folders":
            return try handleListFolders(args)
        case "create_folder":
            return try await handleCreateFolder(args)
        case "delete_empty_folder":
            return try await handleDeleteEmptyFolder(args)
        case "open_note":
            return try handleOpenNote(args)
        case "update_properties":
            return try await handleUpdateProperties(args)
        case "read_kanban":
            return try await handleReadKanban(args)
        case "edit_kanban":
            return try await handleEditKanban(args)
        case "list_flashcards":
            return try handleListFlashcards(args)
        case "review_flashcard":
            return try handleReviewFlashcard(args)
        case "list_recovery_snapshots":
            return try await handleListRecoverySnapshots(args)
        case "restore_snapshot":
            return try await handleRestoreSnapshot(args)
        case "get_graph_stats":
            return try handleGetGraphStats(args)
        case "search_ocr":
            return try handleSearchOCR(args)
        case "list_sources":
            return handleListSources()
        case "switch_source":
            return try handleSwitchSource(args)
        case "get_app_ui_state":
            return handleGetAppUIState()
        case "control_app_ui":
            return try handleControlAppUI(args)
        case "update_app_settings":
            return try handleUpdateAppSettings(args)
        default:
            throw ToolError.executionFailed("Tool '\(name)' is not implemented.")
        }
    }

    // MARK: - Group 1: Notes & Active Editor

    private func handleGetVaultInfo() throws -> MCPJSONValue {
        let vault = try requireActiveVault()
        let visibleFiles = adapter.vaultManager.allRelativeFilePaths().filter { isListablePath($0) }
        let visibleNotes = adapter.vaultManager.linkIndex.entriesByPath.keys.filter { isReadablePath($0) }
        let settings = adapter.appSettings
        let enabledPlugins = BuiltInPluginID.allCases
            .filter { settings.isPluginEnabled($0) }
            .map(\.rawValue)
            .sorted()
        let visibleTools = MCPToolCatalog.visibleTools(
            for: settings.mcpBridgeSettings,
            webClipperPluginEnabled: settings.isPluginEnabled(.webClipper)
        ).map(\.name)

        return .object([
            "vault_name": .string(vault.descriptor.name),
            "vault_id": .string(vault.vaultID.uuidString),
            "visible_file_count": .int(visibleFiles.count),
            "indexed_markdown_count": .int(visibleNotes.count),
            "permission_mode": .string(settings.mcpBridgeSettings.permissionMode.rawValue),
            "encrypted_notes_policy": .string(settings.mcpBridgeSettings.encryptedNotesPolicy.rawValue),
            "allow_trash_deletion": .bool(settings.mcpBridgeSettings.allowTrashDeletion),
            "enabled_plugins": .array(enabledPlugins.map { .string($0) }),
            "permitted_tools": .array(visibleTools.map { .string($0) })
        ])
    }

    private func handleListFiles(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let folderFilter: String?
        if let rawFolder = args["folder"]?.stringValue, !rawFolder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            folderFilter = try validatePath(rawFolder, access: .list, allowFolderTarget: true)
        } else {
            folderFilter = nil
        }

        let kindFilter = args["kind"]?.stringValue?.lowercased() ?? "all"
        let limit = min(max(args["limit"]?.intValue ?? 200, 1), 500)
        let mcpSettings = adapter.appSettings.mcpBridgeSettings

        let allPaths = adapter.vaultManager.allRelativeFilePaths()
        var items: [MCPJSONValue] = []

        for path in allPaths {
            guard isListablePath(path) else { continue }
            if let folderFilter {
                guard path == folderFilter || path.hasPrefix(folderFilter + "/") else { continue }
            }
            let kind = VaultFileKind.classify(url: URL(fileURLWithPath: path), isDirectory: false)
            if kindFilter != "all" && kind.rawValue != kindFilter {
                continue
            }
            let encrypted = isFileEncrypted(relativePath: path)
            let isTitleOnly = MCPPathGuard.isPathTitleOnly(normalizedPath: path, mcpSettings: mcpSettings)
                || (encrypted && mcpSettings.encryptedNotesPolicy == .titlesOnly)
            var obj: [String: MCPJSONValue] = [
                "relative_path": .string(path),
                "kind": .string(kind.rawValue)
            ]
            if encrypted {
                obj["is_encrypted"] = .bool(true)
            }
            if isTitleOnly {
                obj["access"] = .string("title_only")
            }
            items.append(.object(obj))
            if items.count >= limit { break }
        }

        return .object([
            "count": .int(items.count),
            "files": .array(items)
        ])
    }

    private func handleReadNote(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "read_note", isWrite: false)
        let safePath = resolved.path
        let doc = try adapter.vaultManager.readNote(relativePath: safePath)
        guard doc.fileKind == .markdown else {
            throw ToolError.invalidParams("'\(safePath)' is not a Markdown note (use read_canvas or read_sketch).")
        }

        let plaintext = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let entry = resolved.isEncrypted ? nil : adapter.vaultManager.linkIndex.entriesByPath[safePath]
        let parsed = MarkdownParser.parseCached(plaintext, syntax: adapter.appSettings.syntaxExtensions)
        let blockIDs = BlockEmbedResolver.listBlockIDs(in: plaintext)
        let allLines = MCPNoteReaderEngine.splitNormalizedLines(plaintext)
        let requestedMaxLines = args["max_lines"]?.intValue.map { max(1, min(5000, $0)) }
        let truncated: Bool
        let outputText: String
        if let maxLines = requestedMaxLines, allLines.count > maxLines {
            outputText = allLines.prefix(maxLines).joined(separator: "\n")
            truncated = true
        } else {
            outputText = plaintext
            truncated = false
        }

        return .object([
            "relative_path": .string(safePath),
            "title": .string(doc.title),
            "is_encrypted": .bool(resolved.isEncrypted),
            "total_lines": .int(allLines.count),
            "truncated": .bool(truncated),
            "raw_text": .string(outputText),
            "tags": .array((entry?.tags ?? parsed.tags).map { .string($0) }),
            "frontmatter": .array(parsed.frontmatter.map {
                .object(["key": .string($0.key), "value": .string($0.value)])
            }),
            "headings": .array(parsed.headings.map {
                .object([
                    "level": .int($0.level),
                    "title": .string($0.title),
                    "line_number": .int($0.lineNumber)
                ])
            }),
            "block_ids": .array(blockIDs.map {
                .object([
                    "block_id": .string($0.blockID),
                    "line_number": .int($0.lineNumber),
                    "preview": .string($0.preview)
                ])
            })
        ])
    }

    private func handleReadNoteOutline(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "read_note_outline", isWrite: false)
        let safePath = resolved.path
        let doc = try adapter.vaultManager.readNote(relativePath: safePath)
        guard doc.fileKind == .markdown else {
            throw ToolError.invalidParams("'\(safePath)' is not a Markdown note.")
        }

        let plaintext = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let maxDepth = args["max_depth"]?.intValue.map { max(1, min(6, $0)) }
        let outline = MCPNoteReaderEngine.extractOutline(from: plaintext, maxDepth: maxDepth)
        let entry = resolved.isEncrypted ? nil : adapter.vaultManager.linkIndex.entriesByPath[safePath]
        let parsed = MarkdownParser.parseCached(plaintext, syntax: adapter.appSettings.syntaxExtensions)
        let blockIDs = BlockEmbedResolver.listBlockIDs(in: plaintext)

        return .object([
            "relative_path": .string(safePath),
            "title": .string(doc.title),
            "is_encrypted": .bool(resolved.isEncrypted),
            "total_lines": .int(outline.totalLines),
            "total_chars": .int(outline.totalChars),
            "tags": .array((entry?.tags ?? parsed.tags).map { .string($0) }),
            "frontmatter": .array(parsed.frontmatter.map {
                .object(["key": .string($0.key), "value": .string($0.value)])
            }),
            "headings": .array(outline.headings.map {
                .object([
                    "level": .int($0.level),
                    "title": .string($0.title),
                    "line_number": .int($0.lineNumber),
                    "end_line": .int($0.endLine),
                    "line_count": .int($0.lineCount),
                    "child_count": .int($0.childCount)
                ])
            }),
            "block_ids": .array(blockIDs.map {
                .object([
                    "block_id": .string($0.blockID),
                    "line_number": .int($0.lineNumber),
                    "preview": .string($0.preview)
                ])
            })
        ])
    }

    private func handleReadNoteSection(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "read_note_section", isWrite: false)
        let safePath = resolved.path
        let doc = try adapter.vaultManager.readNote(relativePath: safePath)
        guard doc.fileKind == .markdown else {
            throw ToolError.invalidParams("'\(safePath)' is not a Markdown note.")
        }

        let plaintext = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let headingArg = args["heading"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let headingLineArg = args["heading_line"]?.intValue
        let startLineArg = args["start_line"]?.intValue
        let endLineArg = args["end_line"]?.intValue
        let blockIDArg = args["block_id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)

        let hasHeadingMode = (headingArg != nil && !headingArg!.isEmpty) || headingLineArg != nil
        let hasLineMode = startLineArg != nil || endLineArg != nil
        let hasBlockMode = blockIDArg != nil && !blockIDArg!.isEmpty

        let modeCount = [hasHeadingMode, hasLineMode, hasBlockMode].filter { $0 }.count
        guard modeCount == 1 else {
            throw ToolError.invalidParams("Specify exactly one target mode: ('heading' or 'heading_line'), ('start_line'/'end_line'), or 'block_id'.")
        }

        do {
            if hasHeadingMode {
                let subheadingDepth = args["subheading_depth"]?.intValue.map { max(0, $0) }
                let result = try MCPNoteReaderEngine.extractSection(
                    from: plaintext,
                    heading: headingArg,
                    headingLine: headingLineArg,
                    subheadingDepth: subheadingDepth
                )
                return .object([
                    "relative_path": .string(safePath),
                    "mode": .string("heading"),
                    "heading_level": .int(result.headingLevel),
                    "heading_title": .string(result.headingTitle),
                    "start_line": .int(result.startLine),
                    "end_line": .int(result.endLine),
                    "total_lines": .int(result.totalLinesInNote),
                    "content": .string(result.content),
                    "omitted_sections": .array(result.omittedSections.map {
                        .object([
                            "level": .int($0.level),
                            "title": .string($0.title),
                            "start_line": .int($0.startLine),
                            "end_line": .int($0.endLine),
                            "line_count": .int($0.lineCount)
                        ])
                    })
                ])
            } else if hasLineMode {
                guard let startLine = startLineArg else {
                    throw ToolError.invalidParams("'start_line' is required when reading by line range.")
                }
                let result = try MCPNoteReaderEngine.extractLineRange(
                    from: plaintext,
                    startLine: startLine,
                    endLine: endLineArg
                )
                return .object([
                    "relative_path": .string(safePath),
                    "mode": .string("lines"),
                    "start_line": .int(result.startLine),
                    "end_line": .int(result.endLine),
                    "total_lines": .int(result.totalLines),
                    "truncated": .bool(result.truncated),
                    "content": .string(result.content)
                ])
            } else {
                let result = try MCPNoteReaderEngine.extractBlock(
                    from: plaintext,
                    blockID: blockIDArg ?? ""
                )
                return .object([
                    "relative_path": .string(safePath),
                    "mode": .string("block"),
                    "block_id": .string(result.blockID),
                    "start_line": .int(result.startLine),
                    "end_line": .int(result.endLine),
                    "total_lines": .int(result.totalLines),
                    "content": .string(result.content)
                ])
            }
        } catch let readerErr as MCPNoteReaderEngine.ReaderError {
            throw ToolError.invalidParams(readerErr.localizedDescription)
        }
    }

    private func handleGetActiveNote() async throws -> MCPJSONValue {
        _ = try requireActiveVault()
        guard let active = adapter.activeEditorSnapshot() else {
            return .object(["active": .bool(false)])
        }
        guard isListablePath(active.relativePath) else {
            return .object([
                "active": .bool(true),
                "hidden_by_privacy_rules": .bool(true)
            ])
        }
        let encrypted = isFileEncrypted(relativePath: active.relativePath)
        let mcpSettings = adapter.appSettings.mcpBridgeSettings
        let titleOnly = MCPPathGuard.isPathTitleOnly(normalizedPath: active.relativePath, mcpSettings: mcpSettings)
            || (encrypted && mcpSettings.encryptedNotesPolicy == .titlesOnly)

        if titleOnly {
            return .object([
                "active": .bool(true),
                "relative_path": .string(active.relativePath),
                "file_kind": .string(active.fileKind.rawValue),
                "is_encrypted": .bool(encrypted),
                "access": .string("title_only")
            ])
        }

        if encrypted {
            let resolved = try await resolveNoteAccess(
                rawPath: active.relativePath,
                toolName: "get_active_note",
                isWrite: false
            )
            let content = try readNoteContentForMCP(path: resolved.path, session: resolved.encryptionSession)
            return .object([
                "active": .bool(true),
                "relative_path": .string(resolved.path),
                "file_kind": .string(active.fileKind.rawValue),
                "is_encrypted": .bool(true),
                "is_dirty": .bool(active.isDirty),
                "content": .string(content)
            ])
        }

        return .object([
            "active": .bool(true),
            "relative_path": .string(active.relativePath),
            "file_kind": .string(active.fileKind.rawValue),
            "is_encrypted": .bool(false),
            "is_dirty": .bool(active.isDirty),
            "content": .string(active.content)
        ])
    }

    private func handleGetRecentChanges(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let limit = min(max(args["limit"]?.intValue ?? 15, 1), 100)
        let recent = adapter.vaultManager.listRecentFiles(limit: limit * 2)
            .filter { isListablePath($0.relativePath) }
            .prefix(limit)

        let mcpSettings = adapter.appSettings.mcpBridgeSettings
        let iso = ISO8601DateFormatter()
        let payload = recent.map { node -> MCPJSONValue in
            let encrypted = node.isEncrypted || isFileEncrypted(relativePath: node.relativePath)
            let titleOnly = MCPPathGuard.isPathTitleOnly(normalizedPath: node.relativePath, mcpSettings: mcpSettings)
                || (encrypted && mcpSettings.encryptedNotesPolicy == .titlesOnly)
            var dict: [String: MCPJSONValue] = [
                "relative_path": .string(node.relativePath),
                "name": .string(node.name),
                "kind": .string(node.kind.rawValue),
                "modified_at": node.modifiedAt.map { .string(iso.string(from: $0)) } ?? .null
            ]
            if encrypted {
                dict["is_encrypted"] = .bool(true)
            }
            if titleOnly {
                dict["access"] = .string("title_only")
            }
            return .object(dict)
        }
        return .object([
            "count": .int(payload.count),
            "recent_files": .array(payload)
        ])
    }

    // MARK: - Group 2: Search & Semantic RAG

    private func handleSearchNotes(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        guard let query = args["query"]?.stringValue, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError.invalidParams("Missing non-empty 'query'.")
        }
        let folderFilter: String?
        if let rawFolder = args["folder"]?.stringValue, !rawFolder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            folderFilter = try validatePath(rawFolder, isWrite: false, allowFolderTarget: true)
        } else {
            folderFilter = nil
        }
        let limit = min(max(args["limit"]?.intValue ?? 25, 1), 100)

        let results = adapter.vaultManager.linkIndex.search(query: query, useOmnisearchRanking: true)
            .filter { res in
                guard isReadablePath(res.relativePath) else { return false }
                if let folderFilter {
                    return res.relativePath == folderFilter || res.relativePath.hasPrefix(folderFilter + "/")
                }
                return true
            }
            .prefix(limit)

        return .object([
            "count": .int(results.count),
            "results": .array(results.map {
                .object([
                    "relative_path": .string($0.relativePath),
                    "title": .string($0.title),
                    "line_number": .int($0.lineNumber),
                    "snippet": .string($0.snippet),
                    "score": .int($0.matchScore)
                ])
            })
        ])
    }

    private func handleSemanticSearch(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let limit = min(max(args["limit"]?.intValue ?? 8, 1), 30)
        var semanticSettings = adapter.appSettings.semanticSearchSettings
        semanticSettings.maxResults = limit

        var embeddings = adapter.storedSemanticEmbeddings().filter { isReadablePath($0.relativePath) }
        var entriesByPath = adapter.vaultManager.linkIndex.entriesByPath.filter { isReadablePath($0.key) }

        let targetKey: String
        if let rawPath = args["relative_path"]?.stringValue, !rawPath.isEmpty {
            targetKey = try validatePath(rawPath, isWrite: false)
        } else if let query = args["query"]?.stringValue, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let syntheticKey = "__mcp_semantic_query__"
            let queryEmbedding = SemanticRelatedEngine.computeEmbedding(
                relativePath: syntheticKey,
                title: query,
                rawText: query,
                tags: [],
                preferContextual: semanticSettings.preferContextualEmbeddings
            )
            let parsedQuery = MarkdownParser.parse(query, syntax: adapter.appSettings.syntaxExtensions)
            entriesByPath[syntheticKey] = IndexedNoteEntry(
                relativePath: syntheticKey,
                title: query,
                aliases: parsedQuery.aliases,
                headings: parsedQuery.headings,
                wikilinks: parsedQuery.wikilinks,
                tags: parsedQuery.tags,
                frontmatter: parsedQuery.frontmatter,
                inlineFields: [:],
                tasks: [],
                flashcards: []
            )
            embeddings.append(queryEmbedding)
            semanticSettings.hideAlreadyLinkedNotes = false
            semanticSettings.minSimilarityThreshold = min(semanticSettings.minSimilarityThreshold, 0.08)
            targetKey = syntheticKey
        } else {
            throw ToolError.invalidParams("Provide either 'query' text or 'relative_path'.")
        }

        let matches = SemanticRelatedEngine.findRelatedNotes(
            for: targetKey,
            embeddings: embeddings,
            entriesByPath: entriesByPath,
            settings: semanticSettings
        )

        return .object([
            "count": .int(matches.count),
            "matches": .array(matches.map {
                .object([
                    "relative_path": .string($0.relativePath),
                    "title": .string($0.title),
                    "score": .double($0.score),
                    "match_kind": .string($0.matchKind),
                    "shared_keywords": .array($0.sharedKeywords.map { .string($0) }),
                    "is_already_linked": .bool($0.isAlreadyLinked)
                ])
            })
        ])
    }

    // MARK: - Group 3: Graph & Links

    private func handleGetNoteLinks(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "get_note_links", isWrite: false)
        let safePath = resolved.path
        let index = adapter.vaultManager.linkIndex
        let outgoing: [WikilinkReference]
        let tags: [String]
        if resolved.isEncrypted {
            let plaintext = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
            let parsed = MarkdownParser.parseCached(plaintext, syntax: adapter.appSettings.syntaxExtensions)
            outgoing = parsed.wikilinks
            tags = parsed.tags
        } else {
            outgoing = index.outgoingLinks(for: safePath)
            tags = index.entriesByPath[safePath]?.tags ?? []
        }
        let backlinks = index.backlinks(for: safePath).filter { isReadablePath($0.sourceRelativePath) }

        return .object([
            "relative_path": .string(safePath),
            "tags": .array(tags.map { .string($0) }),
            "outgoing_links": .array(outgoing.map { ref in
                let resolvedTarget = index.resolveWikilink(ref.target)
                return .object([
                    "target": .string(ref.target),
                    "resolved_path": resolvedTarget.flatMap { isReadablePath($0) ? .string($0) : nil } ?? .null,
                    "heading": ref.heading.map { .string($0) } ?? .null,
                    "block_id": ref.blockID.map { .string($0) } ?? .null
                ])
            }),
            "backlinks": .array(backlinks.map {
                .object([
                    "source_relative_path": .string($0.sourceRelativePath),
                    "source_title": .string($0.sourceTitle),
                    "line_number": .int($0.lineNumber),
                    "snippet": .string($0.snippet),
                    "is_unlinked_mention": .bool($0.isUnlinkedMention)
                ])
            })
        ])
    }

    private func handleListTags(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let prefix = args["prefix"]?.stringValue?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
        var counts: [String: Int] = [:]
        for (path, entry) in adapter.vaultManager.linkIndex.entriesByPath where isReadablePath(path) {
            for tag in entry.tags {
                if let prefix, !prefix.isEmpty, !tag.lowercased().hasPrefix(prefix) { continue }
                counts[tag, default: 0] += 1
            }
        }
        let sorted = counts.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key < rhs.key
        }
        return .object([
            "count": .int(sorted.count),
            "tags": .array(sorted.map { .object(["tag": .string($0.key), "count": .int($0.value)]) })
        ])
    }

    // MARK: - Group 4: Tasks & Dataview

    private func handleListTasks(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let visibleEntries = adapter.vaultManager.linkIndex.entriesByPath
            .filter { isReadablePath($0.key) }
            .map(\.value)

        var tasks = TasksEngine.extractTasks(from: visibleEntries)
        if let query = args["query"]?.stringValue, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            tasks = TasksEngine.evaluateQuery(query, tasks: tasks)
        }
        if let status = args["status"]?.stringValue?.lowercased() {
            switch status {
            case "open": tasks = tasks.filter { !$0.isCompleted }
            case "completed": tasks = tasks.filter(\.isCompleted)
            default: break
            }
        }
        if let priority = args["priority"]?.stringValue?.lowercased() {
            tasks = tasks.filter { $0.priority.displayTitle.lowercased() == priority }
        }
        if let tag = args["tag"]?.stringValue?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased(), !tag.isEmpty {
            tasks = tasks.filter { $0.tags.contains { $0.lowercased() == tag } }
        }

        let limit = min(max(args["limit"]?.intValue ?? 100, 1), 300)
        let sliced = tasks.prefix(limit)
        return .object([
            "count": .int(sliced.count),
            "tasks": .array(sliced.map { task in
                .object([
                    "relative_path": .string(task.relativePath),
                    "note_title": .string(task.noteTitle),
                    "line_number": .int(task.lineNumber),
                    "is_completed": .bool(task.isCompleted),
                    "text": .string(task.cleanText),
                    "priority": .string(task.priority.displayTitle.lowercased()),
                    "due_date": task.dueDate.map { .string(TasksEngine.formatDate($0)) } ?? .null,
                    "tags": .array(task.tags.map { .string($0) })
                ])
            })
        ])
    }

    private func handleRunDataviewQuery(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        guard let rawQuery = args["query"]?.stringValue, !rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError.invalidParams("Missing non-empty 'query'.")
        }
        guard rawQuery.count <= Self.maxDataviewQueryLength else {
            throw ToolError.invalidParams("Dataview query exceeds maximum length (\(Self.maxDataviewQueryLength) chars).")
        }
        guard let query = DataviewEngine.parseQuery(rawQuery) else {
            throw ToolError.invalidParams("Invalid Dataview query syntax. Expected TABLE, LIST, or TASK.")
        }

        let visibleEntries = adapter.vaultManager.linkIndex.entriesByPath
            .filter { isReadablePath($0.key) }
            .map(\.value)

        let rowLimit = min(max(args["limit"]?.intValue ?? 200, 1), 500)
        let result = DataviewEngine.evaluate(query, entries: visibleEntries)

        switch result {
        case .table(let headers, let rows):
            let clipped = Array(rows.prefix(rowLimit))
            return .object([
                "kind": .string("table"),
                "headers": .array(headers.map { .string($0) }),
                "count": .int(clipped.count),
                "rows": .array(clipped.map { row in
                    .object([
                        "relative_path": .string(row.relativePath),
                        "title": .string(row.title),
                        "cells": .array(row.cells.map { .string($0) })
                    ])
                })
            ])
        case .list(let items):
            let clipped = Array(items.prefix(rowLimit))
            return .object([
                "kind": .string("list"),
                "count": .int(clipped.count),
                "items": .array(clipped.map { item in
                    .object([
                        "relative_path": .string(item.relativePath),
                        "title": .string(item.title),
                        "extra_value": item.extraValue.map { .string($0) } ?? .null
                    ])
                })
            ])
        case .tasks(let items):
            let clipped = Array(items.prefix(rowLimit))
            return .object([
                "kind": .string("tasks"),
                "count": .int(clipped.count),
                "tasks": .array(clipped.map { task in
                    .object([
                        "relative_path": .string(task.relativePath),
                        "line_number": .int(task.lineNumber),
                        "is_completed": .bool(task.isCompleted),
                        "text": .string(task.cleanText)
                    ])
                })
            ])
        }
    }

    private func handleToggleTask(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let lineNumber = args["line_number"]?.intValue else {
            throw ToolError.invalidParams("Missing 'relative_path' or 'line_number'.")
        }
        let explicitCompleted = args["completed"]?.boolValue
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "toggle_task", isWrite: true)
        let safePath = resolved.path
        let mutation = try prepareWriteMutation(relativePath: safePath)
        guard mutation.existed else {
            throw ToolError.executionFailed("Note '\(safePath)' does not exist.")
        }

        let currentText = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let doc = try adapter.vaultManager.readNote(relativePath: safePath)
        let tasks = TasksEngine.extractTasks(fromRawText: currentText, relativePath: safePath, noteTitle: doc.title)
        guard let task = tasks.first(where: { $0.lineNumber == lineNumber }) else {
            throw ToolError.invalidParams("No task found on line \(lineNumber) of '\(safePath)'.")
        }

        if let explicitCompleted, task.isCompleted == explicitCompleted {
            return .object([
                "relative_path": .string(safePath),
                "line_number": .int(lineNumber),
                "was_completed": .bool(task.isCompleted),
                "now_completed": .bool(task.isCompleted),
                "changed": .bool(false)
            ])
        }

        captureAISnapshot(vaultID: mutation.vaultID, relativePath: safePath, content: currentText, action: .modified, toolName: "toggle_task", isEncrypted: resolved.isEncrypted)
        let updated = TasksEngine.toggleTask(task, in: currentText)
        try writeNoteContentForMCP(path: safePath, plaintext: updated, session: resolved.encryptionSession)
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "line_number": .int(lineNumber),
            "was_completed": .bool(task.isCompleted),
            "now_completed": .bool(!task.isCompleted),
            "changed": .bool(true)
        ])
    }

    // MARK: - Group 5: Writing, Periodic Notes, Templates & Linter

    private func handleCreateNote(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawTitle = args["title"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'title'.")
        }
        let cleanName = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanName.contains("/") else {
            throw ToolError.invalidParams("Note title must be non-empty and must not contain '/'.")
        }
        let filename = cleanName.lowercased().hasSuffix(".md") ? cleanName : "\(cleanName).md"
        let folder = args["folder"]?.stringValue?.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let proposedPath = (folder?.isEmpty == false) ? "\(folder!)/\(filename)" : filename
        let resolvedTarget = try await resolveNoteAccess(rawPath: proposedPath, toolName: "create_note", isWrite: true)

        let vault = try requireActiveVault()
        let initialContent: String
        if let rawTemplate = args["template_path"]?.stringValue, !rawTemplate.isEmpty {
            let resolvedTpl = try await resolveNoteAccess(rawPath: rawTemplate, toolName: "create_note", isWrite: false)
            let tplText = try readNoteContentForMCP(path: resolvedTpl.path, session: resolvedTpl.encryptionSession)
            let prompts = TemplaterEngine.extractPrompts(from: tplText)
            let providedVars = args["variables"]?.objectValue ?? [:]
            let promptAnswers = resolvePromptAnswers(prompts: prompts, providedVars: providedVars)
            let noteTitle = String(filename.dropLast(3))
            initialContent = TemplaterEngine.render(
                tplText,
                noteTitle: noteTitle,
                folderPath: folder ?? "",
                promptAnswers: promptAnswers
            ).renderedText
        } else {
            let noteTitle = String(filename.dropLast(3))
            initialContent = args["content"]?.stringValue ?? "# \(noteTitle)\n\n"
        }

        let createdPath = try adapter.vaultManager.createNote(
            named: filename,
            inFolder: folder,
            initialContent: initialContent,
            syntax: adapter.appSettings.syntaxExtensions
        )
        captureAISnapshot(vaultID: vault.vaultID, relativePath: createdPath, content: initialContent, action: .created, toolName: "create_note", isEncrypted: resolvedTarget.isEncrypted)
        adapter.didMutateVaultFile(relativePath: createdPath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(createdPath),
            "created": .bool(true),
            "bytes": .int(initialContent.utf8.count)
        ])
    }

    private func handleAppendToNote(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let appendContent = args["content"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path' or 'content'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "append_to_note", isWrite: true)
        let safePath = resolved.path
        let mutation = try prepareWriteMutation(relativePath: safePath)
        guard mutation.existed else {
            throw ToolError.executionFailed("Note '\(safePath)' does not exist.")
        }

        let current = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let requestedHeading = args["heading"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let appendResult = appendMarkdownContent(appendContent, to: current, underHeading: requestedHeading)
        if let heading = requestedHeading, !heading.isEmpty, !appendResult.matchedHeading {
            throw ToolError.invalidParams("Heading '\(heading)' was not found in '\(safePath)'. Omit 'heading' to append to the end of the note, or use 'read_note_outline' to inspect existing headings.")
        }

        captureAISnapshot(vaultID: mutation.vaultID, relativePath: safePath, content: current, action: .modified, toolName: "append_to_note", isEncrypted: resolved.isEncrypted)
        try writeNoteContentForMCP(path: safePath, plaintext: appendResult.content, session: resolved.encryptionSession)
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "appended_bytes": .int(appendContent.utf8.count),
            "inserted_under_heading": (requestedHeading?.isEmpty == false ? .string(requestedHeading!) : .null)
        ])
    }

    private func handleCreatePeriodicNote(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawGran = args["granularity"]?.stringValue?.lowercased(),
              let granularity = PeriodicGranularity(rawValue: rawGran) else {
            throw ToolError.invalidParams("Invalid 'granularity'. Expected daily, weekly, monthly, quarterly, or yearly.")
        }
        let date: Date
        if let rawDate = args["date"]?.stringValue, !rawDate.isEmpty {
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.dateFormat = "yyyy-MM-dd"
            guard let parsedDate = fmt.date(from: rawDate) else {
                throw ToolError.invalidParams("Invalid 'date'. Expected YYYY-MM-DD.")
            }
            date = parsedDate
        } else {
            date = Date()
        }

        let spec = PeriodicNotesEngine.spec(
            for: date,
            granularity: granularity,
            dailyFolder: adapter.appSettings.dailyNotesFolder
        )
        let resolved = try await resolveNoteAccess(rawPath: spec.relativePath, toolName: "create_periodic_note", isWrite: true)
        let safePath = resolved.path
        let mutation = try prepareWriteMutation(relativePath: safePath)

        let wasCreated = !mutation.existed
        let resolvedPath: String
        if resolved.isEncrypted {
            resolvedPath = safePath
        } else {
            resolvedPath = try adapter.vaultManager.openOrCreatePeriodicNote(
                for: date,
                granularity: granularity,
                dailyFolder: adapter.appSettings.dailyNotesFolder,
                syntax: adapter.appSettings.syntaxExtensions
            )
            if wasCreated {
                let initial = (try? adapter.vaultManager.readNote(relativePath: resolvedPath).rawText) ?? spec.templateContent
                captureAISnapshot(vaultID: mutation.vaultID, relativePath: resolvedPath, content: initial, action: .created, toolName: "create_periodic_note", isEncrypted: false)
            }
        }

        if let extra = args["append_content"]?.stringValue, !extra.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let current = try readNoteContentForMCP(path: resolvedPath, session: resolved.encryptionSession)
            if !wasCreated {
                captureAISnapshot(vaultID: mutation.vaultID, relativePath: resolvedPath, content: current, action: .modified, toolName: "create_periodic_note", isEncrypted: resolved.isEncrypted)
            }
            let updated = appendMarkdownContent(extra, to: current, underHeading: nil).content
            try writeNoteContentForMCP(path: resolvedPath, plaintext: updated, session: resolved.encryptionSession)
        }

        adapter.didMutateVaultFile(relativePath: resolvedPath, newRelativePath: nil, deleted: false)
        return .object([
            "relative_path": .string(resolvedPath),
            "granularity": .string(granularity.rawValue),
            "created_new_file": .bool(wasCreated)
        ])
    }

    private func handleListTemplates() throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let folder = adapter.appSettings.templatesFolder
        let paths = adapter.vaultManager.listTemplates(inFolder: folder).filter { isReadablePath($0) }
        var items: [MCPJSONValue] = []
        for path in paths {
            let raw = (try? adapter.vaultManager.readNote(relativePath: path).rawText) ?? ""
            let prompts = TemplaterEngine.extractPrompts(from: raw)
            items.append(.object([
                "relative_path": .string(path),
                "prompts": .array(prompts.map {
                    .object([
                        "prompt": .string($0.promptText),
                        "default_value": .string($0.defaultValue),
                        "raw_token": .string($0.rawToken)
                    ])
                })
            ]))
        }
        return .object([
            "templates_folder": .string(folder),
            "count": .int(items.count),
            "templates": .array(items)
        ])
    }

    private func handleCreateNoteFromTemplate(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawTitle = args["title"]?.stringValue,
              let rawTemplate = args["template_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'title' or 'template_path'.")
        }
        let cleanName = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanName.contains("/") else {
            throw ToolError.invalidParams("Note title must be non-empty and must not contain '/'.")
        }
        let filename = cleanName.lowercased().hasSuffix(".md") ? cleanName : "\(cleanName).md"
        let folder = args["folder"]?.stringValue?.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let proposedPath = (folder?.isEmpty == false) ? "\(folder!)/\(filename)" : filename

        let resolvedTemplate = try await resolveNoteAccess(rawPath: rawTemplate, toolName: "create_note_from_template", isWrite: false)
        let resolvedTarget = try await resolveNoteAccess(rawPath: proposedPath, toolName: "create_note_from_template", isWrite: true)
        let vault = try requireActiveVault()

        let templateText = try readNoteContentForMCP(path: resolvedTemplate.path, session: resolvedTemplate.encryptionSession)
        let prompts = TemplaterEngine.extractPrompts(from: templateText)
        let providedVars = args["variables"]?.objectValue ?? [:]
        let promptAnswers = resolvePromptAnswers(prompts: prompts, providedVars: providedVars)

        let noteTitle = String(filename.dropLast(3))
        let rendered = TemplaterEngine.render(
            templateText,
            noteTitle: noteTitle,
            folderPath: folder ?? "",
            promptAnswers: promptAnswers
        ).renderedText

        let createdPath = try adapter.vaultManager.createNote(
            named: filename,
            inFolder: folder,
            initialContent: rendered,
            syntax: adapter.appSettings.syntaxExtensions
        )
        captureAISnapshot(vaultID: vault.vaultID, relativePath: createdPath, content: rendered, action: .created, toolName: "create_note_from_template", isEncrypted: resolvedTarget.isEncrypted)
        adapter.didMutateVaultFile(relativePath: createdPath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(createdPath),
            "template_path": .string(resolvedTemplate.path),
            "created": .bool(true)
        ])
    }

    private func handleUpdateNote(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "update_note", isWrite: true)
        let safePath = resolved.path
        let mutation = try prepareWriteMutation(relativePath: safePath)
        guard mutation.existed else {
            throw ToolError.executionFailed("Note '\(safePath)' does not exist.")
        }

        let current = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let updated: String
        let replacementsCount: Int
        if let newFullContent = args["content"]?.stringValue {
            updated = newFullContent
            replacementsCount = 1
        } else if let find = args["find"]?.stringValue, !find.isEmpty {
            let replacement = args["replace"]?.stringValue ?? ""
            guard current.contains(find) else {
                throw ToolError.invalidParams("Target substring '\(find)' was not found in '\(safePath)'.")
            }
            replacementsCount = current.components(separatedBy: find).count - 1
            updated = current.replacingOccurrences(of: find, with: replacement)
        } else {
            throw ToolError.invalidParams("Provide either 'content' OR both 'find' and 'replace'.")
        }

        captureAISnapshot(vaultID: mutation.vaultID, relativePath: safePath, content: current, action: .modified, toolName: "update_note", isEncrypted: resolved.isEncrypted)
        try writeNoteContentForMCP(path: safePath, plaintext: updated, session: resolved.encryptionSession)
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "replacements": .int(replacementsCount),
            "bytes": .int(updated.utf8.count)
        ])
    }

    private func handlePatchBlock(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let rawBlockID = args["block_id"]?.stringValue,
              let newContent = args["new_content"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path', 'block_id', or 'new_content'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "patch_block", isWrite: true)
        let safePath = resolved.path
        let mutation = try prepareWriteMutation(relativePath: safePath)
        guard mutation.existed else {
            throw ToolError.executionFailed("Note '\(safePath)' does not exist.")
        }

        let current = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let cleanID = rawBlockID.trimmingCharacters(in: CharacterSet(charactersIn: "^ \t\n"))
        guard let updated = BlockEmbedResolver.replaceBlock(
            blockID: cleanID,
            in: current,
            withNewCleanMarkdown: newContent,
            syntax: adapter.appSettings.syntaxExtensions
        ) else {
            throw ToolError.invalidParams("Block '^\(cleanID)' was not found in '\(safePath)'.")
        }

        captureAISnapshot(vaultID: mutation.vaultID, relativePath: safePath, content: current, action: .modified, toolName: "patch_block", isEncrypted: resolved.isEncrypted)
        try writeNoteContentForMCP(path: safePath, plaintext: updated, session: resolved.encryptionSession)
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "block_id": .string(cleanID),
            "updated": .bool(true)
        ])
    }

    private func handleLintNote(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "lint_note", isWrite: true)
        let safePath = resolved.path
        let mutation = try prepareWriteMutation(relativePath: safePath)
        guard mutation.existed else {
            throw ToolError.executionFailed("Note '\(safePath)' does not exist.")
        }

        let current = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let lintResult = MarkdownLinterEngine.lint(current, settings: adapter.appSettings.linterSettings)
        if lintResult.formattedText != current {
            captureAISnapshot(vaultID: mutation.vaultID, relativePath: safePath, content: current, action: .modified, toolName: "lint_note", isEncrypted: resolved.isEncrypted)
            try writeNoteContentForMCP(path: safePath, plaintext: lintResult.formattedText, session: resolved.encryptionSession)
            adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)
        }

        return .object([
            "relative_path": .string(safePath),
            "changes_made": .int(lintResult.appliedRuleCount),
            "applied_rules": .array(lintResult.summary.map { .string($0) })
        ])
    }

    private func handleRenameFile(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let rawNewName = args["new_name"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path' or 'new_name'.")
        }
        let newName = rawNewName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, !newName.contains("/"), !newName.contains("\\"), newName != ".", newName != ".." else {
            throw ToolError.invalidParams("'new_name' must be a valid filename without path separators (use move_file to change folders).")
        }

        let resolvedSource = try await resolveNoteAccess(rawPath: rawPath, toolName: "rename_file", isWrite: true)
        let safeSource = resolvedSource.path
        let sourceDir = (safeSource as NSString).deletingLastPathComponent
        let targetCandidate = sourceDir.isEmpty ? newName : "\(sourceDir)/\(newName)"
        let safeDest = try validatePath(targetCandidate, isWrite: true)
        if !MCPPathGuard.requiresWriteConfirmation(normalizedPath: safeSource, mcpSettings: adapter.appSettings.mcpBridgeSettings)
            && MCPPathGuard.requiresWriteConfirmation(normalizedPath: safeDest, mcpSettings: adapter.appSettings.mcpBridgeSettings) {
            let confirmReq = MCPApprovalRequest(
                toolName: "rename_file",
                targetPath: safeDest,
                isWrite: true,
                reason: .confirmWriteScope,
                summary: "MCP tool 'rename_file' wants to write to guarded path '\(safeDest)'."
            )
            if case .deny(let reason) = await adapter.requestUserApproval(confirmReq) {
                throw ToolError.permissionDenied(reason ?? "User denied MCP rename into '\(safeDest)'.")
            }
        }

        let mutation = try prepareWriteMutation(relativePath: safeSource)
        guard let current = mutation.previousContent else {
            throw ToolError.executionFailed("File '\(safeSource)' does not exist.")
        }

        captureAISnapshot(vaultID: mutation.vaultID, relativePath: safeSource, content: current, action: .modified, toolName: "rename_file", isEncrypted: resolvedSource.isEncrypted)
        let finalPath = try adapter.vaultManager.renameNode(from: safeSource, toNewName: newName, syntax: adapter.appSettings.syntaxExtensions)
        adapter.didMutateVaultFile(relativePath: safeSource, newRelativePath: finalPath, deleted: false)

        return .object([
            "old_relative_path": .string(safeSource),
            "new_relative_path": .string(finalPath)
        ])
    }

    private func handleMoveFile(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let rawDest = args["destination_folder"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path' or 'destination_folder'.")
        }

        let resolvedSource = try await resolveNoteAccess(rawPath: rawPath, toolName: "move_file", isWrite: true)
        let safeSource = resolvedSource.path
        let cleanDest = rawDest.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if !cleanDest.isEmpty {
            _ = try validatePath(cleanDest, isWrite: true, allowFolderTarget: true)
        }
        let fileName = (safeSource as NSString).lastPathComponent
        let targetCandidate = cleanDest.isEmpty ? fileName : "\(cleanDest)/\(fileName)"
        let validatedDest = try validatePath(targetCandidate, isWrite: true)
        if !MCPPathGuard.requiresWriteConfirmation(normalizedPath: safeSource, mcpSettings: adapter.appSettings.mcpBridgeSettings)
            && MCPPathGuard.requiresWriteConfirmation(normalizedPath: validatedDest, mcpSettings: adapter.appSettings.mcpBridgeSettings) {
            let confirmReq = MCPApprovalRequest(
                toolName: "move_file",
                targetPath: validatedDest,
                isWrite: true,
                reason: .confirmWriteScope,
                summary: "MCP tool 'move_file' wants to move into guarded path '\(validatedDest)'."
            )
            if case .deny(let reason) = await adapter.requestUserApproval(confirmReq) {
                throw ToolError.permissionDenied(reason ?? "User denied MCP move to '\(validatedDest)'.")
            }
        }

        let mutation = try prepareWriteMutation(relativePath: safeSource)
        guard let current = mutation.previousContent else {
            throw ToolError.executionFailed("File '\(safeSource)' does not exist.")
        }

        guard safeSource != validatedDest else {
            return .object([
                "old_relative_path": .string(safeSource),
                "new_relative_path": .string(safeSource),
                "moved": .bool(false)
            ])
        }

        captureAISnapshot(vaultID: mutation.vaultID, relativePath: safeSource, content: current, action: .modified, toolName: "move_file", isEncrypted: resolvedSource.isEncrypted)
        let finalPath = try adapter.vaultManager.moveNode(from: safeSource, toFolder: cleanDest, syntax: adapter.appSettings.syntaxExtensions)
        adapter.didMutateVaultFile(relativePath: safeSource, newRelativePath: finalPath, deleted: false)

        return .object([
            "old_relative_path": .string(safeSource),
            "new_relative_path": .string(finalPath),
            "moved": .bool(true)
        ])
    }

    private func handleTrashFile(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "trash_file", isWrite: true)
        let safePath = resolved.path
        let mutation = try prepareWriteMutation(relativePath: safePath)
        guard let current = mutation.previousContent else {
            throw ToolError.executionFailed("File '\(safePath)' does not exist.")
        }

        captureAISnapshot(vaultID: mutation.vaultID, relativePath: safePath, content: current, action: .deleted, toolName: "trash_file", isEncrypted: resolved.isEncrypted)
        try adapter.trashVaultItem(relativePath: safePath)
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: true)

        return .object([
            "relative_path": .string(safePath),
            "trashed": .bool(true)
        ])
    }

    // MARK: - Group 6: Bookmarks / Favorites

    private func handleListBookmarks() throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let visible = adapter.vaultManager.bookmarks.filter { isListablePath($0.relativePath) }
        return .object([
            "count": .int(visible.count),
            "bookmarks": .array(visible.map {
                .object([
                    "relative_path": .string($0.relativePath),
                    "title": .string($0.title)
                ])
            })
        ])
    }

    private func handleSetBookmark(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let bookmarked = args["bookmarked"]?.boolValue else {
            throw ToolError.invalidParams("Missing 'relative_path' or boolean 'bookmarked'.")
        }
        let safePath = try validatePath(rawPath, access: .list)
        if isFileEncrypted(relativePath: safePath) && adapter.appSettings.mcpBridgeSettings.encryptedNotesPolicy == .invisible {
            throw ToolError.permissionDenied("Access denied: '\(safePath)' is not accessible via MCP.")
        }
        let title = ((safePath as NSString).lastPathComponent as NSString).deletingPathExtension
        let currentlyBookmarked = adapter.vaultManager.isBookmarked(relativePath: safePath)
        if currentlyBookmarked != bookmarked {
            adapter.vaultManager.toggleBookmark(relativePath: safePath, title: title)
        }
        return .object([
            "relative_path": .string(safePath),
            "bookmarked": .bool(adapter.vaultManager.isBookmarked(relativePath: safePath))
        ])
    }

    // MARK: - Group 7: Canvas Boards & Sketches

    private func handleReadCanvas(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "read_canvas", isWrite: false)
        let safePath = resolved.path
        let doc = try adapter.vaultManager.readNote(relativePath: safePath)
        guard doc.fileKind == .canvas else {
            throw ToolError.invalidParams("'\(safePath)' is not a .canvas file.")
        }
        let canvas = JSONCanvasCodec.decode(doc.rawText)
        let encodedData = (try? JSONEncoder().encode(canvas)) ?? Data("{}".utf8)
        let jsonValue = (try? JSONDecoder().decode(MCPJSONValue.self, from: encodedData)) ?? .object([:])
        return .object([
            "relative_path": .string(safePath),
            "canvas": jsonValue
        ])
    }

    private func handleEditCanvas(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let op = args["operation"]?.stringValue?.lowercased() else {
            throw ToolError.invalidParams("Missing 'relative_path' or 'operation'.")
        }
        let cleanPathInput = rawPath.lowercased().hasSuffix(".canvas") ? rawPath : "\(rawPath).canvas"
        let resolved = try await resolveNoteAccess(rawPath: cleanPathInput, toolName: "edit_canvas", isWrite: true)
        let safePath = resolved.path

        let destructiveOps = Set(["update_nodes", "remove_nodes", "remove_edges", "replace"])
        if destructiveOps.contains(op) && !adapter.appSettings.mcpBridgeSettings.permissionMode.satisfies(.fullReadWrite) {
            throw ToolError.permissionDenied("Canvas operation '\(op)' requires 'Full Read / Write' permission.")
        }

        let vault = try requireActiveVault()
        adapter.flushDirtyBufferIfNeeded(relativePath: safePath)
        let targetURL = vault.rootURL.appendingPathComponent(safePath)
        let existed = FileManager.default.fileExists(atPath: targetURL.path)

        var canvas: JSONCanvasDocument
        let previousRaw: String?
        if existed {
            previousRaw = try? String(contentsOf: targetURL, encoding: .utf8)
            canvas = JSONCanvasCodec.decode(previousRaw ?? "")
        } else {
            guard op == "create" || op == "replace" else {
                throw ToolError.executionFailed("Canvas '\(safePath)' does not exist. Use operation='create' first.")
            }
            previousRaw = nil
            canvas = JSONCanvasDocument()
        }

        let canvasMapKey = "\(vault.vaultID)::\(safePath)"
        var idMap: [String: String]
        if op == "create" || op == "replace" {
            idMap = [:]
        } else {
            let validNodeIDs = Set(canvas.nodes.map(\.id))
            idMap = (canvasTempIDMaps[canvasMapKey] ?? [:]).filter { validNodeIDs.contains($0.value) }
        }
        var callTempIDMap: [String: String] = [:]
        var createdNodeIDs: [String] = []
        var updatedNodeIDs: [String] = []
        var createdEdgeIDs: [String] = []

        func makeServerCanvasID() -> String {
            String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)).lowercased()
        }

        func parseNode(_ obj: [String: MCPJSONValue], preserveID: Bool) throws -> (JSONCanvasNode, String?) {
            let typeRaw = obj["type"]?.stringValue?.lowercased() ?? "text"
            guard let nodeType = JSONCanvasNodeType(rawValue: typeRaw) else {
                throw ToolError.invalidParams("Invalid canvas node type '\(typeRaw)'.")
            }
            let x = obj["x"]?.doubleValue ?? 0
            let y = obj["y"]?.doubleValue ?? 0
            let w = max(60, obj["width"]?.doubleValue ?? 260)
            let h = max(40, obj["height"]?.doubleValue ?? 140)
            let serverID: String
            if preserveID, let existingID = obj["id"]?.stringValue, !existingID.isEmpty {
                serverID = existingID
            } else {
                serverID = makeServerCanvasID()
            }
            let node = JSONCanvasNode(
                id: serverID,
                type: nodeType,
                x: x,
                y: y,
                width: w,
                height: h,
                color: obj["color"]?.stringValue,
                text: obj["text"]?.stringValue,
                file: obj["file"]?.stringValue,
                subpath: obj["subpath"]?.stringValue,
                url: obj["url"]?.stringValue,
                label: obj["label"]?.stringValue,
                background: obj["background"]?.stringValue,
                backgroundStyle: obj["backgroundStyle"]?.stringValue
            )
            let cleanTempID = obj["temp_id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (node, (cleanTempID?.isEmpty == false) ? cleanTempID : nil)
        }

        func parseEdge(_ obj: [String: MCPJSONValue]) throws -> JSONCanvasEdge {
            guard let rawFrom = obj["fromNode"]?.stringValue,
                  let rawTo = obj["toNode"]?.stringValue else {
                throw ToolError.invalidParams("Canvas edge requires 'fromNode' and 'toNode'.")
            }
            let resolvedFrom = idMap[rawFrom] ?? rawFrom
            let resolvedTo = idMap[rawTo] ?? rawTo
            guard canvas.nodes.contains(where: { $0.id == resolvedFrom }) else {
                throw ToolError.invalidParams("Canvas edge references unknown fromNode '\(rawFrom)' in '\(safePath)'. Pass an existing node ID (from 'created_node_ids'/'temp_id_map' or 'read_canvas') or a 'temp_id' created in this MCP session.")
            }
            guard canvas.nodes.contains(where: { $0.id == resolvedTo }) else {
                throw ToolError.invalidParams("Canvas edge references unknown toNode '\(rawTo)' in '\(safePath)'. Pass an existing node ID (from 'created_node_ids'/'temp_id_map' or 'read_canvas') or a 'temp_id' created in this MCP session.")
            }
            let fromSide = obj["fromSide"]?.stringValue.flatMap(JSONCanvasSide.init(rawValue:))
            let toSide = obj["toSide"]?.stringValue.flatMap(JSONCanvasSide.init(rawValue:))
            let fromEnd = obj["fromEnd"]?.stringValue.flatMap(JSONCanvasEndStyle.init(rawValue:))
            let toEnd = obj["toEnd"]?.stringValue.flatMap(JSONCanvasEndStyle.init(rawValue:)) ?? .arrow
            return JSONCanvasEdge(
                id: makeServerCanvasID(),
                fromNode: resolvedFrom,
                fromSide: fromSide,
                fromEnd: fromEnd,
                toNode: resolvedTo,
                toSide: toSide,
                toEnd: toEnd,
                color: obj["color"]?.stringValue,
                label: obj["label"]?.stringValue
            )
        }

        func appendParsedNodes(from items: [MCPJSONValue]) throws {
            for item in items {
                guard let obj = item.objectValue else { continue }
                let (node, tempID) = try parseNode(obj, preserveID: false)
                if let tempID {
                    idMap[tempID] = node.id
                    callTempIDMap[tempID] = node.id
                }
                createdNodeIDs.append(node.id)
                canvas.nodes.append(node)
            }
        }

        func appendParsedEdges(from items: [MCPJSONValue]) throws {
            for item in items {
                guard let obj = item.objectValue else { continue }
                let edge = try parseEdge(obj)
                createdEdgeIDs.append(edge.id)
                canvas.edges.append(edge)
            }
        }

        switch op {
        case "create":
            if existed {
                throw ToolError.executionFailed("Canvas '\(safePath)' already exists.")
            }
            canvas = JSONCanvasDocument()
            try appendParsedNodes(from: args["nodes"]?.arrayValue ?? [])
            try appendParsedEdges(from: args["edges"]?.arrayValue ?? [])

        case "replace":
            canvas = JSONCanvasDocument()
            try appendParsedNodes(from: args["nodes"]?.arrayValue ?? [])
            try appendParsedEdges(from: args["edges"]?.arrayValue ?? [])

        case "add_nodes":
            try appendParsedNodes(from: args["nodes"]?.arrayValue ?? [])
            try appendParsedEdges(from: args["edges"]?.arrayValue ?? [])

        case "add_edges":
            try appendParsedEdges(from: args["edges"]?.arrayValue ?? [])

        case "update_nodes":
            for item in args["nodes"]?.arrayValue ?? [] {
                guard let obj = item.objectValue,
                      let rawID = (obj["id"]?.stringValue ?? obj["temp_id"]?.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawID.isEmpty else {
                    throw ToolError.invalidParams("Each item in 'nodes' for update_nodes must be an object with 'id' (or session 'temp_id').")
                }
                let targetID = idMap[rawID] ?? rawID
                guard let idx = canvas.nodes.firstIndex(where: { $0.id == targetID }) else {
                    throw ToolError.invalidParams("Canvas node '\(rawID)' was not found in '\(safePath)'. Call 'read_canvas' to inspect existing node IDs.")
                }
                var node = canvas.nodes[idx]
                if let x = obj["x"]?.doubleValue { node.x = x }
                if let y = obj["y"]?.doubleValue { node.y = y }
                if let w = obj["width"]?.doubleValue { node.width = max(60, w) }
                if let h = obj["height"]?.doubleValue { node.height = max(40, h) }
                if let color = obj["color"]?.stringValue { node.color = color }
                if let text = obj["text"]?.stringValue { node.text = text }
                if let file = obj["file"]?.stringValue { node.file = file }
                if let url = obj["url"]?.stringValue { node.url = url }
                if let label = obj["label"]?.stringValue { node.label = label }
                canvas.nodes[idx] = node
                updatedNodeIDs.append(targetID)
            }

        case "remove_nodes":
            let removeSet = Set((args["node_ids"]?.arrayValue ?? []).compactMap(\.stringValue).map { idMap[$0] ?? $0 })
            canvas.nodes.removeAll { removeSet.contains($0.id) }
            canvas.edges.removeAll { removeSet.contains($0.fromNode) || removeSet.contains($0.toNode) }

        case "remove_edges":
            let removeSet = Set((args["edge_ids"]?.arrayValue ?? []).compactMap(\.stringValue))
            canvas.edges.removeAll { removeSet.contains($0.id) }

        default:
            throw ToolError.invalidParams("Unknown canvas operation '\(op)'.")
        }

        let encoded = JSONCanvasCodec.encode(canvas)
        if existed, let previousRaw {
            captureAISnapshot(vaultID: vault.vaultID, relativePath: safePath, content: previousRaw, action: .modified, toolName: "edit_canvas")
        }
        try adapter.vaultManager.writeRawFile(relativePath: safePath, content: encoded, syntax: adapter.appSettings.syntaxExtensions)
        let survivingNodeIDs = Set(canvas.nodes.map(\.id))
        idMap = idMap.filter { survivingNodeIDs.contains($0.value) }
        if idMap.isEmpty {
            canvasTempIDMaps.removeValue(forKey: canvasMapKey)
        } else {
            canvasTempIDMaps[canvasMapKey] = idMap
        }
        if !existed {
            captureAISnapshot(vaultID: vault.vaultID, relativePath: safePath, content: encoded, action: .created, toolName: "edit_canvas")
        }
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "operation": .string(op),
            "node_count": .int(canvas.nodes.count),
            "edge_count": .int(canvas.edges.count),
            "created_node_ids": .array(createdNodeIDs.map { .string($0) }),
            "updated_node_ids": .array(updatedNodeIDs.map { .string($0) }),
            "created_edge_ids": .array(createdEdgeIDs.map { .string($0) }),
            "temp_id_map": .object(callTempIDMap.mapValues { .string($0) })
        ])
    }

    private func handleReadSketch(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "read_sketch", isWrite: false)
        let safePath = resolved.path
        let doc = try adapter.vaultManager.readNote(relativePath: safePath)
        guard doc.fileKind == .sketch else {
            throw ToolError.invalidParams("'\(safePath)' is not a .textrasketch file.")
        }
        let sketch = SketchCodec.decode(doc.rawText)
        let encodedData = (try? JSONEncoder().encode(sketch)) ?? Data("{}".utf8)
        let jsonValue = (try? JSONDecoder().decode(MCPJSONValue.self, from: encodedData)) ?? .object([:])
        return .object([
            "relative_path": .string(safePath),
            "sketch": jsonValue
        ])
    }

    private func handleEditSketch(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let op = args["operation"]?.stringValue?.lowercased() else {
            throw ToolError.invalidParams("Missing 'relative_path' or 'operation'.")
        }
        let cleanPathInput = rawPath.lowercased().hasSuffix(".textrasketch") ? rawPath : "\(rawPath).textrasketch"
        let resolved = try await resolveNoteAccess(rawPath: cleanPathInput, toolName: "edit_sketch", isWrite: true)
        let safePath = resolved.path

        let destructiveOps = Set(["update_elements", "remove_elements", "update_metadata"])
        if destructiveOps.contains(op) && !adapter.appSettings.mcpBridgeSettings.permissionMode.satisfies(.fullReadWrite) {
            throw ToolError.permissionDenied("Sketch operation '\(op)' requires 'Full Read / Write' permission.")
        }

        let vault = try requireActiveVault()
        adapter.flushDirtyBufferIfNeeded(relativePath: safePath)
        let targetURL = vault.rootURL.appendingPathComponent(safePath)
        let existed = FileManager.default.fileExists(atPath: targetURL.path)

        var sketch: SketchDocument
        let previousRaw: String?
        if existed {
            previousRaw = try? String(contentsOf: targetURL, encoding: .utf8)
            sketch = SketchCodec.decode(previousRaw ?? "")
        } else {
            guard op == "create" else {
                throw ToolError.executionFailed("Sketch '\(safePath)' does not exist. Use operation='create' first.")
            }
            previousRaw = nil
            sketch = SketchDocument()
        }

        var createdElementIDs: [String] = []
        var updatedElementIDs: [String] = []

        func parseElement(_ obj: [String: MCPJSONValue]) throws -> SketchElement {
            let kindRaw = obj["kind"]?.stringValue?.lowercased() ?? "rectangle"
            guard let kind = SketchElementKind(rawValue: kindRaw) else {
                throw ToolError.invalidParams("Invalid sketch element kind '\(kindRaw)'.")
            }
            let points: [SketchPoint] = (obj["points"]?.arrayValue ?? []).compactMap { item in
                guard let po = item.objectValue,
                      let px = po["x"]?.doubleValue,
                      let py = po["y"]?.doubleValue else { return nil }
                return SketchPoint(x: px, y: py)
            }
            let elementID = UUID()
            return SketchElement(
                id: elementID,
                kind: kind,
                x: obj["x"]?.doubleValue ?? 0,
                y: obj["y"]?.doubleValue ?? 0,
                width: obj["width"]?.doubleValue ?? 120,
                height: obj["height"]?.doubleValue ?? 80,
                points: points,
                text: obj["text"]?.stringValue,
                strokeColor: obj["strokeColor"]?.stringValue ?? "accent",
                fillColor: obj["fillColor"]?.stringValue,
                strokeWidth: obj["strokeWidth"]?.doubleValue ?? 2.5,
                occlusionIndex: obj["occlusionIndex"]?.intValue,
                occlusionHint: obj["occlusionHint"]?.stringValue
            )
        }

        switch op {
        case "create":
            if existed {
                throw ToolError.executionFailed("Sketch '\(safePath)' already exists.")
            }
            sketch = SketchDocument(
                deckTag: args["deck_tag"]?.stringValue
            )
            if let hideAll = args["occlusion_hide_all"]?.boolValue {
                sketch.occlusionHideAll = hideAll
            }
            for item in args["elements"]?.arrayValue ?? [] {
                guard let obj = item.objectValue else { continue }
                let el = try parseElement(obj)
                createdElementIDs.append(el.id.uuidString)
                sketch.elements.append(el)
            }

        case "add_elements":
            for item in args["elements"]?.arrayValue ?? [] {
                guard let obj = item.objectValue else { continue }
                let el = try parseElement(obj)
                createdElementIDs.append(el.id.uuidString)
                sketch.elements.append(el)
            }

        case "update_elements":
            for item in args["elements"]?.arrayValue ?? [] {
                guard let obj = item.objectValue,
                      let rawID = obj["id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawID.isEmpty else {
                    throw ToolError.invalidParams("Each item in 'elements' for update_elements must be an object with a UUID 'id'.")
                }
                guard let uuid = UUID(uuidString: rawID) else {
                    throw ToolError.invalidParams("Invalid element UUID '\(rawID)' in update_elements.")
                }
                guard let idx = sketch.elements.firstIndex(where: { $0.id == uuid }) else {
                    throw ToolError.invalidParams("Sketch element '\(rawID)' was not found in '\(safePath)'. Call 'read_sketch' to inspect existing element IDs.")
                }
                var el = sketch.elements[idx]
                if let x = obj["x"]?.doubleValue { el.x = x }
                if let y = obj["y"]?.doubleValue { el.y = y }
                if let w = obj["width"]?.doubleValue { el.width = w }
                if let h = obj["height"]?.doubleValue { el.height = h }
                if let text = obj["text"]?.stringValue { el.text = text }
                if let strokeColor = obj["strokeColor"]?.stringValue { el.strokeColor = strokeColor }
                if let fillColor = obj["fillColor"]?.stringValue { el.fillColor = fillColor }
                if let sw = obj["strokeWidth"]?.doubleValue { el.strokeWidth = sw }
                if let oi = obj["occlusionIndex"]?.intValue { el.occlusionIndex = oi }
                if let oh = obj["occlusionHint"]?.stringValue { el.occlusionHint = oh }
                sketch.elements[idx] = el
                updatedElementIDs.append(uuid.uuidString)
            }

        case "remove_elements":
            var removeIDs: [UUID] = []
            for item in args["element_ids"]?.arrayValue ?? [] {
                guard let rawID = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      let uuid = UUID(uuidString: rawID) else {
                    let display = item.stringValue ?? "<non-string>"
                    throw ToolError.invalidParams("Invalid element UUID '\(display)' in remove_elements.")
                }
                removeIDs.append(uuid)
            }
            let removeSet = Set(removeIDs)
            sketch.elements.removeAll { removeSet.contains($0.id) }

        case "update_metadata":
            if let deckTag = args["deck_tag"]?.stringValue {
                sketch.deckTag = deckTag
            }
            if let hideAll = args["occlusion_hide_all"]?.boolValue {
                sketch.occlusionHideAll = hideAll
            }

        default:
            throw ToolError.invalidParams("Unknown sketch operation '\(op)'.")
        }

        let encoded = SketchCodec.encode(sketch)
        if existed, let previousRaw {
            captureAISnapshot(vaultID: vault.vaultID, relativePath: safePath, content: previousRaw, action: .modified, toolName: "edit_sketch")
        }
        try adapter.vaultManager.writeRawFile(relativePath: safePath, content: encoded, syntax: adapter.appSettings.syntaxExtensions)
        if !existed {
            captureAISnapshot(vaultID: vault.vaultID, relativePath: safePath, content: encoded, action: .created, toolName: "edit_sketch")
        }
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "operation": .string(op),
            "element_count": .int(sketch.elements.count),
            "created_element_ids": .array(createdElementIDs.map { .string($0) }),
            "updated_element_ids": .array(updatedElementIDs.map { .string($0) })
        ])
    }

    // MARK: - Group 8: Flashcards

    private func handleCreateFlashcard(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let kind = args["kind"]?.stringValue?.lowercased() else {
            throw ToolError.invalidParams("Missing 'relative_path' or 'kind'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "create_flashcard", isWrite: true)
        let safePath = resolved.path
        let mutation = try prepareWriteMutation(relativePath: safePath)
        guard mutation.existed else {
            throw ToolError.executionFailed("Note '\(safePath)' does not exist.")
        }

        let current = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let cardSyntax: String
        switch kind {
        case "singleline":
            guard let front = args["front"]?.stringValue, let back = args["back"]?.stringValue,
                  !front.isEmpty, !back.isEmpty else {
                throw ToolError.invalidParams("'singleLine' flashcard requires non-empty 'front' and 'back'.")
            }
            cardSyntax = "\(front) :: \(back)"
        case "multiline":
            guard let front = args["front"]?.stringValue, let back = args["back"]?.stringValue,
                  !front.isEmpty, !back.isEmpty else {
                throw ToolError.invalidParams("'multiLine' flashcard requires non-empty 'front' and 'back'.")
            }
            cardSyntax = "\(front)\n:::\n\(back)"
        case "cloze":
            guard let cloze = args["cloze_text"]?.stringValue, cloze.contains("{{c") else {
                throw ToolError.invalidParams("'cloze' flashcard requires 'cloze_text' with {{c1::...}} syntax.")
            }
            cardSyntax = cloze
        default:
            throw ToolError.invalidParams("Invalid flashcard kind '\(kind)'. Use singleLine, multiLine, or cloze.")
        }

        let rawDeckTag = args["deck_tag"]?.stringValue ?? "flashcards"
        let resolvedDeckTag = SpacedRepetitionEngine.normalizedDeckTag(rawDeckTag)
        let updated = SpacedRepetitionEngine.appendFlashcard(to: current, cardSyntax: cardSyntax, deckTag: resolvedDeckTag)

        captureAISnapshot(vaultID: mutation.vaultID, relativePath: safePath, content: current, action: .modified, toolName: "create_flashcard", isEncrypted: resolved.isEncrypted)
        try writeNoteContentForMCP(path: safePath, plaintext: updated, session: resolved.encryptionSession)
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "kind": .string(kind),
            "deck_tag": .string(resolvedDeckTag),
            "appended": .bool(true)
        ])
    }

    // MARK: - Group 9: Web Clipper

    private func handleClipWebPage(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let clipperDefaults = adapter.appSettings.webClipperSettings
        let mode: WebClipperMode
        if let rawMode = args["mode"]?.stringValue {
            switch rawMode {
            case "pureMarkdown": mode = .pureMarkdown
            case "richHTML", "rich_html": mode = .richHTML
            default: mode = .textraEnhanced
            }
        } else {
            mode = clipperDefaults.defaultMode
        }

        let includeFrontmatter = args["include_frontmatter"]?.boolValue ?? clipperDefaults.includeFrontmatter
        let downloadImages = args["download_images"]?.boolValue ?? clipperDefaults.downloadImagesLocally
        let rawFolder = args["folder"]?.stringValue ?? clipperDefaults.targetFolder
        let cleanFolder = rawFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))

        let htmlString: String
        let resolvedSourceURL: URL?

        if let rawHTML = args["html"]?.stringValue, !rawHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            htmlString = rawHTML
            resolvedSourceURL = args["url"]?.stringValue.flatMap(URL.init(string:))
        } else if let rawURLString = args["url"]?.stringValue, let parsedURL = URL(string: rawURLString.trimmingCharacters(in: .whitespacesAndNewlines)) {
            if case .failure(let guardErr) = MCPPathGuard.validatePublicWebURL(parsedURL) {
                throw ToolError.permissionDenied(guardErr.localizedDescription)
            }
            let (data, finalURL) = try await adapter.fetchPublicURL(parsedURL, maxBytes: 5 * 1024 * 1024)
            guard let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                throw ToolError.executionFailed("Could not decode HTML response as UTF-8 text.")
            }
            htmlString = decoded
            resolvedSourceURL = finalURL
        } else {
            throw ToolError.invalidParams("Provide either a public 'url' or raw 'html'.")
        }

        let result = WebClipperEngine.convert(
            html: htmlString,
            sourceURL: resolvedSourceURL,
            mode: mode,
            includeFrontmatter: includeFrontmatter
        )

        let desiredTitle = args["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeStem = WebClipperEngine.sanitizeFilename((desiredTitle?.isEmpty == false) ? desiredTitle! : result.title)
        let candidateFilename = "\(safeStem).md"
        let proposedPath = cleanFolder.isEmpty ? candidateFilename : "\(cleanFolder)/\(candidateFilename)"
        let safePath = try await resolveNoteAccess(rawPath: proposedPath, toolName: "clip_web_page", isWrite: true).path
        let vault = try requireActiveVault()

        var finalMarkdown = result.markdown
        var savedImageCount = 0

        if downloadImages && !result.images.isEmpty {
            let assetsFolder = cleanFolder.isEmpty ? "Assets" : "\(cleanFolder)/Assets"
            if case .success = MCPPathGuard.validateRelativePath(
                assetsFolder,
                isWrite: true,
                allowFolderTarget: true,
                vaultRootURL: vault.rootURL,
                vaultID: vault.vaultID.uuidString,
                visibilityConfig: adapter.vaultManager.visibilityConfig,
                mcpSettings: adapter.appSettings.mcpBridgeSettings
            ) {
                let assetsDirURL = vault.rootURL.appendingPathComponent(assetsFolder, isDirectory: true)
                try? FileManager.default.createDirectory(at: assetsDirURL, withIntermediateDirectories: true)

                for (idx, img) in result.images.prefix(12).enumerated() {
                    guard let imgURL = URL(string: img.originalURLString),
                          case .success = MCPPathGuard.validatePublicWebURL(imgURL),
                          let (imgData, _) = try? await adapter.fetchPublicURL(imgURL, maxBytes: 5 * 1024 * 1024),
                          !imgData.isEmpty else {
                        continue
                    }
                    let ext = imgURL.pathExtension.isEmpty ? "png" : imgURL.pathExtension.lowercased()
                    let imgFilename = "\(safeStem) - \(idx + 1).\(ext)"
                    let imgRelPath = "\(assetsFolder)/\(imgFilename)"
                    let imgFileURL = vault.rootURL.appendingPathComponent(imgRelPath)
                    if (try? imgData.write(to: imgFileURL, options: .atomic)) != nil {
                        finalMarkdown = finalMarkdown.replacingOccurrences(of: img.originalURLString, with: imgFilename)
                        savedImageCount += 1
                    }
                }
            }
        }

        // Disambiguate if a file with that name already exists.
        var uniqueRelPath = safePath
        var suffix = 2
        while FileManager.default.fileExists(atPath: vault.rootURL.appendingPathComponent(uniqueRelPath).path) {
            let altName = "\(safeStem) \(suffix).md"
            let candidate = cleanFolder.isEmpty ? altName : "\(cleanFolder)/\(altName)"
            uniqueRelPath = try validatePath(candidate, isWrite: true)
            suffix += 1
        }

        try adapter.vaultManager.writeRawFile(
            relativePath: uniqueRelPath,
            content: finalMarkdown,
            syntax: adapter.appSettings.syntaxExtensions
        )
        captureAISnapshot(vaultID: vault.vaultID, relativePath: uniqueRelPath, content: finalMarkdown, action: .created, toolName: "clip_web_page")
        adapter.didMutateVaultFile(relativePath: uniqueRelPath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(uniqueRelPath),
            "title": .string(result.title),
            "mode": .string(mode.rawValue),
            "source_url": result.sourceURL.map { .string($0) } ?? .null,
            "downloaded_images": .int(savedImageCount),
            "bytes": .int(finalMarkdown.utf8.count)
        ])
    }

    // MARK: - Helpers

    private func appendMarkdownContent(_ extra: String, to existing: String, underHeading: String?) -> (content: String, matchedHeading: Bool) {
        let trimmedExtra = extra.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedExtra.isEmpty else { return (existing, false) }

        if let heading = underHeading?.trimmingCharacters(in: .whitespacesAndNewlines), !heading.isEmpty {
            var lines = existing.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            let normalizedTarget = heading.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
            if let headingIdx = lines.firstIndex(where: { line in
                let t = line.trimmingCharacters(in: .whitespaces)
                guard t.hasPrefix("#") else { return false }
                let stripped = t.drop(while: { $0 == "#" || $0 == " " }).trimmingCharacters(in: .whitespaces).lowercased()
                return stripped == normalizedTarget
            }) {
                var insertIdx = headingIdx + 1
                while insertIdx < lines.count {
                    let nextTrim = lines[insertIdx].trimmingCharacters(in: .whitespaces)
                    if nextTrim.hasPrefix("#") { break }
                    insertIdx += 1
                }
                while insertIdx > headingIdx + 1 && lines[insertIdx - 1].trimmingCharacters(in: .whitespaces).isEmpty {
                    insertIdx -= 1
                }
                lines.insert(trimmedExtra, at: insertIdx)
                let afterIdx = insertIdx + 1
                if afterIdx < lines.count,
                   lines[afterIdx].trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                    lines.insert("", at: afterIdx)
                }
                return (lines.joined(separator: "\n"), true)
            }
        }

        var body = existing
        if !body.isEmpty && !body.hasSuffix("\n") {
            body += "\n"
        }
        if !body.isEmpty && !body.hasSuffix("\n\n") {
            body += "\n"
        }
        return (body + trimmedExtra + "\n", false)
    }

    // MARK: - Group 10: Extended Vault, Properties, Kanban, Flashcards, Graph, OCR, Navigation & Safe Recovery

    private func handleListFolders(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let parentFilter: String?
        if let rawParent = args["parent_folder"]?.stringValue,
           !rawParent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parentFilter = try validatePath(rawParent, access: .list, allowFolderTarget: true)
        } else {
            parentFilter = nil
        }

        var folders: [String] = []
        func walk(_ nodes: [VaultNode]) {
            for node in nodes where node.kind == .folder {
                if isListablePath(node.relativePath) {
                    if let parentFilter {
                        if node.relativePath == parentFilter || node.relativePath.hasPrefix(parentFilter + "/") {
                            folders.append(node.relativePath)
                        }
                    } else {
                        folders.append(node.relativePath)
                    }
                    if let children = node.children {
                        walk(children)
                    }
                }
            }
        }
        walk(adapter.vaultManager.rootNodes)
        let sorted = folders.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return .object([
            "count": .int(sorted.count),
            "folders": .array(sorted.map { .string($0) })
        ])
    }

    private func handleCreateFolder(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["folder_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'folder_path'.")
        }
        let safeFolder = try await resolveNoteAccess(
            rawPath: rawPath,
            toolName: "create_folder",
            isWrite: true,
            allowFolderTarget: true
        ).path
        let vault = try requireActiveVault()
        let dirURL = vault.rootURL.appendingPathComponent(safeFolder, isDirectory: true)
        let existed = FileManager.default.fileExists(atPath: dirURL.path)
        if !existed {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            adapter.vaultManager.refreshTreeAndIndex(syntax: adapter.appSettings.syntaxExtensions)
        }
        return .object([
            "folder_path": .string(safeFolder),
            "created": .bool(!existed),
            "already_existed": .bool(existed)
        ])
    }

    private func handleDeleteEmptyFolder(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["folder_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'folder_path'.")
        }
        let safeFolder = try await resolveNoteAccess(
            rawPath: rawPath,
            toolName: "delete_empty_folder",
            isWrite: true,
            allowFolderTarget: true
        ).path
        let vault = try requireActiveVault()
        let dirURL = vault.rootURL.appendingPathComponent(safeFolder, isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dirURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw ToolError.executionFailed("Folder '\(safeFolder)' does not exist.")
        }
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: dirURL.path))?.filter { $0 != ".DS_Store" } ?? []
        guard contents.isEmpty else {
            throw ToolError.invalidParams("Folder '\(safeFolder)' is not empty (\(contents.count) item(s) inside).")
        }
        try adapter.trashVaultItem(relativePath: safeFolder)
        return .object([
            "folder_path": .string(safeFolder),
            "trashed": .bool(true)
        ])
    }

    private func handleOpenNote(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let safePath = try validatePath(rawPath, access: .list)
        if isFileEncrypted(relativePath: safePath) && adapter.appSettings.mcpBridgeSettings.encryptedNotesPolicy == .invisible {
            throw ToolError.permissionDenied("Access denied: '\(safePath)' is not accessible via MCP.")
        }
        let vault = try requireActiveVault()
        let targetURL = vault.rootURL.appendingPathComponent(safePath)
        guard FileManager.default.fileExists(atPath: targetURL.path) else {
            throw ToolError.executionFailed("File '\(safePath)' does not exist.")
        }
        let lineNumber = args["line_number"]?.intValue
        let opened = adapter.openFileInEditor(relativePath: safePath, lineNumber: lineNumber)
        return .object([
            "relative_path": .string(safePath),
            "line_number": lineNumber.map { .int($0) } ?? .null,
            "opened": .bool(opened)
        ])
    }

    private func handleUpdateProperties(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let setMap = args["set"]?.objectValue ?? [:]
        let removeList = (args["remove"]?.arrayValue ?? []).compactMap(\.stringValue)
        guard !setMap.isEmpty || !removeList.isEmpty else {
            throw ToolError.invalidParams("Provide 'set' and/or 'remove' properties.")
        }

        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "update_properties", isWrite: true)
        let safePath = resolved.path
        let doc = try adapter.vaultManager.readNote(relativePath: safePath)
        guard doc.fileKind == .markdown else {
            throw ToolError.invalidParams("'\(safePath)' is not a Markdown note.")
        }

        let mutation = try prepareWriteMutation(relativePath: safePath)
        guard mutation.existed else {
            throw ToolError.executionFailed("Note '\(safePath)' does not exist.")
        }

        let currentText = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        let (updatedText, finalProps) = try applyYAMLPropertyEdits(to: currentText, set: setMap, remove: removeList)
        captureAISnapshot(vaultID: mutation.vaultID, relativePath: safePath, content: currentText, action: .modified, toolName: "update_properties", isEncrypted: resolved.isEncrypted)
        try writeNoteContentForMCP(path: safePath, plaintext: updatedText, session: resolved.encryptionSession)
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "property_count": .int(finalProps.count),
            "properties": .array(finalProps.map {
                .object(["key": .string($0.key), "value": .string($0.value)])
            })
        ])
    }

    private func handleReadKanban(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue else {
            throw ToolError.invalidParams("Missing 'relative_path'.")
        }
        let resolved = try await resolveNoteAccess(rawPath: rawPath, toolName: "read_kanban", isWrite: false)
        let safePath = resolved.path
        let rawText = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
        guard KanbanEngine.isKanbanDocument(rawText) else {
            throw ToolError.invalidParams("'\(safePath)' is not a Kanban board (missing 'kanban-plugin: board' frontmatter).")
        }
        let board = KanbanEngine.parse(rawText)
        return .object([
            "relative_path": .string(safePath),
            "column_count": .int(board.columns.count),
            "columns": encodeKanbanColumns(board.columns)
        ])
    }

    private func handleEditKanban(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let op = args["operation"]?.stringValue?.lowercased() else {
            throw ToolError.invalidParams("Missing 'relative_path' or 'operation'.")
        }
        let cleanInput = rawPath.lowercased().hasSuffix(".md") ? rawPath : "\(rawPath).md"
        let resolved = try await resolveNoteAccess(rawPath: cleanInput, toolName: "edit_kanban", isWrite: true)
        let safePath = resolved.path

        let fullWriteOps = Set(["move_card", "toggle_card", "update_card", "delete_card", "rename_column", "delete_column"])
        if fullWriteOps.contains(op) && !adapter.appSettings.mcpBridgeSettings.permissionMode.satisfies(.fullReadWrite) {
            throw ToolError.permissionDenied("Kanban operation '\(op)' requires 'Full Read / Write' permission.")
        }

        let vault = try requireActiveVault()
        adapter.flushDirtyBufferIfNeeded(relativePath: safePath)
        let targetURL = vault.rootURL.appendingPathComponent(safePath)
        let existed = FileManager.default.fileExists(atPath: targetURL.path)

        var board: KanbanBoard
        let previousPlaintext: String?
        if existed {
            previousPlaintext = try readNoteContentForMCP(path: safePath, session: resolved.encryptionSession)
            if op == "create" {
                throw ToolError.executionFailed("Kanban note '\(safePath)' already exists.")
            }
            board = KanbanEngine.parse(previousPlaintext ?? "")
        } else {
            guard op == "create" else {
                throw ToolError.executionFailed("Kanban note '\(safePath)' does not exist. Use operation='create' first.")
            }
            previousPlaintext = nil
            let columnNames = (args["columns"]?.arrayValue ?? []).compactMap(\.stringValue).filter { !$0.isEmpty }
            let resolvedNames = columnNames.isEmpty ? ["To Do", "In Progress", "Done"] : columnNames
            board = KanbanBoard(columns: resolvedNames.map { KanbanColumn(title: $0) })
        }

        func requireCardExists(_ uuid: UUID, rawID: String) throws {
            let exists = board.columns.contains { col in
                col.cards.contains { $0.id == uuid }
            }
            guard exists else {
                throw ToolError.invalidParams("Kanban card '\(rawID)' was not found on '\(safePath)'.")
            }
        }

        switch op {
        case "create":
            break
        case "add_column":
            guard let title = args["column_title"]?.stringValue, !title.isEmpty else {
                throw ToolError.invalidParams("'add_column' requires 'column_title'.")
            }
            KanbanEngine.addColumn(title: title, in: &board)
        case "rename_column":
            guard let oldTitle = args["column_title"]?.stringValue,
                  let newTitle = args["new_column_title"]?.stringValue,
                  let col = board.columns.first(where: { $0.title.caseInsensitiveCompare(oldTitle) == .orderedSame }) else {
                throw ToolError.invalidParams("'rename_column' requires valid 'column_title' and 'new_column_title'.")
            }
            KanbanEngine.renameColumn(columnID: col.id, title: newTitle, in: &board)
        case "delete_column":
            guard let colTitle = args["column_title"]?.stringValue,
                  let col = board.columns.first(where: { $0.title.caseInsensitiveCompare(colTitle) == .orderedSame }) else {
                throw ToolError.invalidParams("'delete_column' requires an existing 'column_title'.")
            }
            KanbanEngine.deleteColumn(columnID: col.id, in: &board)
        case "add_card":
            guard let cardTitle = args["card_title"]?.stringValue, !cardTitle.isEmpty,
                  let colTitle = args["column_title"]?.stringValue,
                  let col = board.columns.first(where: { $0.title.caseInsensitiveCompare(colTitle) == .orderedSame }) else {
                throw ToolError.invalidParams("'add_card' requires 'card_title' and an existing 'column_title'.")
            }
            KanbanEngine.addCard(title: cardTitle, toColumnID: col.id, in: &board)
        case "move_card":
            guard let cardIDRaw = args["card_id"]?.stringValue,
                  let cardUUID = UUID(uuidString: cardIDRaw),
                  let destTitle = args["target_column_title"]?.stringValue,
                  let destCol = board.columns.first(where: { $0.title.caseInsensitiveCompare(destTitle) == .orderedSame }) else {
                throw ToolError.invalidParams("'move_card' requires valid 'card_id' and existing 'target_column_title'.")
            }
            try requireCardExists(cardUUID, rawID: cardIDRaw)
            KanbanEngine.moveCard(cardID: cardUUID, toColumnID: destCol.id, atIndex: args["target_index"]?.intValue, in: &board)
        case "toggle_card":
            guard let cardIDRaw = args["card_id"]?.stringValue,
                  let cardUUID = UUID(uuidString: cardIDRaw) else {
                throw ToolError.invalidParams("'toggle_card' requires valid 'card_id'.")
            }
            try requireCardExists(cardUUID, rawID: cardIDRaw)
            KanbanEngine.toggleCard(cardID: cardUUID, in: &board)
        case "update_card":
            guard let cardIDRaw = args["card_id"]?.stringValue,
                  let cardUUID = UUID(uuidString: cardIDRaw),
                  let newTitle = args["card_title"]?.stringValue else {
                throw ToolError.invalidParams("'update_card' requires valid 'card_id' and 'card_title'.")
            }
            try requireCardExists(cardUUID, rawID: cardIDRaw)
            KanbanEngine.updateCardTitle(cardID: cardUUID, title: newTitle, in: &board)
        case "delete_card":
            guard let cardIDRaw = args["card_id"]?.stringValue,
                  let cardUUID = UUID(uuidString: cardIDRaw) else {
                throw ToolError.invalidParams("'delete_card' requires valid 'card_id'.")
            }
            try requireCardExists(cardUUID, rawID: cardIDRaw)
            KanbanEngine.deleteCard(cardID: cardUUID, in: &board)
        default:
            throw ToolError.invalidParams("Unknown Kanban operation '\(op)'.")
        }

        let serialized = KanbanEngine.serialize(board)
        let reparsedBoard = KanbanEngine.parse(serialized)
        if existed, let previousPlaintext {
            captureAISnapshot(vaultID: vault.vaultID, relativePath: safePath, content: previousPlaintext, action: .modified, toolName: "edit_kanban", isEncrypted: resolved.isEncrypted)
        }
        try writeNoteContentForMCP(path: safePath, plaintext: serialized, session: resolved.encryptionSession)
        if !existed {
            captureAISnapshot(vaultID: vault.vaultID, relativePath: safePath, content: serialized, action: .created, toolName: "edit_kanban", isEncrypted: resolved.isEncrypted)
        }
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "operation": .string(op),
            "columns": encodeKanbanColumns(reparsedBoard.columns)
        ])
    }

    private func handleListFlashcards(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let dueOnly = args["due_only"]?.boolValue ?? false
        let deckFilter = args["deck_tag"]?.stringValue?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
        let limit = min(max(args["limit"]?.intValue ?? 100, 1), 300)

        let cards = allVisibleFlashcards()
        let store = adapter.spacedRepetitionStore
        let now = Date()
        let iso = ISO8601DateFormatter()

        var deckTotals: [String: Int] = [:]
        var deckDueCounts: [String: Int] = [:]
        for card in cards {
            deckTotals[card.deckTag, default: 0] += 1
            if store.state(for: card).nextReviewDate <= now {
                deckDueCounts[card.deckTag, default: 0] += 1
            }
        }

        let filtered = cards.filter { card in
            if let deckFilter, !deckFilter.isEmpty {
                let lowerDeck = card.deckTag.lowercased()
                let matchesExact = (lowerDeck == deckFilter)
                let matchesSuffix = lowerDeck.hasSuffix("/\(deckFilter)")
                let matchesPrefix = lowerDeck.hasPrefix("\(deckFilter)/")
                if !(matchesExact || matchesSuffix || matchesPrefix) {
                    return false
                }
            }
            if dueOnly && store.state(for: card).nextReviewDate > now {
                return false
            }
            return true
        }

        let sliced = filtered.prefix(limit)
        let cardPayloads = sliced.map { card -> MCPJSONValue in
            let st = store.state(for: card)
            let isDue = st.nextReviewDate <= now
            return .object([
                "card_id": .string(card.id),
                "source_path": .string(card.sourcePath),
                "deck_tag": .string(card.deckTag),
                "question": .string(card.question),
                "answer": .string(card.answer),
                "is_due": .bool(isDue),
                "repetitions": .int(st.repetitions),
                "interval_days": .int(st.intervalDays),
                "ease_factor": .double(st.easeFactor),
                "next_review_date": st.nextReviewDate == Date.distantPast ? .null : .string(iso.string(from: st.nextReviewDate))
            ])
        }

        return .object([
            "total_cards": .int(cards.count),
            "matching_count": .int(filtered.count),
            "decks": .array(deckTotals.keys.sorted().map { deck in
                .object([
                    "deck_tag": .string(deck),
                    "total": .int(deckTotals[deck] ?? 0),
                    "due": .int(deckDueCounts[deck] ?? 0)
                ])
            }),
            "cards": .array(cardPayloads)
        ])
    }

    private func handleReviewFlashcard(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        guard let cardID = args["card_id"]?.stringValue,
              let ratingRaw = args["rating"]?.stringValue?.lowercased(),
              let rating = SM2Rating(rawValue: ratingRaw) else {
            throw ToolError.invalidParams("Missing valid 'card_id' or 'rating' (again/hard/good/easy).")
        }

        let cards = allVisibleFlashcards()
        guard let card = cards.first(where: { $0.id == cardID }) else {
            throw ToolError.executionFailed("Flashcard '\(cardID)' was not found in visible vault files.")
        }

        let updated = adapter.spacedRepetitionStore.recordReview(card: card, rating: rating)
        let iso = ISO8601DateFormatter()
        return .object([
            "card_id": .string(card.id),
            "rating": .string(rating.rawValue),
            "repetitions": .int(updated.repetitions),
            "interval_days": .int(updated.intervalDays),
            "ease_factor": .double(updated.easeFactor),
            "next_review_date": .string(iso.string(from: updated.nextReviewDate))
        ])
    }

    private func handleListRecoverySnapshots(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        let vault = try requireActiveVault()
        let aiOnly = args["ai_only"]?.boolValue ?? true
        let limit = min(max(args["limit"]?.intValue ?? 50, 1), 200)
        let iso = ISO8601DateFormatter()

        let snapshots: [FileSnapshot]
        if let rawPath = args["relative_path"]?.stringValue, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let safePath = try await resolveNoteAccess(rawPath: rawPath, toolName: "list_recovery_snapshots", isWrite: false).path
            let list = adapter.vaultManager.recoveryStore.listSnapshots(vaultID: vault.vaultID, relativePath: safePath)
            snapshots = aiOnly ? list.filter { $0.origin == .ai } : list
        } else {
            let paths = adapter.vaultManager.recoveryStore.listNotesWithSnapshots(vaultID: vault.vaultID)
                .filter { isReadablePath($0) }
            var combined: [FileSnapshot] = []
            for p in paths {
                let items = adapter.vaultManager.recoveryStore.listSnapshots(vaultID: vault.vaultID, relativePath: p)
                combined.append(contentsOf: aiOnly ? items.filter { $0.origin == .ai } : items)
            }
            snapshots = combined.sorted { $0.capturedAt > $1.capturedAt }
        }

        let sliced = snapshots.prefix(limit)
        return .object([
            "count": .int(sliced.count),
            "snapshots": .array(sliced.map { snap in
                let stem = snap.fileURL.deletingPathExtension().lastPathComponent
                return .object([
                    "snapshot_id": .string(stem),
                    "relative_path": .string(snap.relativePath),
                    "origin": .string(snap.origin.rawValue),
                    "action": .string(snap.action.rawValue),
                    "label": snap.label.map { .string($0) } ?? .null,
                    "captured_at": .string(iso.string(from: snap.capturedAt)),
                    "byte_size": .int(snap.byteSize)
                ])
            })
        ])
    }

    private func handleRestoreSnapshot(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        guard let rawPath = args["relative_path"]?.stringValue,
              let snapshotID = args["snapshot_id"]?.stringValue,
              !snapshotID.isEmpty else {
            throw ToolError.invalidParams("Missing 'relative_path' or 'snapshot_id'.")
        }
        let safePath = try await resolveNoteAccess(rawPath: rawPath, toolName: "restore_snapshot", isWrite: true).path
        let vault = try requireActiveVault()

        let snapshots = adapter.vaultManager.recoveryStore.listSnapshots(vaultID: vault.vaultID, relativePath: safePath)
        guard let targetSnapshot = snapshots.first(where: { $0.fileURL.deletingPathExtension().lastPathComponent == snapshotID }) else {
            throw ToolError.executionFailed("Snapshot '\(snapshotID)' for '\(safePath)' was not found.")
        }

        // Always flush open buffer and capture pre-restore state as a new snapshot before overwriting or trashing.
        adapter.flushDirtyBufferIfNeeded(relativePath: safePath)
        let targetURL = vault.rootURL.appendingPathComponent(safePath)
        if FileManager.default.fileExists(atPath: targetURL.path),
           let currentContent = try? String(contentsOf: targetURL, encoding: .utf8) {
            adapter.vaultManager.recoveryStore.captureSnapshotIfNeeded(
                vaultID: vault.vaultID,
                relativePath: safePath,
                content: currentContent,
                force: true,
                origin: .ai,
                action: targetSnapshot.action == .created ? .deleted : .modified,
                label: "MCP · before restore_snapshot (\(snapshotID))"
            )
        }

        if targetSnapshot.action == .created {
            guard adapter.appSettings.mcpBridgeSettings.allowTrashDeletion else {
                throw ToolError.permissionDenied("Reverting an AI-created file moves it to Trash, which requires 'Allow moving files to Trash' enabled.")
            }
            if FileManager.default.fileExists(atPath: targetURL.path) {
                try adapter.trashVaultItem(relativePath: safePath)
                adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: true)
            }
            return .object([
                "relative_path": .string(safePath),
                "restored_snapshot_id": .string(snapshotID),
                "action_taken": .string("trashed_created_file")
            ])
        }

        let restoredText = try adapter.vaultManager.recoveryStore.readSnapshot(targetSnapshot)
        try adapter.vaultManager.writeRawFile(relativePath: safePath, content: restoredText, syntax: adapter.appSettings.syntaxExtensions)
        adapter.didMutateVaultFile(relativePath: safePath, newRelativePath: nil, deleted: false)

        return .object([
            "relative_path": .string(safePath),
            "restored_snapshot_id": .string(snapshotID),
            "action_taken": .string("restored_content"),
            "bytes": .int(restoredText.utf8.count)
        ])
    }

    private func handleGetGraphStats(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        let limit = min(max(args["limit"]?.intValue ?? 25, 1), 100)

        let filter = GraphFilterOptions(showOrphans: true, showUnresolved: true)
        let graph = KnowledgeGraphEngine.buildGlobalGraph(from: adapter.vaultManager.linkIndex, filter: filter)

        let visibleNodes = graph.nodes.filter { node in
            guard let path = node.relativePath else { return true }
            return isReadablePath(path)
        }
        let visibleIDs = Set(visibleNodes.map(\.id))
        let visibleEdges = graph.edges.filter { visibleIDs.contains($0.sourceID) && visibleIDs.contains($0.targetID) }

        let resolvedNodes = visibleNodes.filter { !$0.isUnresolved }
        let unresolvedNodes = visibleNodes.filter(\.isUnresolved)
        let orphans = resolvedNodes
            .filter(\.isOrphan)
            .compactMap(\.relativePath)
            .sorted()
        let topHubs = resolvedNodes
            .sorted { lhs, rhs in
                if lhs.degree != rhs.degree { return lhs.degree > rhs.degree }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            .prefix(limit)

        return .object([
            "resolved_note_count": .int(resolvedNodes.count),
            "edge_count": .int(visibleEdges.count),
            "orphan_count": .int(orphans.count),
            "orphan_notes": .array(orphans.prefix(limit).map { .string($0) }),
            "top_hubs": .array(topHubs.map { node in
                .object([
                    "relative_path": node.relativePath.map { .string($0) } ?? .null,
                    "title": .string(node.title),
                    "degree": .int(node.degree)
                ])
            }),
            "unresolved_count": .int(unresolvedNodes.count),
            "unresolved_targets": .array(unresolvedNodes.prefix(limit).map {
                .object(["target": .string($0.title), "in_degree": .int($0.degree)])
            })
        ])
    }

    private func handleSearchOCR(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        _ = try requireActiveVault()
        guard let query = args["query"]?.stringValue, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError.invalidParams("Missing non-empty 'query'.")
        }
        let isRegex = args["is_regex"]?.boolValue ?? false
        let caseSensitive = args["case_sensitive"]?.boolValue ?? false
        let limit = min(max(args["limit"]?.intValue ?? 25, 1), 100)

        let hits = adapter.ocrIndex.search(query: query, isRegex: isRegex, caseSensitive: caseSensitive)
            .filter { isReadablePath($0.relativePath) }
            .prefix(limit)

        return .object([
            "count": .int(hits.count),
            "hits": .array(hits.map { hit in
                .object([
                    "relative_path": .string(hit.relativePath),
                    "page_number": hit.pageNumber.map { .int($0) } ?? .null,
                    "snippet": .string(hit.snippet),
                    "score": .int(hit.matchScore)
                ])
            })
        ])
    }

    // MARK: - Group 11: Grep, Sources & App UI / Safe Settings Control

    private func handleGrepVault(_ args: [String: MCPJSONValue]) async throws -> MCPJSONValue {
        let vault = try requireActiveVault()
        guard let pattern = args["pattern"]?.stringValue, !pattern.isEmpty else {
            throw ToolError.invalidParams("Missing non-empty 'pattern'.")
        }
        let isRegex = args["is_regex"]?.boolValue ?? false
        let caseSensitive = args["case_sensitive"]?.boolValue ?? false
        let contextLines = max(0, min(5, args["context_lines"]?.intValue ?? 0))
        let maxMatches = max(1, min(200, args["max_matches"]?.intValue ?? 50))
        let maxMatchesPerFile = max(1, min(100, args["max_matches_per_file"]?.intValue ?? 20))

        let compiledRegex: NSRegularExpression?
        if isRegex {
            do {
                compiledRegex = try MCPNoteReaderEngine.compileRegex(pattern: pattern, caseSensitive: caseSensitive)
            } catch let readerErr as MCPNoteReaderEngine.ReaderError {
                throw ToolError.invalidParams(readerErr.localizedDescription)
            }
        } else {
            compiledRegex = nil
        }

        let targetFiles: [(path: String, session: UnlockedNoteSession?)]
        if let rawSinglePath = args["relative_path"]?.stringValue,
           !rawSinglePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let resolved = try await resolveNoteAccess(rawPath: rawSinglePath, toolName: "grep_vault", isWrite: false)
            targetFiles = [(resolved.path, resolved.encryptionSession)]
        } else {
            let folderPrefix: String?
            if let rawFolder = args["folder"]?.stringValue,
               !rawFolder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                folderPrefix = try validatePath(rawFolder, isWrite: false, allowFolderTarget: true)
            } else {
                folderPrefix = nil
            }
            let textExtensions: Set<String> = ["md", "markdown", "txt", "canvas", "textrasketch"]
            targetFiles = adapter.vaultManager.allRelativeFilePaths()
                .filter { relPath in
                    let ext = (relPath as NSString).pathExtension.lowercased()
                    guard textExtensions.contains(ext), isReadablePath(relPath) else { return false }
                    if let folderPrefix {
                        return relPath == folderPrefix || relPath.hasPrefix(folderPrefix + "/")
                    }
                    return true
                }
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
                .map { ($0, nil) }
        }

        let maxFileBytes = 5 * 1024 * 1024
        var allMatches: [MCPNoteReaderEngine.GrepMatch] = []
        var truncated = false
        var scannedFileCount = 0

        for target in targetFiles {
            let relPath = target.path
            if allMatches.count >= maxMatches {
                truncated = true
                break
            }
            let fileURL = vault.rootURL.appendingPathComponent(relPath)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
               let fileSize = attrs[.size] as? Int,
               fileSize > maxFileBytes {
                continue
            }
            let content: String
            if let session = target.session {
                guard let decrypted = try? readNoteContentForMCP(path: relPath, session: session) else { continue }
                content = decrypted
            } else {
                guard let raw = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
                content = raw
            }
            scannedFileCount += 1
            let remaining = maxMatches - allMatches.count
            let perFileLimit = min(remaining, maxMatchesPerFile)
            let fileHits = MCPNoteReaderEngine.grepLines(
                in: content,
                relativePath: relPath,
                pattern: pattern,
                regex: compiledRegex,
                caseSensitive: caseSensitive,
                contextLines: contextLines,
                maxMatches: perFileLimit
            )
            allMatches.append(contentsOf: fileHits)
            if fileHits.count == maxMatchesPerFile && allMatches.count < maxMatches {
                // Keep scanning other files, but record that per-file hits were capped.
                truncated = true
            }
        }

        return .object([
            "pattern": .string(pattern),
            "is_regex": .bool(isRegex),
            "case_sensitive": .bool(caseSensitive),
            "scanned_files": .int(scannedFileCount),
            "match_count": .int(allMatches.count),
            "truncated": .bool(truncated),
            "matches": .array(allMatches.map { hit in
                var obj: [String: MCPJSONValue] = [
                    "relative_path": .string(hit.relativePath),
                    "line_number": .int(hit.lineNumber),
                    "line_text": .string(hit.lineText)
                ]
                if contextLines > 0 {
                    obj["context_before"] = .array(hit.contextBefore.map { .string($0) })
                    obj["context_after"] = .array(hit.contextAfter.map { .string($0) })
                }
                return .object(obj)
            })
        ])
    }

    private func handleListSources() -> MCPJSONValue {
        let mcpSettings = adapter.appSettings.mcpBridgeSettings
        let sources = adapter.listConnectedSources().filter { !mcpSettings.isVaultHidden(idString: $0.id) }
        let active = sources.first(where: { $0.isActive })
        return .object([
            "active_source_id": active.map { .string($0.id) } ?? .null,
            "active_source_name": active.map { .string($0.name) } ?? .null,
            "count": .int(sources.count),
            "sources": .array(sources.map { src in
                .object([
                    "id": .string(src.id),
                    "name": .string(src.name),
                    "is_active": .bool(src.isActive)
                ])
            })
        ])
    }

    private func handleSwitchSource(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let idArg = args["source_id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameArg = args["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = (idArg?.isEmpty == false ? idArg : nil) ?? (nameArg?.isEmpty == false ? nameArg : nil)
        guard let query else {
            throw ToolError.invalidParams("Provide 'source_id' or 'name' of a connected Source from list_sources.")
        }
        let mcpSettings = adapter.appSettings.mcpBridgeSettings
        let visibleSources = adapter.listConnectedSources().filter { !mcpSettings.isVaultHidden(idString: $0.id) }
        guard let matched = visibleSources.first(where: {
            $0.id.caseInsensitiveCompare(query) == .orderedSame
                || $0.name.caseInsensitiveCompare(query) == .orderedSame
        }) else {
            throw ToolError.executionFailed("Connected Source '\(query)' was not found.")
        }
        let switched = try adapter.switchActiveSource(idOrName: matched.id)
        return .object([
            "switched": .bool(true),
            "active_source_id": .string(switched.id),
            "active_source_name": .string(switched.name)
        ])
    }

    private func handleGetAppUIState() -> MCPJSONValue {
        let ui = adapter.currentUIState()
        let activeHidden = isActiveVaultHidden()
        let activeNoteVisible = !activeHidden && (ui.activeNotePath.map { isListablePath($0) } ?? true)
        let safeTabs = activeHidden ? [] : ui.openTabs.filter { isListablePath($0) }
        let safeSecondary = activeHidden ? nil : ui.secondaryNotePath.flatMap { isListablePath($0) ? $0 : nil }

        return .object([
            "ui": .object([
                "active_source_name": activeHidden ? .null : (ui.activeSourceName.map { .string($0) } ?? .null),
                "active_source_id": activeHidden ? .null : (ui.activeSourceID.map { .string($0) } ?? .null),
                "active_note_path": activeNoteVisible ? (ui.activeNotePath.map { .string($0) } ?? .null) : .null,
                "open_tabs": .array(safeTabs.map { .string($0) }),
                "editor_mode": .string(ui.editorMode),
                "standard_sub_mode": .string(ui.standardSubMode),
                "center_mode": .string(ui.centerMode),
                "bases_folder": activeHidden ? .null : (ui.basesFolder.map { .string($0) } ?? .null),
                "left_sidebar_visible": .bool(ui.isLeftSidebarVisible),
                "left_sidebar_tab": .string(ui.leftSidebarTab),
                "right_sidebar_visible": .bool(ui.isRightSidebarVisible),
                "right_sidebar_tab": .string(ui.rightSidebarTab),
                "split_mode": .string(ui.splitMode),
                "secondary_note_path": safeSecondary.map { .string($0) } ?? .null,
                "split_orientation": .string(ui.splitOrientation)
            ]),
            "settings": safeSettingsSnapshot()
        ])
    }

    private func handleControlAppUI(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        var update = MCPWorkspaceUIUpdate()

        if let rawNote = args["open_note_path"]?.stringValue,
           !rawNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let safeNote = try validatePath(rawNote, access: .list)
            if isFileEncrypted(relativePath: safeNote) && adapter.appSettings.mcpBridgeSettings.encryptedNotesPolicy == .invisible {
                throw ToolError.permissionDenied("Access denied: '\(safeNote)' is not accessible via MCP.")
            }
            update.openNotePath = safeNote
        }
        if let line = args["line_number"]?.intValue {
            update.lineNumber = max(1, line)
        }
        if let rawMode = args["editor_mode"]?.stringValue {
            guard let parsed = EditorMode(rawValue: rawMode) else {
                throw ToolError.invalidParams("Invalid 'editor_mode': '\(rawMode)'.")
            }
            update.editorMode = parsed
        }
        if let rawSub = args["standard_sub_mode"]?.stringValue {
            guard let parsed = StandardEditorSubMode(rawValue: rawSub) else {
                throw ToolError.invalidParams("Invalid 'standard_sub_mode': '\(rawSub)'.")
            }
            update.standardSubMode = parsed
        }
        if let rawCenter = args["center_mode"]?.stringValue {
            let allowedCenters: Set<String> = ["editor", "globalGraph", "tasksDashboard", "bases", "flashcards"]
            guard allowedCenters.contains(rawCenter) else {
                throw ToolError.invalidParams("Invalid 'center_mode': '\(rawCenter)'.")
            }
            update.centerMode = rawCenter
        }
        if let rawBasesFolder = args["bases_folder"]?.stringValue {
            let cleanFolder = rawBasesFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            if !cleanFolder.isEmpty {
                _ = try validatePath(cleanFolder, isWrite: false, allowFolderTarget: true)
            }
            update.basesFolder = cleanFolder
        }
        if let leftVis = args["left_sidebar_visible"]?.boolValue {
            update.isLeftSidebarVisible = leftVis
        }
        if let leftTab = args["left_sidebar_tab"]?.stringValue {
            let allowedLeftTabs: Set<String> = ["explorer", "search", "tags", "calendar", "bookmarks"]
            guard allowedLeftTabs.contains(leftTab) else {
                throw ToolError.invalidParams("Invalid 'left_sidebar_tab': '\(leftTab)'.")
            }
            update.leftSidebarTab = leftTab
        }
        if let rightVis = args["right_sidebar_visible"]?.boolValue {
            update.isRightSidebarVisible = rightVis
        }
        if let rightTab = args["right_sidebar_tab"]?.stringValue {
            let allowedRightTabs: Set<String> = ["outline", "backlinks", "outgoingLinks", "related", "localGraph", "properties"]
            guard allowedRightTabs.contains(rightTab) else {
                throw ToolError.invalidParams("Invalid 'right_sidebar_tab': '\(rightTab)'.")
            }
            update.rightSidebarTab = rightTab
        }
        if let splitMode = args["split_mode"]?.stringValue {
            let allowedSplits: Set<String> = ["none", "linkedPreview", "secondaryNote"]
            guard allowedSplits.contains(splitMode) else {
                throw ToolError.invalidParams("Invalid 'split_mode': '\(splitMode)'.")
            }
            update.splitMode = splitMode
        }
        if let rawSec = args["secondary_note_path"]?.stringValue,
           !rawSec.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let safeSec = try validatePath(rawSec, access: .list)
            if isFileEncrypted(relativePath: safeSec) && adapter.appSettings.mcpBridgeSettings.encryptedNotesPolicy == .invisible {
                throw ToolError.permissionDenied("Access denied: '\(safeSec)' is not accessible via MCP.")
            }
            update.secondaryNotePath = safeSec
        }
        if let orientation = args["split_orientation"]?.stringValue {
            let allowedOrientations: Set<String> = ["horizontal", "vertical"]
            guard allowedOrientations.contains(orientation) else {
                throw ToolError.invalidParams("Invalid 'split_orientation': '\(orientation)'.")
            }
            update.splitOrientation = orientation
        }

        if update.splitMode == "secondaryNote" && update.secondaryNotePath == nil {
            throw ToolError.invalidParams("'secondary_note_path' is required when split_mode is 'secondaryNote'.")
        }

        let updatedState = try adapter.applyUIControl(update)
        let activeHidden = isActiveVaultHidden()
        return .object([
            "updated": .bool(true),
            "active_source_name": activeHidden ? .null : (updatedState.activeSourceName.map { .string($0) } ?? .null),
            "active_note_path": activeHidden ? .null : (updatedState.activeNotePath.map { .string($0) } ?? .null),
            "editor_mode": .string(updatedState.editorMode),
            "standard_sub_mode": .string(updatedState.standardSubMode),
            "center_mode": .string(updatedState.centerMode),
            "bases_folder": activeHidden ? .null : (updatedState.basesFolder.map { .string($0) } ?? .null),
            "left_sidebar_visible": .bool(updatedState.isLeftSidebarVisible),
            "left_sidebar_tab": .string(updatedState.leftSidebarTab),
            "right_sidebar_visible": .bool(updatedState.isRightSidebarVisible),
            "right_sidebar_tab": .string(updatedState.rightSidebarTab),
            "split_mode": .string(updatedState.splitMode),
            "secondary_note_path": activeHidden ? .null : (updatedState.secondaryNotePath.map { .string($0) } ?? .null),
            "split_orientation": .string(updatedState.splitOrientation)
        ])
    }

    private func handleUpdateAppSettings(_ args: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let allowedKeys: Set<String> = [
            "theme_preset",
            "accent_color",
            "surface_mode",
            "compact_sidebar",
            "default_editor_mode",
            "default_standard_sub_mode",
            "editor_font_family",
            "editor_font_size",
            "editor_line_spacing",
            "editor_max_width",
            "heading_scale",
            "show_line_numbers_in_raw_mode",
            "enable_folder_notes",
            "syntax_extensions",
            "linter_settings",
            "plugins"
        ]

        for key in args.keys where !allowedKeys.contains(key) {
            let lower = key.lowercased()
            if lower.contains("mcp") || lower.contains("bridge") || lower.contains("token")
                || lower.contains("port") || lower.contains("permission") || lower.contains("visibility")
                || lower.contains("hidden") || lower.contains("blocked") || lower.contains("trash")
                || lower.contains("recovery") || lower.contains("encrypt") || lower.contains("autolock")
                || lower.contains("auto_lock") || lower.contains("password") {
                throw ToolError.permissionDenied("Setting '\(key)' belongs to MCP Bridge, Security, or Vault privacy controls and cannot be modified via MCP.")
            }
            throw ToolError.invalidParams("Unknown or unsupported setting key '\(key)'.")
        }

        let settings = adapter.appSettings
        var updatedKeys: [String] = []

        if let rawTheme = args["theme_preset"]?.stringValue {
            guard let parsed = ThemePreset(rawValue: rawTheme) else {
                throw ToolError.invalidParams("Invalid 'theme_preset': '\(rawTheme)'.")
            }
            settings.themePreset = parsed
            updatedKeys.append("theme_preset")
        }
        if let rawAccent = args["accent_color"]?.stringValue {
            guard let parsed = AccentColorPreference(rawValue: rawAccent) else {
                throw ToolError.invalidParams("Invalid 'accent_color': '\(rawAccent)'.")
            }
            settings.accentColorPreference = parsed
            updatedKeys.append("accent_color")
        }
        if let rawSurface = args["surface_mode"]?.stringValue {
            guard let parsed = AppearanceSurfaceMode(rawValue: rawSurface) else {
                throw ToolError.invalidParams("Invalid 'surface_mode': '\(rawSurface)'.")
            }
            settings.surfaceMode = parsed
            updatedKeys.append("surface_mode")
        }
        if let compact = args["compact_sidebar"]?.boolValue {
            settings.compactSidebar = compact
            updatedKeys.append("compact_sidebar")
        }
        if let rawDefMode = args["default_editor_mode"]?.stringValue {
            guard let parsed = EditorMode(rawValue: rawDefMode) else {
                throw ToolError.invalidParams("Invalid 'default_editor_mode': '\(rawDefMode)'.")
            }
            settings.defaultEditorMode = parsed
            updatedKeys.append("default_editor_mode")
        }
        if let rawDefSub = args["default_standard_sub_mode"]?.stringValue {
            guard let parsed = StandardEditorSubMode(rawValue: rawDefSub) else {
                throw ToolError.invalidParams("Invalid 'default_standard_sub_mode': '\(rawDefSub)'.")
            }
            settings.defaultStandardSubMode = parsed
            updatedKeys.append("default_standard_sub_mode")
        }
        if let rawFontFamily = args["editor_font_family"]?.stringValue {
            guard let parsed = EditorFontFamily(rawValue: rawFontFamily) else {
                throw ToolError.invalidParams("Invalid 'editor_font_family': '\(rawFontFamily)'.")
            }
            settings.editorFontFamily = parsed
            updatedKeys.append("editor_font_family")
        }
        if let fontSize = args["editor_font_size"]?.doubleValue {
            settings.editorFontSize = min(max(fontSize, 11.0), 28.0)
            updatedKeys.append("editor_font_size")
        }
        if let lineSpacing = args["editor_line_spacing"]?.doubleValue {
            settings.editorLineSpacing = min(max(lineSpacing, 2.0), 12.0)
            updatedKeys.append("editor_line_spacing")
        }
        if let maxWidth = args["editor_max_width"]?.doubleValue {
            settings.editorMaxWidth = min(max(maxWidth, 520.0), 1200.0)
            updatedKeys.append("editor_max_width")
        }
        if let headingScale = args["heading_scale"]?.doubleValue {
            settings.headingScale = min(max(headingScale, 0.85), 1.4)
            updatedKeys.append("heading_scale")
        }
        if let showLines = args["show_line_numbers_in_raw_mode"]?.boolValue {
            settings.showLineNumbersInRawMode = showLines
            updatedKeys.append("show_line_numbers_in_raw_mode")
        }
        if let folderNotes = args["enable_folder_notes"]?.boolValue {
            settings.enableFolderNotes = folderNotes
            updatedKeys.append("enable_folder_notes")
        }

        if let syntaxObj = args["syntax_extensions"]?.objectValue {
            var syntax = settings.syntaxExtensions
            for (k, val) in syntaxObj {
                guard let flag = val.boolValue else {
                    throw ToolError.invalidParams("Syntax flag '\(k)' must be a boolean.")
                }
                switch k {
                case "is_enabled": syntax.isEnabled = flag
                case "colored_highlights": syntax.coloredHighlights = flag
                case "super_sub_script": syntax.superSubScript = flag
                case "keyboard_tags": syntax.keyboardTags = flag
                case "details_blocks": syntax.detailsBlocks = flag
                case "underline_tags": syntax.underlineTags = flag
                case "multi_column_blocks": syntax.multiColumnBlocks = flag
                case "interactive_widgets": syntax.interactiveWidgets = flag
                case "html_inline_semantics": syntax.htmlInlineSemantics = flag
                case "html_block_structure": syntax.htmlBlockStructure = flag
                case "html_interactive_elements": syntax.htmlInteractiveElements = flag
                case "html_media_and_graphics": syntax.htmlMediaAndGraphics = flag
                case "html_forms_and_controls": syntax.htmlFormsAndControls = flag
                case "html_deprecated_tags": syntax.htmlDeprecatedTags = flag
                default:
                    throw ToolError.invalidParams("Unknown syntax_extensions key '\(k)'.")
                }
            }
            settings.syntaxExtensions = syntax
            updatedKeys.append("syntax_extensions")
        }

        if let linterObj = args["linter_settings"]?.objectValue {
            var linter = settings.linterSettings
            for (k, val) in linterObj {
                guard let flag = val.boolValue else {
                    throw ToolError.invalidParams("Linter flag '\(k)' must be a boolean.")
                }
                switch k {
                case "lint_on_manual_save": linter.lintOnManualSave = flag
                case "trim_trailing_whitespace": linter.trimTrailingWhitespace = flag
                case "preserve_two_space_hard_breaks": linter.preserveTwoSpaceHardBreaks = flag
                case "collapse_multiple_blank_lines": linter.collapseMultipleBlankLines = flag
                case "ensure_single_trailing_newline": linter.ensureSingleTrailingNewline = flag
                case "normalize_heading_spacing": linter.normalizeHeadingSpacing = flag
                case "normalize_bullet_list_markers": linter.normalizeBulletListMarkers = flag
                case "align_markdown_tables": linter.alignMarkdownTables = flag
                case "format_html_indentation": linter.formatHTMLIndentation = flag
                case "normalize_frontmatter_tags": linter.normalizeFrontmatterTags = flag
                case "update_modified_timestamp": linter.updateModifiedTimestamp = flag
                default:
                    throw ToolError.invalidParams("Unknown linter_settings key '\(k)'.")
                }
            }
            settings.linterSettings = linter
            updatedKeys.append("linter_settings")
        }

        if let pluginsObj = args["plugins"]?.objectValue {
            for (pluginKey, val) in pluginsObj {
                guard let enabled = val.boolValue else {
                    throw ToolError.invalidParams("Plugin value for '\(pluginKey)' must be a boolean.")
                }
                guard let pluginID = BuiltInPluginID(rawValue: pluginKey) else {
                    throw ToolError.invalidParams("Unknown built-in plugin '\(pluginKey)'.")
                }
                // Hard block: AI is strictly forbidden from toggling or disabling MCP Bridge itself.
                if pluginID == .mcpBridge {
                    throw ToolError.permissionDenied("The MCP Bridge plugin ('mcpBridge') cannot be enabled or disabled via MCP.")
                }
                settings.setPlugin(pluginID, enabled: enabled)
            }
            updatedKeys.append("plugins")
        }

        return .object([
            "updated_keys": .array(updatedKeys.map { .string($0) }),
            "settings": safeSettingsSnapshot()
        ])
    }

    private func safeSettingsSnapshot() -> MCPJSONValue {
        let s = adapter.appSettings
        let controllablePlugins = BuiltInPluginID.allCases.filter { $0 != .mcpBridge }
        let pluginDict = Dictionary(
            controllablePlugins.map { ($0.rawValue, MCPJSONValue.bool(s.isPluginEnabled($0))) },
            uniquingKeysWith: { _, latest in latest }
        )
        return .object([
            "theme_preset": .string(s.themePreset.rawValue),
            "accent_color": .string(s.accentColorPreference.rawValue),
            "surface_mode": .string(s.effectiveSurfaceMode.rawValue),
            "compact_sidebar": .bool(s.compactSidebar),
            "default_editor_mode": .string(s.defaultEditorMode.rawValue),
            "default_standard_sub_mode": .string(s.defaultStandardSubMode.rawValue),
            "editor_font_family": .string(s.editorFontFamily.rawValue),
            "editor_font_size": .double(s.editorFontSize),
            "editor_line_spacing": .double(s.editorLineSpacing),
            "editor_max_width": .double(s.editorMaxWidth),
            "heading_scale": .double(s.headingScale),
            "show_line_numbers_in_raw_mode": .bool(s.showLineNumbersInRawMode),
            "enable_folder_notes": .bool(s.enableFolderNotes),
            "syntax_extensions": .object([
                "is_enabled": .bool(s.syntaxExtensions.isEnabled),
                "colored_highlights": .bool(s.syntaxExtensions.coloredHighlights),
                "super_sub_script": .bool(s.syntaxExtensions.superSubScript),
                "keyboard_tags": .bool(s.syntaxExtensions.keyboardTags),
                "details_blocks": .bool(s.syntaxExtensions.detailsBlocks),
                "underline_tags": .bool(s.syntaxExtensions.underlineTags),
                "multi_column_blocks": .bool(s.syntaxExtensions.multiColumnBlocks),
                "interactive_widgets": .bool(s.syntaxExtensions.interactiveWidgets),
                "html_inline_semantics": .bool(s.syntaxExtensions.htmlInlineSemantics),
                "html_block_structure": .bool(s.syntaxExtensions.htmlBlockStructure),
                "html_interactive_elements": .bool(s.syntaxExtensions.htmlInteractiveElements),
                "html_media_and_graphics": .bool(s.syntaxExtensions.htmlMediaAndGraphics),
                "html_forms_and_controls": .bool(s.syntaxExtensions.htmlFormsAndControls),
                "html_deprecated_tags": .bool(s.syntaxExtensions.htmlDeprecatedTags)
            ]),
            "plugins": .object(pluginDict)
        ])
    }

    // MARK: - Group 10 Helpers & MCP Prompts

    private func applyYAMLPropertyEdits(
        to markdown: String,
        set: [String: MCPJSONValue],
        remove: [String]
    ) throws -> (updatedMarkdown: String, finalProperties: [YAMLProperty]) {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let parsed = MarkdownParser.parse(normalized, syntax: adapter.appSettings.syntaxExtensions)
        var properties = parsed.frontmatter

        let removeSet = Set(remove.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        properties.removeAll { removeSet.contains($0.key.lowercased()) }

        for key in set.keys.sorted() {
            guard let val = set[key] else { continue }
            let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanKey.isEmpty else {
                throw ToolError.invalidParams("Property keys in 'set' must not be empty.")
            }

            let newProp: YAMLProperty
            if case .array(let arr) = val {
                var items: [String] = []
                items.reserveCapacity(arr.count)
                for element in arr {
                    guard let scalar = scalarString(from: element) else {
                        throw ToolError.invalidParams("Property '\(cleanKey)' contains a non-scalar array element; YAML list properties only support strings, numbers, and booleans.")
                    }
                    items.append(scalar)
                }
                newProp = YAMLProperty(key: cleanKey, value: items.joined(separator: ", "), kind: .list)
            } else if let str = scalarString(from: val) {
                newProp = YAMLProperty(key: cleanKey, value: str, kind: .text)
            } else if case .object = val {
                throw ToolError.invalidParams("Property '\(cleanKey)' has a nested object value, which is not supported in flat YAML frontmatter. Pass a string, number, boolean, or flat array of scalars.")
            } else {
                throw ToolError.invalidParams("Property '\(cleanKey)' has a null value. Use 'remove' to delete a property, or pass an empty string.")
            }

            if let idx = properties.firstIndex(where: { $0.key.lowercased() == cleanKey.lowercased() }) {
                properties[idx] = newProp
            } else {
                properties.append(newProp)
            }
        }

        // Preserve Markdown body verbatim outside the top YAML fence.
        let body: String
        let lines = normalized.components(separatedBy: "\n")
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
           let closingIdx = lines.dropFirst().firstIndex(where: {
               let t = $0.trimmingCharacters(in: .whitespaces)
               return t == "---" || t == "..."
           }) {
            let afterClosing = lines.index(after: closingIdx)
            body = lines[afterClosing...].joined(separator: "\n")
        } else {
            body = normalized
        }

        if properties.isEmpty {
            let trimmedBody = body.replacingOccurrences(of: #"^\n+"#, with: "", options: .regularExpression)
            return (trimmedBody, [])
        }

        let yamlBlock = MarkdownSerializer.serializeFrontmatter(properties)
        let separator = body.hasPrefix("\n") ? "\n" : "\n\n"
        return (yamlBlock + separator + body, properties)
    }

    private func encodeKanbanColumns(_ columns: [KanbanColumn]) -> MCPJSONValue {
        .array(columns.map { col in
            .object([
                "id": .string(col.id.uuidString),
                "title": .string(col.title),
                "cards": .array(col.cards.map { card in
                    .object([
                        "id": .string(card.id.uuidString),
                        "title": .string(card.title),
                        "is_completed": .bool(card.isCompleted),
                        "linked_note": card.linkedNote.map { .string($0) } ?? .null,
                        "tags": .array(card.tags.map { .string($0) })
                    ])
                })
            ])
        })
    }

    private func allVisibleFlashcards() -> [FlashcardItem] {
        let visibleEntries = adapter.vaultManager.linkIndex.entriesByPath
            .filter { isReadablePath($0.key) }
            .map(\.value)
        var cards = SpacedRepetitionEngine.extractCards(from: visibleEntries)

        let sketchPaths = adapter.vaultManager.allRelativeFilePaths()
            .filter { $0.lowercased().hasSuffix(".textrasketch") && isReadablePath($0) }
        var sketchInputs: [(relativePath: String, title: String, document: SketchDocument)] = []
        for path in sketchPaths {
            if let doc = try? adapter.vaultManager.readNote(relativePath: path) {
                sketchInputs.append((path, doc.title, SketchCodec.decode(doc.rawText)))
            }
        }
        if !sketchInputs.isEmpty {
            cards.append(contentsOf: SpacedRepetitionEngine.extractOcclusionCards(from: sketchInputs))
        }
        return cards
    }

    private func listAvailablePrompts() -> [MCPJSONValue] {
        var prompts: [MCPJSONValue] = [
            .object([
                "name": .string("daily_review"),
                "description": .string("Summarize recent notes, overdue/high-priority tasks, and draft today's Daily Note plan."),
                "arguments": .array([
                    .object(["name": .string("date"), "description": .string("Optional YYYY-MM-DD date (default today)."), "required": .bool(false)])
                ])
            ]),
            .object([
                "name": .string("vault_cleanup"),
                "description": .string("Analyze orphan notes, unresolved wikilinks, and suggest organization or property normalization."),
                "arguments": .array([])
            ]),
            .object([
                "name": .string("study_session"),
                "description": .string("Fetch due Spaced Repetition flashcards for an interactive quiz session."),
                "arguments": .array([
                    .object(["name": .string("deck_tag"), "description": .string("Optional flashcard deck tag filter."), "required": .bool(false)])
                ])
            ])
        ]

        if adapter.vaultManager.activeVaultURL != nil {
            let folder = adapter.appSettings.templatesFolder
            let tplPaths = adapter.vaultManager.listTemplates(inFolder: folder).filter { isReadablePath($0) }
            for path in tplPaths {
                let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                let raw = (try? adapter.vaultManager.readNote(relativePath: path).rawText) ?? ""
                let templatePrompts = TemplaterEngine.extractPrompts(from: raw)
                let args: [MCPJSONValue] = templatePrompts.map {
                    .object([
                        "name": .string($0.promptText),
                        "description": .string("Template prompt (default: '\($0.defaultValue)')"),
                        "required": .bool(false)
                    ])
                }
                prompts.append(.object([
                    "name": .string("template:\(name)"),
                    "description": .string("Create a note using vault template '\(path)'."),
                    "arguments": .array(args)
                ]))
            }
        }
        return prompts
    }

    private func resolvePrompt(named name: String, arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let userText: String
        let description: String

        switch name {
        case "daily_review":
            let dateArg = arguments["date"]?.stringValue ?? TasksEngine.formatDate(Date())
            description = "Daily Vault Review & Planning Prompt"
            userText = """
            Run a daily review in Textra for \(dateArg):
            1. Call `get_recent_changes` and `list_tasks` (`status: "open"`) to inspect recent work and open tasks.
            2. Call `list_flashcards` (`due_only: true`) to check how many flashcards are due.
            3. Summarize priorities clearly and offer to record the plan in today's Daily Note via `create_periodic_note`.
            """
        case "vault_cleanup":
            description = "Vault Graph & Organization Audit Prompt"
            userText = """
            Audit the Textra vault organization:
            1. Call `get_graph_stats` to inspect orphan notes, hubs, and unresolved links.
            2. Call `list_folders` and `list_tags` to review structure.
            3. Recommend concrete links or property updates (`update_properties`, `rename_file`, `move_file`) before editing.
            """
        case "study_session":
            let deck = arguments["deck_tag"]?.stringValue
            let deckNote = deck.map { " filtered to deck '#\($0)'" } ?? ""
            description = "Interactive Spaced Repetition Study Session"
            userText = """
            Start an interactive SM-2 study session\(deckNote):
            1. Call `list_flashcards` with `due_only: true`\(deck.map { " and `deck_tag: \"\($0)\"`" } ?? "").
            2. Quiz me one card at a time and wait for my answer before revealing `answer`.
            3. After grading (`again`/`hard`/`good`/`easy`), record it using `review_flashcard`.
            """
        default:
            if name.hasPrefix("template:") {
                let stem = String(name.dropFirst("template:".count))
                let folder = adapter.appSettings.templatesFolder
                let matches = adapter.vaultManager.listTemplates(inFolder: folder).filter { isReadablePath($0) }
                guard let matchedPath = matches.first(where: {
                    (($0 as NSString).lastPathComponent as NSString).deletingPathExtension.caseInsensitiveCompare(stem) == .orderedSame
                }) else {
                    throw ToolError.invalidParams("Template '\(stem)' was not found.")
                }
                let templateDoc = try adapter.vaultManager.readNote(relativePath: matchedPath)
                let prompts = TemplaterEngine.extractPrompts(from: templateDoc.rawText)
                let answers = resolvePromptAnswers(prompts: prompts, providedVars: arguments)
                let rendered = TemplaterEngine.render(
                    templateDoc.rawText,
                    noteTitle: arguments["title"]?.stringValue ?? stem,
                    folderPath: arguments["folder"]?.stringValue ?? "",
                    promptAnswers: answers
                ).renderedText
                description = "Rendered instructions from template '\(matchedPath)'"
                userText = """
                Use template '\(matchedPath)' (you can create the note with `create_note_from_template`):

                \(rendered)
                """
            } else {
                throw ToolError.invalidParams("Unknown MCP prompt '\(name)'.")
            }
        }

        return .object([
            "description": .string(description),
            "messages": .array([
                .object([
                    "role": .string("user"),
                    "content": .object([
                        "type": .string("text"),
                        "text": .string(userText)
                    ])
                ])
            ])
        ])
    }

    private func normalizeTemplateKey(_ key: String) -> String {
        key.lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    private func scalarString(from value: MCPJSONValue) -> String? {
        switch value {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    private func resolvePromptAnswers(
        prompts: [TemplatePromptRequest],
        providedVars: [String: MCPJSONValue]
    ) -> [String: String] {
        var normalizedProvided: [String: String] = [:]
        for (k, val) in providedVars {
            if let s = scalarString(from: val) {
                normalizedProvided[normalizeTemplateKey(k)] = s
            }
        }

        var promptAnswers: [String: String] = [:]
        for req in prompts {
            if let direct = providedVars[req.promptText].flatMap(scalarString(from:)) {
                promptAnswers[req.rawToken] = direct
            } else if let byToken = providedVars[req.rawToken].flatMap(scalarString(from:)) {
                promptAnswers[req.rawToken] = byToken
            } else if let byNormalized = normalizedProvided[normalizeTemplateKey(req.promptText)] {
                promptAnswers[req.rawToken] = byNormalized
            }
        }
        return promptAnswers
    }

    private func elapsedMs(since start: Date) -> Int {
        max(0, Int((Date().timeIntervalSince(start) * 1000.0).rounded()))
    }

    private func encodeResult(id: MCPJSONValue, result: MCPJSONValue) -> MCPDispatchOutcome {
        let resp = MCPJSONRPCResponse(id: id, result: result)
        let data = (try? JSONEncoder().encode(resp)) ?? Data("{}".utf8)
        return .jsonResponse(statusCode: 200, data: data)
    }

    private func encodeToolResult(id: MCPJSONValue, text: String, isError: Bool) -> MCPDispatchOutcome {
        var resultDict: [String: MCPJSONValue] = [
            "content": .array([
                .object([
                    "type": .string("text"),
                    "text": .string(text)
                ])
            ])
        ]
        if isError {
            resultDict["isError"] = .bool(true)
        }
        return encodeResult(id: id, result: .object(resultDict))
    }

    private func encodeError(id: MCPJSONValue, code: Int, message: String, httpStatus: Int) -> MCPDispatchOutcome {
        let resp = MCPJSONRPCResponse(id: id, error: MCPJSONRPCError(code: code, message: message))
        let data = (try? JSONEncoder().encode(resp)) ?? Data("{}".utf8)
        return .jsonResponse(statusCode: httpStatus, data: data)
    }
}
