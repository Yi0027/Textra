//
//  MCPPathGuard.swift
//  Textra
//
//  Enforces vault path containment, hidden-rule privacy, MCP scope lists, and strict SSRF +
//  DNS-rebinding-safe HTTP redirect validation for Web Clipper requests.
//

import Foundation
import Darwin

/// Errors surfaced by `MCPPathGuard`.
public nonisolated enum MCPGuardError: LocalizedError, Equatable, Sendable {
    case invalidPath(String)
    case hiddenByVaultRules(String)
    case blockedByMCPScope(String)
    case titleOnlyByMCPScope(String)
    case outsideAllowedWriteFolders(String)
    case unsafeURL(String)
    case networkFailure(String)

    public var errorDescription: String? {
        switch self {
        case .invalidPath(let msg): return msg
        case .hiddenByVaultRules(let path): return "Access denied: '\(path)' is hidden by Vault visibility rules."
        case .blockedByMCPScope(let path): return "Access denied: '\(path)' is blocked by MCP path permissions."
        case .titleOnlyByMCPScope(let path): return "Access denied: '\(path)' is restricted to title-only visibility in MCP settings."
        case .outsideAllowedWriteFolders(let path): return "Write denied: '\(path)' is outside MCP Allowed Write paths."
        case .unsafeURL(let msg): return msg
        case .networkFailure(let msg): return msg
        }
    }
}

/// Requested path access level for MCP guard checks.
public nonisolated enum MCPPathAccessMode: Sendable {
    case list
    case readContent
    case write
}

public nonisolated enum MCPPathGuard {
    private static let systemIgnoredComponents: Set<String> = [
        ".obsidian", ".textra", ".git", ".Trash", ".DS_Store"
    ]

    /// Normalizes a folder or file scope path for exact/prefix comparison.
    public static func normalizeScopePath(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    /// Normalizes a folder prefix for prefix comparison.
    public static func normalizeFolderPrefix(_ raw: String) -> String {
        normalizeScopePath(raw)
    }

    /// Validates a vault-relative file or folder path for safety, visibility, and MCP permissions.
    public static func validateRelativePath(
        _ rawPath: String,
        isWrite: Bool,
        allowFolderTarget: Bool = false,
        vaultRootURL: URL,
        vaultID: String?,
        visibilityConfig: VaultVisibilityConfig,
        mcpSettings: MCPBridgeSettings,
        fileManager: FileManager = .default
    ) -> Result<String, MCPGuardError> {
        validateRelativePath(
            rawPath,
            access: isWrite ? .write : .readContent,
            allowFolderTarget: allowFolderTarget,
            vaultRootURL: vaultRootURL,
            vaultID: vaultID,
            visibilityConfig: visibilityConfig,
            mcpSettings: mcpSettings,
            fileManager: fileManager
        )
    }

    /// Validates a vault-relative file or folder path with granular list vs content-read vs write enforcement.
    public static func validateRelativePath(
        _ rawPath: String,
        access: MCPPathAccessMode,
        allowFolderTarget: Bool = false,
        vaultRootURL: URL,
        vaultID: String?,
        visibilityConfig: VaultVisibilityConfig,
        mcpSettings: MCPBridgeSettings,
        fileManager: FileManager = .default
    ) -> Result<String, MCPGuardError> {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.invalidPath("Relative path must not be empty."))
        }
        guard !trimmed.contains("\0") else {
            return .failure(.invalidPath("Path contains null byte."))
        }
        guard !trimmed.hasPrefix("/") && !trimmed.hasPrefix("~") else {
            return .failure(.invalidPath("Path must be relative to the active vault."))
        }

        let normalizedSlashes = trimmed.replacingOccurrences(of: "\\", with: "/")
        let rawComponents = normalizedSlashes
            .split(separator: "/", omittingEmptySubsequences: false)
            .map(String.init)

        var cleanComponents: [String] = []
        for component in rawComponents {
            if component.isEmpty {
                if allowFolderTarget && component == rawComponents.last { continue }
                return .failure(.invalidPath("Path contains empty segments."))
            }
            if component == "." || component == ".." {
                return .failure(.invalidPath("Path traversal ('\(component)') is not allowed."))
            }
            if systemIgnoredComponents.contains(component) || component.hasPrefix(".") {
                return .failure(.invalidPath("Hidden or system path segment '\(component)' is not allowed."))
            }
            cleanComponents.append(component)
        }

        guard !cleanComponents.isEmpty else {
            return .failure(.invalidPath("Path must point to a valid item inside the vault."))
        }

        let normalizedPath = cleanComponents.joined(separator: "/")

        // Check symlink containment against canonicalized vault root.
        let canonicalRoot = vaultRootURL.standardizedFileURL.resolvingSymlinksInPath()
        let candidateURL = canonicalRoot.appendingPathComponent(normalizedPath)
        var cursorURL = candidateURL
        while !fileManager.fileExists(atPath: cursorURL.path) {
            let parent = cursorURL.deletingLastPathComponent()
            if parent.path == cursorURL.path { break }
            cursorURL = parent
        }
        let resolvedExisting = cursorURL.standardizedFileURL.resolvingSymlinksInPath()
        let rootPathWithSlash = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
        if resolvedExisting.path != canonicalRoot.path && !resolvedExisting.path.hasPrefix(rootPathWithSlash) {
            return .failure(.invalidPath("Path resolves outside the active vault root."))
        }

        // Enforce Vault visibility blacklists across every ancestor folder and the target item.
        if mcpSettings.respectVaultHiddenRules {
            var runningPath = ""
            for (index, segment) in cleanComponents.enumerated() {
                runningPath = runningPath.isEmpty ? segment : "\(runningPath)/\(segment)"
                let isDirSegment = allowFolderTarget ? true : (index < cleanComponents.count - 1)
                if VaultVisibilityMatcher.match(
                    name: segment,
                    relativePath: runningPath,
                    isDirectory: isDirSegment,
                    vaultID: vaultID,
                    config: visibilityConfig
                ) != nil {
                    return .failure(.hiddenByVaultRules(normalizedPath))
                }
            }
        }

        // 1. Enforce MCP Blocked Rules (completely invisible: no list, read, or write).
        if mcpSettings.blockedScopeRules.contains(where: { $0.matches(normalizedPath) }) {
            return .failure(.blockedByMCPScope(normalizedPath))
        }

        // 2. Enforce Title-Only Rules (listing allowed, content read and write rejected).
        if access != .list && mcpSettings.titleOnlyScopeRules.contains(where: { $0.matches(normalizedPath) }) {
            return .failure(.titleOnlyByMCPScope(normalizedPath))
        }

        // 3. Enforce Allowed Write Rules (when non-empty and operation mutates).
        let activeAllowRules = mcpSettings.allowedWriteScopeRules.filter { !normalizeScopePath($0.path).isEmpty }
        if access == .write && !activeAllowRules.isEmpty {
            let isAllowed = activeAllowRules.contains { rule in
                if rule.matches(normalizedPath) { return true }
                if allowFolderTarget {
                    let cleanRulePath = normalizeScopePath(rule.path)
                    return cleanRulePath.hasPrefix(normalizedPath + "/")
                }
                return false
            }
            if !isAllowed {
                return .failure(.outsideAllowedWriteFolders(normalizedPath))
            }
        }

        return .success(normalizedPath)
    }

    /// Checks whether a normalized relative path may appear in listings (allows title-only targets).
    public static func isPathListable(
        relativePath: String,
        vaultRootURL: URL,
        vaultID: String?,
        visibilityConfig: VaultVisibilityConfig,
        mcpSettings: MCPBridgeSettings
    ) -> Bool {
        if case .success = validateRelativePath(
            relativePath,
            access: .list,
            vaultRootURL: vaultRootURL,
            vaultID: vaultID,
            visibilityConfig: visibilityConfig,
            mcpSettings: mcpSettings
        ) {
            return true
        }
        return false
    }

    /// Checks whether a normalized relative path allows reading its contents.
    public static func isPathReadable(
        relativePath: String,
        vaultRootURL: URL,
        vaultID: String?,
        visibilityConfig: VaultVisibilityConfig,
        mcpSettings: MCPBridgeSettings
    ) -> Bool {
        if case .success = validateRelativePath(
            relativePath,
            access: .readContent,
            vaultRootURL: vaultRootURL,
            vaultID: vaultID,
            visibilityConfig: visibilityConfig,
            mcpSettings: mcpSettings
        ) {
            return true
        }
        return false
    }

    /// Returns `true` if `normalizedPath` matches an MCP Title-Only path rule.
    public static func isPathTitleOnly(normalizedPath: String, mcpSettings: MCPBridgeSettings) -> Bool {
        mcpSettings.titleOnlyScopeRules.contains { $0.matches(normalizedPath) }
    }

    /// Returns `true` if mutating `normalizedPath` requires interactive user confirmation.
    public static func requiresWriteConfirmation(normalizedPath: String, mcpSettings: MCPBridgeSettings) -> Bool {
        mcpSettings.confirmWriteScopeRules.contains { $0.matches(normalizedPath) }
    }

    // MARK: - SSRF & DNS Rebinding Protection

    /// Validates that `url` targets a public HTTP(S) host whose resolved IP addresses are all globally routable.
    public static func validatePublicWebURL(_ url: URL) -> Result<URL, MCPGuardError> {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return .failure(.unsafeURL("Only public http:// and https:// URLs are permitted."))
        }
        guard let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !host.isEmpty else {
            return .failure(.unsafeURL("URL is missing a valid hostname."))
        }

        let forbiddenHosts = ["localhost", "localhost.localdomain", "ip6-localhost", "ip6-loopback"]
        if forbiddenHosts.contains(host)
            || host.hasSuffix(".local")
            || host.hasSuffix(".internal")
            || host.hasSuffix(".localhost") {
            return .failure(.unsafeURL("Access to local or internal hostnames ('\(host)') is blocked."))
        }

        // Direct IP literal check before DNS resolution.
        if let literalIPv4 = parseIPv4(host) {
            if isPrivateOrReservedIPv4(literalIPv4) {
                return .failure(.unsafeURL("Access to private or loopback IPv4 address ('\(host)') is blocked."))
            }
            return .success(url)
        }
        if let literalIPv6 = parseIPv6(host) {
            if isPrivateOrReservedIPv6(literalIPv6) {
                return .failure(.unsafeURL("Access to private or loopback IPv6 address ('\(host)') is blocked."))
            }
            return .success(url)
        }

        // Resolve domain via getaddrinfo and ensure NO returned address is loopback, private, link-local, or reserved.
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM

        var resultPointer: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &resultPointer)
        guard status == 0, let head = resultPointer else {
            return .failure(.networkFailure("Could not resolve host '\(host)' safely."))
        }
        defer { freeaddrinfo(head) }

        var resolvedAnyAddress = false
        var cursor: UnsafeMutablePointer<addrinfo>? = head
        while let info = cursor {
            if let sa = info.pointee.ai_addr {
                if info.pointee.ai_family == AF_INET {
                    resolvedAnyAddress = true
                    var addr4 = sockaddr_in()
                    memcpy(&addr4, sa, MemoryLayout<sockaddr_in>.size)
                    let hostOrderIP = UInt32(bigEndian: addr4.sin_addr.s_addr)
                    if isPrivateOrReservedIPv4(hostOrderIP) {
                        return .failure(.unsafeURL("Host '\(host)' resolved to a non-public IPv4 address."))
                    }
                } else if info.pointee.ai_family == AF_INET6 {
                    resolvedAnyAddress = true
                    var addr6 = sockaddr_in6()
                    memcpy(&addr6, sa, MemoryLayout<sockaddr_in6>.size)
                    let bytes = withUnsafeBytes(of: addr6.sin6_addr) { Array($0) }
                    if isPrivateOrReservedIPv6(bytes) {
                        return .failure(.unsafeURL("Host '\(host)' resolved to a non-public IPv6 address."))
                    }
                }
            }
            cursor = info.pointee.ai_next
        }

        guard resolvedAnyAddress else {
            return .failure(.networkFailure("Host '\(host)' returned no usable IP addresses."))
        }
        return .success(url)
    }

    public static func parseIPv4(_ string: String) -> UInt32? {
        var addr = in_addr()
        let result = string.withCString { inet_pton(AF_INET, $0, &addr) }
        guard result == 1 else { return nil }
        return UInt32(bigEndian: addr.s_addr)
    }

    public static func parseIPv6(_ string: String) -> [UInt8]? {
        let stripped = string
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            .split(separator: "%", maxSplits: 1)
            .first
            .map(String.init) ?? string
        var addr = in6_addr()
        let result = stripped.withCString { inet_pton(AF_INET6, $0, &addr) }
        guard result == 1 else { return nil }
        return withUnsafeBytes(of: addr) { Array($0) }
    }

    public static func isPrivateOrReservedIPv4(_ ip: UInt32) -> Bool {
        let b0 = (ip >> 24) & 0xFF
        let b1 = (ip >> 16) & 0xFF

        if b0 == 0 { return true }                              // 0.0.0.0/8 ("this" network)
        if b0 == 10 { return true }                             // 10.0.0.0/8 (RFC1918)
        if b0 == 100 && (b1 >= 64 && b1 <= 127) { return true } // 100.64.0.0/10 (CGNAT RFC6598)
        if b0 == 127 { return true }                            // 127.0.0.0/8 (loopback)
        if b0 == 169 && b1 == 254 { return true }               // 169.254.0.0/16 (link-local / cloud metadata)
        if b0 == 172 && (b1 >= 16 && b1 <= 31) { return true }  // 172.16.0.0/12 (RFC1918)
        if b0 == 192 && b1 == 0 && ((ip >> 8) & 0xFF) == 0 { return true } // 192.0.0.0/24
        if b0 == 192 && b1 == 168 { return true }               // 192.168.0.0/16 (RFC1918)
        if b0 == 198 && (b1 == 18 || b1 == 19) { return true }  // 198.18.0.0/15 (benchmarking)
        if b0 >= 224 { return true }                            // Multicast (224+) & reserved (240+)
        return false
    }

    public static func isPrivateOrReservedIPv6(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 16 else { return true }
        let allZero = bytes.allSatisfy { $0 == 0 }
        if allZero { return true } // :: unspecified

        let isLoopback = bytes[0..<15].allSatisfy { $0 == 0 } && bytes[15] == 1
        if isLoopback { return true } // ::1 loopback

        // Unique Local Addresses: fc00::/7
        if (bytes[0] & 0xFE) == 0xFC { return true }
        // Link-Local: fe80::/10
        if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 { return true }
        // Multicast: ff00::/8
        if bytes[0] == 0xFF { return true }

        // IPv4-mapped IPv6 ::ffff:a.b.c.d
        let isIPv4Mapped = bytes[0..<10].allSatisfy { $0 == 0 } && bytes[10] == 0xFF && bytes[11] == 0xFF
        if isIPv4Mapped {
            let ipv4 = (UInt32(bytes[12]) << 24)
                | (UInt32(bytes[13]) << 16)
                | (UInt32(bytes[14]) << 8)
                | UInt32(bytes[15])
            return isPrivateOrReservedIPv4(ipv4)
        }

        return false
    }
}

/// Fetches public URLs while re-validating every HTTP redirect hop against SSRF & DNS rebinding.
public nonisolated final class MCPSafeWebFetcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let maxRedirects: Int
    private let timeoutSeconds: TimeInterval
    private let redirectLock = NSLock()
    private var redirectCountsByTaskID: [Int: Int] = [:]

    public init(maxRedirects: Int = 5, timeoutSeconds: TimeInterval = 20) {
        self.maxRedirects = maxRedirects
        self.timeoutSeconds = timeoutSeconds
    }

    public func fetchData(from rawURL: URL, maxBytes: Int = 5 * 1024 * 1024) async throws -> (Data, URL) {
        switch MCPPathGuard.validatePublicWebURL(rawURL) {
        case .success(let validatedURL):
            var request = URLRequest(url: validatedURL)
            request.timeoutInterval = timeoutSeconds
            request.setValue(
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) TextraMCP/1.0",
                forHTTPHeaderField: "User-Agent"
            )
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = timeoutSeconds
            config.timeoutIntervalForResource = timeoutSeconds * 2
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }

            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw MCPGuardError.networkFailure("Remote server returned HTTP \(http.statusCode).")
            }
            if data.count > maxBytes {
                throw MCPGuardError.networkFailure("Remote response exceeds maximum allowed size (\(maxBytes) bytes).")
            }
            let finalURL = response.url ?? validatedURL
            if case .failure(let err) = MCPPathGuard.validatePublicWebURL(finalURL) {
                throw err
            }
            return (data, finalURL)
        case .failure(let error):
            throw error
        }
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        redirectLock.lock()
        let nextCount = (redirectCountsByTaskID[task.taskIdentifier] ?? 0) + 1
        redirectCountsByTaskID[task.taskIdentifier] = nextCount
        redirectLock.unlock()

        guard nextCount <= maxRedirects,
              let targetURL = request.url,
              response.statusCode >= 300 && response.statusCode < 400 else {
            completionHandler(nil)
            return
        }

        switch MCPPathGuard.validatePublicWebURL(targetURL) {
        case .success:
            completionHandler(request)
        case .failure:
            completionHandler(nil)
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        redirectLock.lock()
        redirectCountsByTaskID.removeValue(forKey: task.taskIdentifier)
        redirectLock.unlock()
    }
}
