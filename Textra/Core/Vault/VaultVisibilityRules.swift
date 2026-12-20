//
//  VaultVisibilityRules.swift
//  Textra
//
//  Domain models and matcher for global/per-source auto-hide rules (name or Regex, scoped to
//  folders, files, or both) and per-source manual blacklists.
//

import Foundation

/// Target node type to which an auto-hide rule applies.
public nonisolated enum VaultHideTargetScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case both
    case foldersOnly
    case filesOnly

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .both: return "Files & Folders"
        case .foldersOnly: return "Folders Only"
        case .filesOnly: return "Files Only"
        }
    }
}

/// Configurable rule that automatically hides matching files and/or folders during vault scans.
public nonisolated struct VaultAutoHideRule: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var pattern: String
    public var scope: VaultHideTargetScope
    public var isRegex: Bool
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        pattern: String,
        scope: VaultHideTargetScope = .both,
        isRegex: Bool = false,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.pattern = pattern
        self.scope = scope
        self.isRegex = isRegex
        self.isEnabled = isEnabled
    }

    public func appliesTo(isDirectory: Bool) -> Bool {
        switch scope {
        case .both: return true
        case .foldersOnly: return isDirectory
        case .filesOnly: return !isDirectory
        }
    }
}

/// Persisted global and per-source visibility exclusions stored under Application Support JSON.
public nonisolated struct VaultVisibilityConfig: Codable, Equatable, Sendable {
    public var globalAutoRules: [VaultAutoHideRule]
    public var vaultAutoRulesByVaultID: [String: [VaultAutoHideRule]]
    public var manualHiddenPathsByVaultID: [String: [String]]

    public init(
        globalAutoRules: [VaultAutoHideRule] = [],
        vaultAutoRulesByVaultID: [String: [VaultAutoHideRule]] = [:],
        manualHiddenPathsByVaultID: [String: [String]] = [:]
    ) {
        self.globalAutoRules = globalAutoRules
        self.vaultAutoRulesByVaultID = vaultAutoRulesByVaultID
        self.manualHiddenPathsByVaultID = manualHiddenPathsByVaultID
    }

    public func vaultAutoRules(forVaultID vaultID: String?) -> [VaultAutoHideRule] {
        guard let vaultID, !vaultID.isEmpty else { return [] }
        return vaultAutoRulesByVaultID[vaultID] ?? []
    }

    public func manualHiddenPaths(forVaultID vaultID: String?) -> [String] {
        guard let vaultID, !vaultID.isEmpty else { return [] }
        return manualHiddenPathsByVaultID[vaultID] ?? []
    }

    public mutating func setVaultAutoRules(_ rules: [VaultAutoHideRule], forVaultID vaultID: String) {
        if rules.isEmpty {
            vaultAutoRulesByVaultID.removeValue(forKey: vaultID)
        } else {
            vaultAutoRulesByVaultID[vaultID] = rules
        }
    }

    public mutating func addManualHiddenPath(_ relativePath: String, forVaultID vaultID: String) {
        let normalized = Self.normalizePath(relativePath)
        guard !normalized.isEmpty else { return }
        var paths = manualHiddenPathsByVaultID[vaultID] ?? []
        if !paths.contains(where: { $0.caseInsensitiveCompare(normalized) == .orderedSame }) {
            paths.append(normalized)
            paths.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            manualHiddenPathsByVaultID[vaultID] = paths
        }
    }

    public mutating func removeManualHiddenPath(_ relativePath: String, forVaultID vaultID: String) {
        let normalized = Self.normalizePath(relativePath)
        guard var paths = manualHiddenPathsByVaultID[vaultID] else { return }
        paths.removeAll { $0.caseInsensitiveCompare(normalized) == .orderedSame }
        if paths.isEmpty {
            manualHiddenPathsByVaultID.removeValue(forKey: vaultID)
        } else {
            manualHiddenPathsByVaultID[vaultID] = paths
        }
    }

    public mutating func clearManualHiddenPaths(forVaultID vaultID: String) {
        manualHiddenPathsByVaultID.removeValue(forKey: vaultID)
    }

    public static func normalizePath(_ path: String) -> String {
        path.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }
}

/// Source category explaining why an item in the active vault is hidden.
public nonisolated enum HiddenItemCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case globalAutoRule
    case vaultAutoRule
    case manualBlacklist

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .globalAutoRule: return "Global Auto-Hide Rules"
        case .vaultAutoRule: return "Source Auto-Hide Rules"
        case .manualBlacklist: return "Manually Hidden"
        }
    }

    public var systemImage: String {
        switch self {
        case .globalAutoRule: return "globe"
        case .vaultAutoRule: return "folder.badge.gearshape"
        case .manualBlacklist: return "eye.slash"
        }
    }
}

/// Metadata for an item excluded during vault scanning so Settings can inspect or restore it.
public nonisolated struct HiddenVaultItem: Identifiable, Hashable, Sendable {
    public var id: String { relativePath }
    public let relativePath: String
    public let name: String
    public let kind: VaultFileKind
    public let category: HiddenItemCategory
    public let matchedRulePattern: String?

    public init(
        relativePath: String,
        name: String,
        kind: VaultFileKind,
        category: HiddenItemCategory,
        matchedRulePattern: String? = nil
    ) {
        self.relativePath = relativePath
        self.name = name
        self.kind = kind
        self.category = category
        self.matchedRulePattern = matchedRulePattern
    }
}

/// Result of matching a vault item against active visibility exclusions.
public nonisolated struct VaultVisibilityMatch: Equatable, Sendable {
    public let category: HiddenItemCategory
    public let matchedRulePattern: String?

    public init(category: HiddenItemCategory, matchedRulePattern: String?) {
        self.category = category
        self.matchedRulePattern = matchedRulePattern
    }
}

/// Pure matcher evaluating manual blacklists, source rules, and global rules.
public nonisolated enum VaultVisibilityMatcher {
    public static func isValidRegex(_ pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return (try? NSRegularExpression(pattern: trimmed, options: [.caseInsensitive])) != nil
    }

    public static func matchesRule(
        _ rule: VaultAutoHideRule,
        name: String,
        relativePath: String,
        isDirectory: Bool
    ) -> Bool {
        guard rule.isEnabled else { return false }
        let trimmed = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard rule.appliesTo(isDirectory: isDirectory) else { return false }

        if rule.isRegex {
            guard let regex = try? NSRegularExpression(pattern: trimmed, options: [.caseInsensitive]) else {
                return false
            }
            let nameRange = NSRange(name.startIndex..<name.endIndex, in: name)
            if regex.firstMatch(in: name, options: [], range: nameRange) != nil {
                return true
            }
            let pathRange = NSRange(relativePath.startIndex..<relativePath.endIndex, in: relativePath)
            return regex.firstMatch(in: relativePath, options: [], range: pathRange) != nil
        }

        if name.localizedCaseInsensitiveContains(trimmed) {
            return true
        }
        return relativePath.localizedCaseInsensitiveCompare(trimmed) == .orderedSame
    }

    public static func isPath(_ relativePath: String, coveredByAnyTarget targetPaths: [String]) -> Bool {
        let normalizedPath = VaultVisibilityConfig.normalizePath(relativePath)
        guard !normalizedPath.isEmpty else { return false }
        let lowerPath = normalizedPath.lowercased()
        for rawTarget in targetPaths {
            let normalizedTarget = VaultVisibilityConfig.normalizePath(rawTarget).lowercased()
            guard !normalizedTarget.isEmpty else { continue }
            if lowerPath == normalizedTarget || lowerPath.hasPrefix(normalizedTarget + "/") {
                return true
            }
        }
        return false
    }

    public static func match(
        name: String,
        relativePath: String,
        isDirectory: Bool,
        vaultID: String?,
        config: VaultVisibilityConfig
    ) -> VaultVisibilityMatch? {
        let manualPaths = config.manualHiddenPaths(forVaultID: vaultID)
        if isPath(relativePath, coveredByAnyTarget: manualPaths) {
            return VaultVisibilityMatch(category: .manualBlacklist, matchedRulePattern: nil)
        }

        for rule in config.vaultAutoRules(forVaultID: vaultID) {
            if matchesRule(rule, name: name, relativePath: relativePath, isDirectory: isDirectory) {
                return VaultVisibilityMatch(category: .vaultAutoRule, matchedRulePattern: rule.pattern)
            }
        }

        for rule in config.globalAutoRules {
            if matchesRule(rule, name: name, relativePath: relativePath, isDirectory: isDirectory) {
                return VaultVisibilityMatch(category: .globalAutoRule, matchedRulePattern: rule.pattern)
            }
        }

        return nil
    }

    /// Evaluates whether a vault-relative file path (and all its ancestor directories) passes visibility rules.
    public static func isRelativePathVisible(
        _ relativePath: String,
        vaultID: String?,
        config: VaultVisibilityConfig
    ) -> Bool {
        let normalized = VaultVisibilityConfig.normalizePath(relativePath)
        guard !normalized.isEmpty else { return false }
        let components = normalized.split(separator: "/").map(String.init)
        var running = ""
        for (idx, part) in components.enumerated() {
            running = running.isEmpty ? part : "\(running)/\(part)"
            let isDir = idx < components.count - 1
            if match(
                name: part,
                relativePath: running,
                isDirectory: isDir,
                vaultID: vaultID,
                config: config
            ) != nil {
                return false
            }
        }
        return true
    }
}
