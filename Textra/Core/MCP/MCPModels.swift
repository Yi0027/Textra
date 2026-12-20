//
//  MCPModels.swift
//  Textra
//
//  Platform-independent configuration, JSON-RPC 2.0, permission, and activity models
//  for Textra's built-in on-device Model Context Protocol (MCP) Bridge.
//

import Foundation
import Security

/// Access level granted to connected local AI MCP clients.
public nonisolated enum MCPPermissionMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case readOnly
    case readAppendCreate
    case fullReadWrite

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .readOnly:
            return "Read-Only"
        case .readAppendCreate:
            return "Read + Create & Append"
        case .fullReadWrite:
            return "Full Read / Write"
        }
    }

    public var rank: Int {
        switch self {
        case .readOnly: return 0
        case .readAppendCreate: return 1
        case .fullReadWrite: return 2
        }
    }

    public func satisfies(_ required: MCPPermissionMode) -> Bool {
        rank >= required.rank
    }
}

/// Functional tool groups that can be individually enabled or disabled in MCP Bridge settings.
public nonisolated enum MCPToolGroup: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case notesAndEditor
    case searchAndRAG
    case graphAndLinks
    case tasksAndDataview
    case writingAndTemplates
    case bookmarks
    case canvasAndSketch
    case flashcards
    case webClipper
    case appUIAndSettings

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .notesAndEditor:
            return "Notes, Explorer & Active Editor"
        case .searchAndRAG:
            return "Search (FTS5) & Semantic RAG"
        case .graphAndLinks:
            return "Graph, Backlinks & Tags"
        case .tasksAndDataview:
            return "Tasks, Kanban & Dataview Queries"
        case .writingAndTemplates:
            return "Writing, Periodic Notes, Templates & Linter"
        case .bookmarks:
            return "Bookmarks & Favorites"
        case .canvasAndSketch:
            return "Canvas Boards (.canvas) & Sketches (.textrasketch)"
        case .flashcards:
            return "Spaced Repetition Flashcards"
        case .webClipper:
            return "Web Clipper (URL / HTML → Markdown)"
        case .appUIAndSettings:
            return "App UI, Sources & Settings Control"
        }
    }
}

/// Target kind for an MCP path scope rule (an entire folder subtree or a specific file).
public nonisolated enum MCPScopeTargetKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case folder
    case file

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .folder: return "Folder"
        case .file: return "File"
        }
    }
}

/// A folder or file scope rule enforced by Textra's MCP Bridge.
public nonisolated struct MCPPathScopeRule: Identifiable, Codable, Hashable, Sendable {
    public var path: String
    public var kind: MCPScopeTargetKind

    public var id: String { "\(kind.rawValue):\(path)" }

    public init(path: String, kind: MCPScopeTargetKind) {
        self.path = MCPPathGuard.normalizeScopePath(path)
        self.kind = kind
    }

    public func matches(_ normalizedPath: String) -> Bool {
        let clean = MCPPathGuard.normalizeScopePath(path)
        guard !clean.isEmpty else { return false }
        switch kind {
        case .folder:
            return normalizedPath == clean || normalizedPath.hasPrefix(clean + "/")
        case .file:
            return normalizedPath == clean
        }
    }
}

/// How MCP Bridge treats password-encrypted `.md` notes.
public nonisolated enum MCPEncryptedNotesPolicy: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case invisible
    case titlesOnly
    case askOnRequest

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .invisible:
            return "Invisible (Hidden from AI)"
        case .titlesOnly:
            return "Visible Titles Only"
        case .askOnRequest:
            return "Ask Permission on Request"
        }
    }
}

/// Reason Textra asks the user to confirm an MCP tool call in an interactive modal.
public nonisolated enum MCPApprovalReason: String, Codable, Equatable, Sendable {
    case confirmWriteScope
    case encryptedNoteAccess
}

/// Interactive user approval payload surfaced when an MCP tool touches a guarded or encrypted note.
public nonisolated struct MCPApprovalRequest: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let toolName: String
    public let targetPath: String
    public let isWrite: Bool
    public let reason: MCPApprovalReason
    public let noteHint: String?
    public let needsPasswordToUnlock: Bool
    public let summary: String

    public init(
        id: UUID = UUID(),
        toolName: String,
        targetPath: String,
        isWrite: Bool,
        reason: MCPApprovalReason,
        noteHint: String? = nil,
        needsPasswordToUnlock: Bool = false,
        summary: String
    ) {
        self.id = id
        self.toolName = toolName
        self.targetPath = targetPath
        self.isWrite = isWrite
        self.reason = reason
        self.noteHint = noteHint
        self.needsPasswordToUnlock = needsPasswordToUnlock
        self.summary = summary
    }
}

/// User decision returned for an interactive MCP approval modal.
public nonisolated enum MCPApprovalDecision: Equatable, Sendable {
    case allow(password: String? = nil)
    case deny(reason: String? = nil)
}

/// Persisted configuration for Textra's local MCP HTTP bridge.
public nonisolated struct MCPBridgeSettings: Codable, Equatable, Sendable {
    public static let defaultPort: Int = 27124
    public static let defaultBlockedFolders: [String] = []
    public static let defaultAllowedWriteFolders: [String] = []

    public var autoStartOnLaunch: Bool
    public var port: Int
    public var requireBearerAuth: Bool
    public var bearerToken: String
    public var permissionMode: MCPPermissionMode
    public var allowTrashDeletion: Bool
    public var allowSourceSwitching: Bool
    public var allowAppUIAndSettingsControl: Bool
    public var enabledToolGroups: Set<MCPToolGroup>
    public var respectVaultHiddenRules: Bool
    public var encryptedNotesPolicy: MCPEncryptedNotesPolicy
    public var blockedScopeRules: [MCPPathScopeRule]
    public var titleOnlyScopeRules: [MCPPathScopeRule]
    public var allowedWriteScopeRules: [MCPPathScopeRule]
    public var confirmWriteScopeRules: [MCPPathScopeRule]
    public var hiddenVaultIDs: [String]
    public var autoCaptureAIRecoverySnapshots: Bool

    /// Backward-compatible folder prefix view for `blockedScopeRules`.
    public var blockedFolderPrefixes: [String] {
        get { blockedScopeRules.map(\.path) }
        set {
            blockedScopeRules = newValue
                .map { MCPPathScopeRule(path: $0, kind: .folder) }
                .filter { !$0.path.isEmpty }
        }
    }

    /// Backward-compatible folder prefix view for `allowedWriteScopeRules`.
    public var allowedWriteFolderPrefixes: [String] {
        get { allowedWriteScopeRules.map(\.path) }
        set {
            allowedWriteScopeRules = newValue
                .map { MCPPathScopeRule(path: $0, kind: .folder) }
                .filter { !$0.path.isEmpty }
        }
    }

    public init(
        autoStartOnLaunch: Bool = false,
        port: Int = MCPBridgeSettings.defaultPort,
        requireBearerAuth: Bool = true,
        bearerToken: String = MCPTokenGenerator.generate(),
        permissionMode: MCPPermissionMode = .readOnly,
        allowTrashDeletion: Bool = false,
        allowSourceSwitching: Bool = false,
        allowAppUIAndSettingsControl: Bool = false,
        enabledToolGroups: Set<MCPToolGroup> = Set(MCPToolGroup.allCases),
        respectVaultHiddenRules: Bool = true,
        encryptedNotesPolicy: MCPEncryptedNotesPolicy = .invisible,
        blockedFolderPrefixes: [String] = [],
        allowedWriteFolderPrefixes: [String] = [],
        blockedScopeRules: [MCPPathScopeRule]? = nil,
        titleOnlyScopeRules: [MCPPathScopeRule] = [],
        allowedWriteScopeRules: [MCPPathScopeRule]? = nil,
        confirmWriteScopeRules: [MCPPathScopeRule] = [],
        hiddenVaultIDs: [String] = [],
        autoCaptureAIRecoverySnapshots: Bool = true
    ) {
        self.autoStartOnLaunch = autoStartOnLaunch
        self.port = Self.clampedPort(port)
        self.requireBearerAuth = requireBearerAuth
        self.bearerToken = bearerToken
        self.permissionMode = permissionMode
        self.allowTrashDeletion = allowTrashDeletion
        self.allowSourceSwitching = allowSourceSwitching
        self.allowAppUIAndSettingsControl = allowAppUIAndSettingsControl
        self.enabledToolGroups = enabledToolGroups
        self.respectVaultHiddenRules = respectVaultHiddenRules
        self.encryptedNotesPolicy = encryptedNotesPolicy
        self.blockedScopeRules = blockedScopeRules ?? blockedFolderPrefixes
            .map { MCPPathScopeRule(path: $0, kind: .folder) }
            .filter { !$0.path.isEmpty }
        self.titleOnlyScopeRules = titleOnlyScopeRules.filter { !$0.path.isEmpty }
        self.allowedWriteScopeRules = allowedWriteScopeRules ?? allowedWriteFolderPrefixes
            .map { MCPPathScopeRule(path: $0, kind: .folder) }
            .filter { !$0.path.isEmpty }
        self.confirmWriteScopeRules = confirmWriteScopeRules.filter { !$0.path.isEmpty }
        self.hiddenVaultIDs = Self.normalizedVaultIDs(hiddenVaultIDs)
        self.autoCaptureAIRecoverySnapshots = autoCaptureAIRecoverySnapshots
    }

    private enum CodingKeys: String, CodingKey {
        case autoStartOnLaunch
        case port
        case requireBearerAuth
        case bearerToken
        case permissionMode
        case allowTrashDeletion
        case allowSourceSwitching
        case allowAppUIAndSettingsControl
        case enabledToolGroups
        case respectVaultHiddenRules
        case encryptedNotesPolicy
        case blockedScopeRules
        case titleOnlyScopeRules
        case allowedWriteScopeRules
        case confirmWriteScopeRules
        case hiddenVaultIDs
        case blockedFolderPrefixes
        case allowedWriteFolderPrefixes
        case autoCaptureAIRecoverySnapshots
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.autoStartOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .autoStartOnLaunch) ?? false
        let rawPort = try c.decodeIfPresent(Int.self, forKey: .port) ?? Self.defaultPort
        self.port = Self.clampedPort(rawPort)
        self.requireBearerAuth = try c.decodeIfPresent(Bool.self, forKey: .requireBearerAuth) ?? true
        let token = try c.decodeIfPresent(String.self, forKey: .bearerToken) ?? ""
        self.bearerToken = token.isEmpty ? MCPTokenGenerator.generate() : token
        self.permissionMode = try c.decodeIfPresent(MCPPermissionMode.self, forKey: .permissionMode) ?? .readOnly
        self.allowTrashDeletion = try c.decodeIfPresent(Bool.self, forKey: .allowTrashDeletion) ?? false
        self.allowSourceSwitching = try c.decodeIfPresent(Bool.self, forKey: .allowSourceSwitching) ?? false
        self.allowAppUIAndSettingsControl = try c.decodeIfPresent(Bool.self, forKey: .allowAppUIAndSettingsControl) ?? false
        self.enabledToolGroups = try c.decodeIfPresent(Set<MCPToolGroup>.self, forKey: .enabledToolGroups) ?? Set(MCPToolGroup.allCases)
        self.respectVaultHiddenRules = try c.decodeIfPresent(Bool.self, forKey: .respectVaultHiddenRules) ?? true
        self.encryptedNotesPolicy = try c.decodeIfPresent(MCPEncryptedNotesPolicy.self, forKey: .encryptedNotesPolicy) ?? .invisible

        if let decodedBlocked = try c.decodeIfPresent([MCPPathScopeRule].self, forKey: .blockedScopeRules) {
            self.blockedScopeRules = decodedBlocked
        } else {
            let legacyBlocked = try c.decodeIfPresent([String].self, forKey: .blockedFolderPrefixes) ?? []
            self.blockedScopeRules = legacyBlocked
                .map { MCPPathScopeRule(path: $0, kind: .folder) }
                .filter { !$0.path.isEmpty }
        }

        self.titleOnlyScopeRules = try c.decodeIfPresent([MCPPathScopeRule].self, forKey: .titleOnlyScopeRules) ?? []

        if let decodedAllowedWrite = try c.decodeIfPresent([MCPPathScopeRule].self, forKey: .allowedWriteScopeRules) {
            self.allowedWriteScopeRules = decodedAllowedWrite
        } else {
            let legacyAllowedWrite = try c.decodeIfPresent([String].self, forKey: .allowedWriteFolderPrefixes) ?? []
            self.allowedWriteScopeRules = legacyAllowedWrite
                .map { MCPPathScopeRule(path: $0, kind: .folder) }
                .filter { !$0.path.isEmpty }
        }

        self.confirmWriteScopeRules = try c.decodeIfPresent([MCPPathScopeRule].self, forKey: .confirmWriteScopeRules) ?? []
        self.hiddenVaultIDs = Self.normalizedVaultIDs(try c.decodeIfPresent([String].self, forKey: .hiddenVaultIDs) ?? [])
        self.autoCaptureAIRecoverySnapshots = try c.decodeIfPresent(Bool.self, forKey: .autoCaptureAIRecoverySnapshots) ?? true
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(autoStartOnLaunch, forKey: .autoStartOnLaunch)
        try c.encode(port, forKey: .port)
        try c.encode(requireBearerAuth, forKey: .requireBearerAuth)
        try c.encode(bearerToken, forKey: .bearerToken)
        try c.encode(permissionMode, forKey: .permissionMode)
        try c.encode(allowTrashDeletion, forKey: .allowTrashDeletion)
        try c.encode(allowSourceSwitching, forKey: .allowSourceSwitching)
        try c.encode(allowAppUIAndSettingsControl, forKey: .allowAppUIAndSettingsControl)
        try c.encode(enabledToolGroups, forKey: .enabledToolGroups)
        try c.encode(respectVaultHiddenRules, forKey: .respectVaultHiddenRules)
        try c.encode(encryptedNotesPolicy, forKey: .encryptedNotesPolicy)
        try c.encode(blockedScopeRules, forKey: .blockedScopeRules)
        try c.encode(titleOnlyScopeRules, forKey: .titleOnlyScopeRules)
        try c.encode(allowedWriteScopeRules, forKey: .allowedWriteScopeRules)
        try c.encode(confirmWriteScopeRules, forKey: .confirmWriteScopeRules)
        try c.encode(hiddenVaultIDs, forKey: .hiddenVaultIDs)
        try c.encode(autoCaptureAIRecoverySnapshots, forKey: .autoCaptureAIRecoverySnapshots)
    }

    public func isVaultHidden(id: UUID?) -> Bool {
        guard let id else { return false }
        return isVaultHidden(idString: id.uuidString)
    }

    public func isVaultHidden(idString: String?) -> Bool {
        guard let idString else { return false }
        let trimmed = idString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return hiddenVaultIDs.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    private static func normalizedVaultIDs(_ rawIDs: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in rawIDs {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    public static func clampedPort(_ raw: Int) -> Int {
        min(max(raw, 1024), 65535)
    }

    /// Generates a ready-to-paste client configuration snippet for Streamable HTTP MCP clients.
    public func clientConfigJSONSnippet(serverName: String = "textra") -> String {
        let headersBlock: String
        if requireBearerAuth {
            headersBlock = """
                  "headers": {
                    "Authorization": "Bearer \(bearerToken)"
                  }
            """
        } else {
            headersBlock = ""
        }
        let headerSuffix = headersBlock.isEmpty ? "" : ",\n\(headersBlock)"
        return """
        {
          "mcpServers": {
            "\(serverName)": {
              "url": "http://127.0.0.1:\(port)/mcp"\(headerSuffix)
            }
          }
        }
        """
    }

    /// Generates a TOML client configuration snippet compatible with Codex CLI and TOML-based agent IDEs.
    public func clientConfigTOMLSnippet(serverName: String = "textra") -> String {
        var lines: [String] = [
            "[mcp_servers.\(serverName)]",
            "url = \"http://127.0.0.1:\(port)/mcp\""
        ]
        if requireBearerAuth {
            lines.append("")
            lines.append("[mcp_servers.\(serverName).http_headers]")
            lines.append("Authorization = \"Bearer \(bearerToken)\"")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Generates a YAML client configuration snippet for YAML-based agent IDEs (e.g. Continue / Goose).
    public func clientConfigYAMLSnippet(serverName: String = "textra") -> String {
        var lines: [String] = [
            "mcpServers:",
            "  \(serverName):",
            "    url: \"http://127.0.0.1:\(port)/mcp\""
        ]
        if requireBearerAuth {
            lines.append("    headers:")
            lines.append("      Authorization: \"Bearer \(bearerToken)\"")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Runtime status of `MCPLocalServer`.
public nonisolated enum MCPServerStatus: Equatable, Sendable {
    case stopped
    case starting
    case running(port: Int)
    case failed(String)

    public var displayTitle: String {
        switch self {
        case .stopped:
            return "Stopped"
        case .starting:
            return "Starting..."
        case .running(let port):
            return "Running on 127.0.0.1:\(port)"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

/// Execution outcome recorded in the MCP Activity Log.
public nonisolated enum MCPActivityStatus: String, Codable, Hashable, Sendable {
    case ok
    case denied
    case error
}

/// Single entry shown in the MCP Activity Log inside Settings.
public nonisolated struct MCPActivityEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let method: String
    public let toolName: String?
    public let targetPath: String?
    public let summary: String
    public let status: MCPActivityStatus
    public let durationMs: Int

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        method: String,
        toolName: String? = nil,
        targetPath: String? = nil,
        summary: String,
        status: MCPActivityStatus,
        durationMs: Int
    ) {
        self.id = id
        self.timestamp = timestamp
        self.method = method
        self.toolName = toolName
        self.targetPath = targetPath
        self.summary = summary
        self.status = status
        self.durationMs = durationMs
    }
}

/// Cryptographically random Bearer token generator and constant-time comparator.
public nonisolated enum MCPTokenGenerator {
    public static func generate(byteCount: Int = 32) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return "txmcp_" + bytes.map { String(format: "%02x", $0) }.joined()
        }
        return "txmcp_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    public static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        var diff: UInt8 = a.count == b.count ? 0 : 1
        let maxCount = max(a.count, b.count)
        for i in 0..<maxCount {
            let ca = i < a.count ? a[i] : 0
            let cb = i < b.count ? b[i] : 0
            diff |= (ca ^ cb)
        }
        return diff == 0 && !a.isEmpty
    }
}

// MARK: - Dynamic Sendable JSON AST

/// Strongly typed, `Sendable` dynamic JSON representation for JSON-RPC 2.0 payloads.
public nonisolated enum MCPJSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([MCPJSONValue])
    case object([String: MCPJSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolVal = try? container.decode(Bool.self) {
            self = .bool(boolVal)
        } else if let intVal = try? container.decode(Int.self) {
            self = .int(intVal)
        } else if let doubleVal = try? container.decode(Double.self) {
            self = .double(doubleVal)
        } else if let stringVal = try? container.decode(String.self) {
            self = .string(stringVal)
        } else if let arrayVal = try? container.decode([MCPJSONValue].self) {
            self = .array(arrayVal)
        } else if let objVal = try? container.decode([String: MCPJSONValue].self) {
            self = .object(objVal)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let v):
            try container.encode(v)
        case .int(let v):
            try container.encode(v)
        case .double(let v):
            try container.encode(v)
        case .string(let v):
            try container.encode(v)
        case .array(let arr):
            try container.encode(arr)
        case .object(let obj):
            try container.encode(obj)
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        default: return nil
        }
    }

    public var arrayValue: [MCPJSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var objectValue: [String: MCPJSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    public subscript(key: String) -> MCPJSONValue? {
        if case .object(let dict) = self {
            return dict[key]
        }
        return nil
    }

    public func prettyJSONString() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}

// MARK: - JSON-RPC 2.0 & MCP Schema Models

public nonisolated struct MCPJSONRPCRequest: Codable, Equatable, Sendable {
    public let jsonrpc: String
    public let id: MCPJSONValue?
    public let method: String
    public let params: [String: MCPJSONValue]?

    public init(
        jsonrpc: String = "2.0",
        id: MCPJSONValue? = nil,
        method: String,
        params: [String: MCPJSONValue]? = nil
    ) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.method = method
        self.params = params
    }
}

public nonisolated struct MCPJSONRPCError: Codable, Equatable, Sendable {
    public let code: Int
    public let message: String
    public let data: MCPJSONValue?

    public init(code: Int, message: String, data: MCPJSONValue? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }
}

public nonisolated struct MCPJSONRPCResponse: Codable, Equatable, Sendable {
    public let jsonrpc: String
    public let id: MCPJSONValue
    public let result: MCPJSONValue?
    public let error: MCPJSONRPCError?

    public init(
        jsonrpc: String = "2.0",
        id: MCPJSONValue,
        result: MCPJSONValue? = nil,
        error: MCPJSONRPCError? = nil
    ) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.result = result
        self.error = error
    }
}

/// MCP 2025-03-26 Tool Annotations indicating safety characteristics to clients.
public nonisolated struct MCPToolAnnotations: Codable, Equatable, Sendable {
    public let title: String
    public let readOnlyHint: Bool
    public let destructiveHint: Bool
    public let idempotentHint: Bool
    public let openWorldHint: Bool

    public init(
        title: String,
        readOnlyHint: Bool,
        destructiveHint: Bool,
        idempotentHint: Bool,
        openWorldHint: Bool = false
    ) {
        self.title = title
        self.readOnlyHint = readOnlyHint
        self.destructiveHint = destructiveHint
        self.idempotentHint = idempotentHint
        self.openWorldHint = openWorldHint
    }
}

/// Full MCP tool specification combining catalog security metadata and JSON Schema.
public nonisolated struct MCPToolDefinition: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let description: String
    public let group: MCPToolGroup
    public let minimumPermission: MCPPermissionMode
    public let requiresTrashDeletionFlag: Bool
    public let requiresWebClipperPlugin: Bool
    public let requiresSourceSwitchingFlag: Bool
    public let requiresAppUIControlFlag: Bool
    public let annotations: MCPToolAnnotations
    public let inputSchema: MCPJSONValue

    public init(
        name: String,
        description: String,
        group: MCPToolGroup,
        minimumPermission: MCPPermissionMode,
        requiresTrashDeletionFlag: Bool = false,
        requiresWebClipperPlugin: Bool = false,
        requiresSourceSwitchingFlag: Bool = false,
        requiresAppUIControlFlag: Bool = false,
        annotations: MCPToolAnnotations,
        inputSchema: MCPJSONValue
    ) {
        self.name = name
        self.description = description
        self.group = group
        self.minimumPermission = minimumPermission
        self.requiresTrashDeletionFlag = requiresTrashDeletionFlag
        self.requiresWebClipperPlugin = requiresWebClipperPlugin
        self.requiresSourceSwitchingFlag = requiresSourceSwitchingFlag
        self.requiresAppUIControlFlag = requiresAppUIControlFlag
        self.annotations = annotations
        self.inputSchema = inputSchema
    }

    public func toMCPWireObject() -> MCPJSONValue {
        .object([
            "name": .string(name),
            "description": .string(description),
            "inputSchema": inputSchema,
            "annotations": .object([
                "title": .string(annotations.title),
                "readOnlyHint": .bool(annotations.readOnlyHint),
                "destructiveHint": .bool(annotations.destructiveHint),
                "idempotentHint": .bool(annotations.idempotentHint),
                "openWorldHint": .bool(annotations.openWorldHint)
            ])
        ])
    }
}

/// MCP Resource descriptor exposed by `resources/list`.
public nonisolated struct MCPResourceDescriptor: Equatable, Sendable {
    public let uri: String
    public let name: String
    public let mimeType: String
    public let description: String?

    public init(uri: String, name: String, mimeType: String, description: String? = nil) {
        self.uri = uri
        self.name = name
        self.mimeType = mimeType
        self.description = description
    }

    public func toMCPWireObject() -> MCPJSONValue {
        var dict: [String: MCPJSONValue] = [
            "uri": .string(uri),
            "name": .string(name),
            "mimeType": .string(mimeType)
        ]
        if let description {
            dict["description"] = .string(description)
        }
        return .object(dict)
    }
}

// MARK: - Source & Workspace UI Control DTOs

/// Summary of an already-authorized Textra Source (vault with saved bookmark).
public nonisolated struct MCPSourceSummary: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let isActive: Bool

    public init(id: String, name: String, isActive: Bool) {
        self.id = id
        self.name = name
        self.isActive = isActive
    }
}

/// Snapshot of Textra's live workspace UI layout and view state.
public nonisolated struct MCPWorkspaceUIState: Codable, Equatable, Sendable {
    public var activeSourceName: String?
    public var activeSourceID: String?
    public var activeNotePath: String?
    public var openTabs: [String]
    public var editorMode: String
    public var standardSubMode: String
    public var centerMode: String
    public var basesFolder: String?
    public var isLeftSidebarVisible: Bool
    public var leftSidebarTab: String
    public var isRightSidebarVisible: Bool
    public var rightSidebarTab: String
    public var splitMode: String
    public var secondaryNotePath: String?
    public var splitOrientation: String

    public init(
        activeSourceName: String? = nil,
        activeSourceID: String? = nil,
        activeNotePath: String? = nil,
        openTabs: [String] = [],
        editorMode: String = EditorMode.standard.rawValue,
        standardSubMode: String = StandardEditorSubMode.livePreview.rawValue,
        centerMode: String = "editor",
        basesFolder: String? = nil,
        isLeftSidebarVisible: Bool = true,
        leftSidebarTab: String = "explorer",
        isRightSidebarVisible: Bool = true,
        rightSidebarTab: String = "outline",
        splitMode: String = "none",
        secondaryNotePath: String? = nil,
        splitOrientation: String = "horizontal"
    ) {
        self.activeSourceName = activeSourceName
        self.activeSourceID = activeSourceID
        self.activeNotePath = activeNotePath
        self.openTabs = openTabs
        self.editorMode = editorMode
        self.standardSubMode = standardSubMode
        self.centerMode = centerMode
        self.basesFolder = basesFolder
        self.isLeftSidebarVisible = isLeftSidebarVisible
        self.leftSidebarTab = leftSidebarTab
        self.isRightSidebarVisible = isRightSidebarVisible
        self.rightSidebarTab = rightSidebarTab
        self.splitMode = splitMode
        self.secondaryNotePath = secondaryNotePath
        self.splitOrientation = splitOrientation
    }
}

/// Declarative mutation request applied to Textra's live workspace UI.
public nonisolated struct MCPWorkspaceUIUpdate: Equatable, Sendable {
    public var openNotePath: String?
    public var lineNumber: Int?
    public var editorMode: EditorMode?
    public var standardSubMode: StandardEditorSubMode?
    public var centerMode: String?
    public var basesFolder: String?
    public var isLeftSidebarVisible: Bool?
    public var leftSidebarTab: String?
    public var isRightSidebarVisible: Bool?
    public var rightSidebarTab: String?
    public var splitMode: String?
    public var secondaryNotePath: String?
    public var splitOrientation: String?

    public init(
        openNotePath: String? = nil,
        lineNumber: Int? = nil,
        editorMode: EditorMode? = nil,
        standardSubMode: StandardEditorSubMode? = nil,
        centerMode: String? = nil,
        basesFolder: String? = nil,
        isLeftSidebarVisible: Bool? = nil,
        leftSidebarTab: String? = nil,
        isRightSidebarVisible: Bool? = nil,
        rightSidebarTab: String? = nil,
        splitMode: String? = nil,
        secondaryNotePath: String? = nil,
        splitOrientation: String? = nil
    ) {
        self.openNotePath = openNotePath
        self.lineNumber = lineNumber
        self.editorMode = editorMode
        self.standardSubMode = standardSubMode
        self.centerMode = centerMode
        self.basesFolder = basesFolder
        self.isLeftSidebarVisible = isLeftSidebarVisible
        self.leftSidebarTab = leftSidebarTab
        self.isRightSidebarVisible = isRightSidebarVisible
        self.rightSidebarTab = rightSidebarTab
        self.splitMode = splitMode
        self.secondaryNotePath = secondaryNotePath
        self.splitOrientation = splitOrientation
    }
}
