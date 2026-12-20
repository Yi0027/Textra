//
//  AppSettings.swift
//  Textra
//
//  Platform-independent user preferences and feature toggles persisted in UserDefaults.
//

import Foundation
import Observation

/// Surface material preference for toolbars, floating overlays, and sidebars.
public nonisolated enum AppearanceSurfaceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case liquidGlass
    case standardBlur

    public var id: String { rawValue }
}

/// Visual color theme presets.
public nonisolated enum ThemePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case obsidianDark
    case warmPaper
    case midnightInk

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .system: return "System Adaptive"
        case .obsidianDark: return "Obsidian Graphite"
        case .warmPaper: return "Warm Paper"
        case .midnightInk: return "Midnight Ink"
        }
    }
}

/// Accent color preference across the app.
public nonisolated enum AccentColorPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case purple
    case blue
    case teal
    case green
    case orange
    case pink
    case red

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .system:
            #if os(iOS)
            return "System Accent"
            #else
            return "System Accent (macOS)"
            #endif
        case .purple: return "Purple"
        case .blue: return "Blue"
        case .teal: return "Teal"
        case .green: return "Green"
        case .orange: return "Orange"
        case .pink: return "Pink"
        case .red: return "Red"
        }
    }
}

/// Top-level editor experience mode.
public nonisolated enum EditorMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case simplified

    public var id: String { rawValue }
}

/// Sub-mode inside Standard Markdown editing.
public nonisolated enum StandardEditorSubMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case livePreview
    case rawSource
    case reading

    public var id: String { rawValue }
}

/// Preferred typography family for Reading View and notes.
public nonisolated enum EditorFontFamily: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case serif
    case rounded
    case monospaced

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .system: return "Sans Serif (System)"
        case .serif: return "Serif (Editorial)"
        case .rounded: return "Rounded"
        case .monospaced: return "Monospace"
        }
    }
}

/// Configurable rules for the built-in HTML ↔ Markdown Converter plugin.
public nonisolated struct HTMLConverterSettings: Codable, Equatable, Sendable {
    public var preserveNonEquivalents: Bool
    public var convertHeadings: Bool
    public var convertEmphasis: Bool
    public var convertLinksAndImages: Bool
    public var convertLists: Bool
    public var convertBlockquotesAndHR: Bool
    public var convertCodeBlocks: Bool
    public var convertTables: Bool
    public var convertLineBreaks: Bool
    public var convertTextraExtensions: Bool

    public init(
        preserveNonEquivalents: Bool = true,
        convertHeadings: Bool = true,
        convertEmphasis: Bool = true,
        convertLinksAndImages: Bool = true,
        convertLists: Bool = true,
        convertBlockquotesAndHR: Bool = true,
        convertCodeBlocks: Bool = true,
        convertTables: Bool = true,
        convertLineBreaks: Bool = true,
        convertTextraExtensions: Bool = true
    ) {
        self.preserveNonEquivalents = preserveNonEquivalents
        self.convertHeadings = convertHeadings
        self.convertEmphasis = convertEmphasis
        self.convertLinksAndImages = convertLinksAndImages
        self.convertLists = convertLists
        self.convertBlockquotesAndHR = convertBlockquotesAndHR
        self.convertCodeBlocks = convertCodeBlocks
        self.convertTables = convertTables
        self.convertLineBreaks = convertLineBreaks
        self.convertTextraExtensions = convertTextraExtensions
    }

    private enum CodingKeys: String, CodingKey {
        case preserveNonEquivalents
        case convertHeadings
        case convertEmphasis
        case convertLinksAndImages
        case convertLists
        case convertBlockquotesAndHR
        case convertCodeBlocks
        case convertTables
        case convertLineBreaks
        case convertTextraExtensions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.preserveNonEquivalents = try c.decodeIfPresent(Bool.self, forKey: .preserveNonEquivalents) ?? true
        self.convertHeadings = try c.decodeIfPresent(Bool.self, forKey: .convertHeadings) ?? true
        self.convertEmphasis = try c.decodeIfPresent(Bool.self, forKey: .convertEmphasis) ?? true
        self.convertLinksAndImages = try c.decodeIfPresent(Bool.self, forKey: .convertLinksAndImages) ?? true
        self.convertLists = try c.decodeIfPresent(Bool.self, forKey: .convertLists) ?? true
        self.convertBlockquotesAndHR = try c.decodeIfPresent(Bool.self, forKey: .convertBlockquotesAndHR) ?? true
        self.convertCodeBlocks = try c.decodeIfPresent(Bool.self, forKey: .convertCodeBlocks) ?? true
        self.convertTables = try c.decodeIfPresent(Bool.self, forKey: .convertTables) ?? true
        self.convertLineBreaks = try c.decodeIfPresent(Bool.self, forKey: .convertLineBreaks) ?? true
        self.convertTextraExtensions = try c.decodeIfPresent(Bool.self, forKey: .convertTextraExtensions) ?? true
    }
}

/// Configurable rules for the built-in Markdown Linter plugin.
public nonisolated struct LinterSettings: Codable, Equatable, Sendable {
    public var lintOnManualSave: Bool
    public var trimTrailingWhitespace: Bool
    public var preserveTwoSpaceHardBreaks: Bool
    public var collapseMultipleBlankLines: Bool
    public var ensureSingleTrailingNewline: Bool
    public var normalizeHeadingSpacing: Bool
    public var normalizeBulletListMarkers: Bool
    public var alignMarkdownTables: Bool
    public var formatHTMLIndentation: Bool
    public var normalizeFrontmatterTags: Bool
    public var updateModifiedTimestamp: Bool

    public init(
        lintOnManualSave: Bool = false,
        trimTrailingWhitespace: Bool = true,
        preserveTwoSpaceHardBreaks: Bool = true,
        collapseMultipleBlankLines: Bool = true,
        ensureSingleTrailingNewline: Bool = true,
        normalizeHeadingSpacing: Bool = true,
        normalizeBulletListMarkers: Bool = true,
        alignMarkdownTables: Bool = true,
        formatHTMLIndentation: Bool = true,
        normalizeFrontmatterTags: Bool = true,
        updateModifiedTimestamp: Bool = false
    ) {
        self.lintOnManualSave = lintOnManualSave
        self.trimTrailingWhitespace = trimTrailingWhitespace
        self.preserveTwoSpaceHardBreaks = preserveTwoSpaceHardBreaks
        self.collapseMultipleBlankLines = collapseMultipleBlankLines
        self.ensureSingleTrailingNewline = ensureSingleTrailingNewline
        self.normalizeHeadingSpacing = normalizeHeadingSpacing
        self.normalizeBulletListMarkers = normalizeBulletListMarkers
        self.alignMarkdownTables = alignMarkdownTables
        self.formatHTMLIndentation = formatHTMLIndentation
        self.normalizeFrontmatterTags = normalizeFrontmatterTags
        self.updateModifiedTimestamp = updateModifiedTimestamp
    }

    private enum CodingKeys: String, CodingKey {
        case lintOnManualSave
        case trimTrailingWhitespace
        case preserveTwoSpaceHardBreaks
        case collapseMultipleBlankLines
        case ensureSingleTrailingNewline
        case normalizeHeadingSpacing
        case normalizeBulletListMarkers
        case alignMarkdownTables
        case formatHTMLIndentation
        case normalizeFrontmatterTags
        case updateModifiedTimestamp
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.lintOnManualSave = try c.decodeIfPresent(Bool.self, forKey: .lintOnManualSave) ?? false
        self.trimTrailingWhitespace = try c.decodeIfPresent(Bool.self, forKey: .trimTrailingWhitespace) ?? true
        self.preserveTwoSpaceHardBreaks = try c.decodeIfPresent(Bool.self, forKey: .preserveTwoSpaceHardBreaks) ?? true
        self.collapseMultipleBlankLines = try c.decodeIfPresent(Bool.self, forKey: .collapseMultipleBlankLines) ?? true
        self.ensureSingleTrailingNewline = try c.decodeIfPresent(Bool.self, forKey: .ensureSingleTrailingNewline) ?? true
        self.normalizeHeadingSpacing = try c.decodeIfPresent(Bool.self, forKey: .normalizeHeadingSpacing) ?? true
        self.normalizeBulletListMarkers = try c.decodeIfPresent(Bool.self, forKey: .normalizeBulletListMarkers) ?? true
        self.alignMarkdownTables = try c.decodeIfPresent(Bool.self, forKey: .alignMarkdownTables) ?? true
        self.formatHTMLIndentation = try c.decodeIfPresent(Bool.self, forKey: .formatHTMLIndentation) ?? true
        self.normalizeFrontmatterTags = try c.decodeIfPresent(Bool.self, forKey: .normalizeFrontmatterTags) ?? true
        self.updateModifiedTimestamp = try c.decodeIfPresent(Bool.self, forKey: .updateModifiedTimestamp) ?? false
    }
}

/// Output format used by Outliner and Advanced Tables when creating or saving blocks.
public nonisolated enum OutlinerTablesOutputFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case markdown
    case html

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .markdown: return "Markdown"
        case .html: return "HTML"
        }
    }
}

/// Conversion output style used by the Web Clipper.
public nonisolated enum WebClipperMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case pureMarkdown
    case textraEnhanced
    case richHTML

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .pureMarkdown: return "Pure Markdown"
        case .textraEnhanced: return "Textra Enhanced (Plugins & Tags)"
        case .richHTML: return "Rich HTML (Textra Native)"
        }
    }
}

/// Persistent defaults for the Web Clipper (URL to Markdown) plugin.
public nonisolated struct WebClipperSettings: Codable, Equatable, Sendable {
    public var defaultMode: WebClipperMode
    public var targetFolder: String
    public var downloadImagesLocally: Bool
    public var includeFrontmatter: Bool

    public init(
        defaultMode: WebClipperMode = .textraEnhanced,
        targetFolder: String = "Clippings",
        downloadImagesLocally: Bool = false,
        includeFrontmatter: Bool = true
    ) {
        self.defaultMode = defaultMode
        self.targetFolder = targetFolder
        self.downloadImagesLocally = downloadImagesLocally
        self.includeFrontmatter = includeFrontmatter
    }
}

/// Configuration for the On-device RAG (Semantic Related Notes) built-in plugin.
public nonisolated struct SemanticSearchSettings: Codable, Equatable, Sendable {
    public var maxResults: Int
    public var minSimilarityThreshold: Double
    public var hideAlreadyLinkedNotes: Bool
    public var preferContextualEmbeddings: Bool

    public init(
        maxResults: Int = 8,
        minSimilarityThreshold: Double = 0.22,
        hideAlreadyLinkedNotes: Bool = false,
        preferContextualEmbeddings: Bool = true
    ) {
        self.maxResults = maxResults
        self.minSimilarityThreshold = minSimilarityThreshold
        self.hideAlreadyLinkedNotes = hideAlreadyLinkedNotes
        self.preferContextualEmbeddings = preferContextualEmbeddings
    }
}

/// Central observable settings store shared across the application.
@Observable
public final class AppSettings {
    private enum Keys {
        static let surfaceMode = "textra.appearance.surfaceMode"
        static let themePreset = "textra.appearance.themePreset"
        static let accentColorPreference = "textra.appearance.accentColor"
        static let defaultEditorMode = "textra.editor.defaultMode"
        static let defaultStandardSubMode = "textra.editor.defaultStandardSubMode"
        static let syntaxExtensions = "textra.syntax.extensions"
        static let enabledPlugins = "textra.plugins.enabled"
        static let knownPlugins = "textra.plugins.known"
        static let linterSettings = "textra.plugins.linterSettings"
        static let webClipperSettings = "textra.plugins.webClipperSettings"
        static let htmlConverterSettings = "textra.plugins.htmlConverterSettings"
        static let semanticSearchSettings = "textra.plugins.semanticSearchSettings"
        static let hasCompletedOnboarding = "textra.onboarding.completed"
        static let editorFontSize = "textra.editor.fontSize"
        static let editorLineSpacing = "textra.editor.lineSpacing"
        static let showLineNumbersInRawMode = "textra.editor.showLineNumbersRaw"
        static let dailyNotesFolder = "textra.vault.dailyNotesFolder"
        static let templatesFolder = "textra.vault.templatesFolder"
        static let editorFontFamily = "textra.style.fontFamily"
        static let editorMaxWidth = "textra.style.maxWidth"
        static let headingScale = "textra.style.headingScale"
        static let compactSidebar = "textra.style.compactSidebar"
        static let enableFolderNotes = "textra.folderNotes.enabled"
        static let hasDismissedEncryptionNotice = "textra.security.dismissedEncryptNotice"
        static let encryptedNoteAutoLockMinutes = "textra.security.autoLockMinutes"
        static let lockEncryptedNotesOnSystemSleep = "textra.security.lockOnSleep"
        static let urlSchemeRequireWriteConfirmation = "textra.integrations.urlConfirmWrite"
        static let spotlightIndexingEnabled = "textra.integrations.spotlightEnabled"
        static let voiceAttachmentsFolder = "textra.voice.attachmentsFolder"
        static let voicePreferredLocaleIdentifier = "textra.voice.preferredLocale"
        static let voiceDefaultCaptureMode = "textra.voice.defaultMode"
        static let voiceAllowCloudSpeechFallback = "textra.voice.allowCloudFallback"
        static let outlinerTablesOutputFormat = "textra.plugins.outlinerTablesOutputFormat"
        static let watchSyncEnabled = "textra.watch.syncEnabled"
        static let watchSyncScope = "textra.watch.syncScope"
        static let watchSyncFolder = "textra.watch.syncFolder"
        static let watchCaptureFolder = "textra.watch.captureFolder"
        static let watchLockedNotePolicy = "textra.watch.lockedNotePolicy"
    }

    private let defaults: UserDefaults
    private let storageDirectory: URL

    /// True when the running OS supports native macOS 26 Liquid Glass APIs.
    public static var isLiquidGlassSupported: Bool {
        #if os(macOS)
        if #available(macOS 26.0, *) {
            return true
        }
        return false
        #elseif os(iOS)
        if #available(iOS 26.0, *) {
            return true
        }
        return false
        #else
        return false
        #endif
    }

    public var surfaceMode: AppearanceSurfaceMode {
        didSet { persist(surfaceMode.rawValue, forKey: Keys.surfaceMode) }
    }

    /// Resolves the effective surface taking OS capabilities into account.
    public var effectiveSurfaceMode: AppearanceSurfaceMode {
        Self.isLiquidGlassSupported ? surfaceMode : .standardBlur
    }

    public var useLiquidGlass: Bool {
        get { effectiveSurfaceMode == .liquidGlass }
        set {
            surfaceMode = newValue ? .liquidGlass : .standardBlur
        }
    }

    public var themePreset: ThemePreset {
        didSet { persist(themePreset.rawValue, forKey: Keys.themePreset) }
    }

    public var accentColorPreference: AccentColorPreference {
        didSet { persist(accentColorPreference.rawValue, forKey: Keys.accentColorPreference) }
    }

    public var defaultEditorMode: EditorMode {
        didSet { persist(defaultEditorMode.rawValue, forKey: Keys.defaultEditorMode) }
    }

    public var defaultStandardSubMode: StandardEditorSubMode {
        didSet { persist(defaultStandardSubMode.rawValue, forKey: Keys.defaultStandardSubMode) }
    }

    public var syntaxExtensions: SyntaxExtensionSettings {
        didSet { persistCodable(syntaxExtensions, forKey: Keys.syntaxExtensions) }
    }

    public var enabledPlugins: Set<BuiltInPluginID> {
        didSet {
            let rawList = enabledPlugins.map(\.rawValue).sorted()
            persistCodable(rawList, forKey: Keys.enabledPlugins)
        }
    }

    public var hasCompletedOnboarding: Bool {
        didSet { persist(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    public var editorFontSize: Double {
        didSet { persist(editorFontSize, forKey: Keys.editorFontSize) }
    }

    public var editorLineSpacing: Double {
        didSet { persist(editorLineSpacing, forKey: Keys.editorLineSpacing) }
    }

    public var showLineNumbersInRawMode: Bool {
        didSet { persist(showLineNumbersInRawMode, forKey: Keys.showLineNumbersInRawMode) }
    }

    public var dailyNotesFolder: String {
        didSet { persist(dailyNotesFolder, forKey: Keys.dailyNotesFolder) }
    }

    public var templatesFolder: String {
        didSet { persist(templatesFolder, forKey: Keys.templatesFolder) }
    }

    public var folderTemplateRules: [FolderTemplateRule] {
        didSet { persistJSON(folderTemplateRules, filename: "folder_template_rules.json") }
    }

    public var editorFontFamily: EditorFontFamily {
        didSet { persist(editorFontFamily.rawValue, forKey: Keys.editorFontFamily) }
    }

    public var editorMaxWidth: Double {
        didSet { persist(editorMaxWidth, forKey: Keys.editorMaxWidth) }
    }

    public var headingScale: Double {
        didSet { persist(headingScale, forKey: Keys.headingScale) }
    }

    public var compactSidebar: Bool {
        didSet { persist(compactSidebar, forKey: Keys.compactSidebar) }
    }

    /// Custom SF Symbol or emoji icon overrides keyed by vault-relative path (Iconize).
    public var customNodeIcons: [String: String] {
        didSet { persistJSON(customNodeIcons, filename: "node_icons.json") }
    }

    /// When enabled, clicking a folder can open or create `<FolderName>/<FolderName>.md` (Folder Notes).
    public var enableFolderNotes: Bool {
        didSet { persist(enableFolderNotes, forKey: Keys.enableFolderNotes) }
    }

    /// Suppresses the first-time modal explaining search/recovery/MCP limitations on encrypted notes.
    public var hasDismissedEncryptionNotice: Bool {
        didSet { persist(hasDismissedEncryptionNotice, forKey: Keys.hasDismissedEncryptionNotice) }
    }

    /// Inactivity auto-lock timeout (in minutes) for unlocked encrypted notes; `0` means manual lock only.
    public var encryptedNoteAutoLockMinutes: Int {
        didSet {
            let clamped = min(max(encryptedNoteAutoLockMinutes, 0), 240)
            if clamped != encryptedNoteAutoLockMinutes {
                encryptedNoteAutoLockMinutes = clamped
                return
            }
            persist(clamped, forKey: Keys.encryptedNoteAutoLockMinutes)
        }
    }

    /// Automatically locks all unlocked encrypted notes when macOS sleeps or locks the screen.
    public var lockEncryptedNotesOnSystemSleep: Bool {
        didSet { persist(lockEncryptedNotesOnSystemSleep, forKey: Keys.lockEncryptedNotesOnSystemSleep) }
    }

    /// Prompts for confirmation before external `textra://` links create or append notes.
    public var urlSchemeRequireWriteConfirmation: Bool {
        didSet { persist(urlSchemeRequireWriteConfirmation, forKey: Keys.urlSchemeRequireWriteConfirmation) }
    }

    /// Enables indexing visible unencrypted notes into macOS Spotlight via CoreSpotlight.
    public var spotlightIndexingEnabled: Bool {
        didSet { persist(spotlightIndexingEnabled, forKey: Keys.spotlightIndexingEnabled) }
    }

    /// Vault-relative folder where recorded `.m4a` voice attachments are stored.
    public var voiceAttachmentsFolder: String {
        didSet { persist(voiceAttachmentsFolder, forKey: Keys.voiceAttachmentsFolder) }
    }

    /// Preferred engine + BCP-47 option ID (`smart::...` or `standard::...`) for on-device speech transcription.
    public var voicePreferredLocaleIdentifier: String {
        didSet { persist(voicePreferredLocaleIdentifier, forKey: Keys.voicePreferredLocaleIdentifier) }
    }

    /// Default capture mode (`audioAndTranscript` or `transcriptOnly`) when opening Voice Notes.
    public var voiceDefaultCaptureMode: VoiceCaptureMode {
        didSet { persist(voiceDefaultCaptureMode.rawValue, forKey: Keys.voiceDefaultCaptureMode) }
    }

    /// Allows Speech framework fallback beyond strictly offline recognition packs when opted in.
    public var voiceAllowCloudSpeechFallback: Bool {
        didSet { persist(voiceAllowCloudSpeechFallback, forKey: Keys.voiceAllowCloudSpeechFallback) }
    }

    /// Rules and behavior toggles for the built-in Markdown Linter plugin.
    public var linterSettings: LinterSettings {
        didSet { persistCodable(linterSettings, forKey: Keys.linterSettings) }
    }

    /// Default preferences for the built-in Web Clipper plugin.
    public var webClipperSettings: WebClipperSettings {
        didSet { persistCodable(webClipperSettings, forKey: Keys.webClipperSettings) }
    }

    /// Preferences for the built-in HTML ↔ Markdown Converter plugin.
    public var htmlConverterSettings: HTMLConverterSettings {
        didSet { persistCodable(htmlConverterSettings, forKey: Keys.htmlConverterSettings) }
    }

    /// Default format (`Markdown` or `HTML`) produced by Outliner and Advanced Tables.
    public var outlinerTablesOutputFormat: OutlinerTablesOutputFormat {
        didSet { persist(outlinerTablesOutputFormat.rawValue, forKey: Keys.outlinerTablesOutputFormat) }
    }

    public var watchSyncEnabled: Bool {
        didSet { persist(watchSyncEnabled, forKey: Keys.watchSyncEnabled) }
    }

    public var watchSyncScope: WatchSyncScope {
        didSet { persist(watchSyncScope.rawValue, forKey: Keys.watchSyncScope) }
    }

    public var watchSyncFolder: String {
        didSet { persist(watchSyncFolder, forKey: Keys.watchSyncFolder) }
    }

    public var watchCaptureFolder: String {
        didSet { persist(watchCaptureFolder, forKey: Keys.watchCaptureFolder) }
    }

    public var watchLockedNotePolicy: WatchLockedNotePolicy {
        didSet { persist(watchLockedNotePolicy.rawValue, forKey: Keys.watchLockedNotePolicy) }
    }

    /// Preferences for the built-in Semantic Related Notes (On-device RAG) plugin.
    public var semanticSearchSettings: SemanticSearchSettings {
        didSet { persistCodable(semanticSearchSettings, forKey: Keys.semanticSearchSettings) }
    }

    /// Global and per-source auto-hide rules and manual blacklists persisted in external JSON.
    public var vaultVisibilityConfig: VaultVisibilityConfig {
        didSet { persistJSON(vaultVisibilityConfig, filename: "vault_visibility_rules.json") }
    }

    /// Localhost MCP Bridge server, permission, and scope settings persisted securely with 0600 permissions.
    public var mcpBridgeSettings: MCPBridgeSettings {
        didSet { persistJSON(mcpBridgeSettings, filename: "mcp_bridge_config.json", posixPermissions: 0o600) }
    }

    public init(defaults: UserDefaults = .standard, storageDirectoryOverride: URL? = nil) {
        self.defaults = defaults
        if let storageDirectoryOverride {
            self.storageDirectory = storageDirectoryOverride
        } else {
            let fm = FileManager.default
            let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            self.storageDirectory = base.appendingPathComponent("Textra", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.storageDirectory, withIntermediateDirectories: true)

        if let rawSurface = defaults.string(forKey: Keys.surfaceMode),
           let parsedSurface = AppearanceSurfaceMode(rawValue: rawSurface) {
            self.surfaceMode = parsedSurface
        } else {
            self.surfaceMode = Self.isLiquidGlassSupported ? .liquidGlass : .standardBlur
        }

        if let rawTheme = defaults.string(forKey: Keys.themePreset),
           let parsedTheme = ThemePreset(rawValue: rawTheme) {
            self.themePreset = parsedTheme
        } else {
            self.themePreset = .system
        }

        if let rawAccent = defaults.string(forKey: Keys.accentColorPreference),
           let parsedAccent = AccentColorPreference(rawValue: rawAccent) {
            self.accentColorPreference = parsedAccent
        } else {
            self.accentColorPreference = .system
        }

        if let rawMode = defaults.string(forKey: Keys.defaultEditorMode),
           let parsedMode = EditorMode(rawValue: rawMode) {
            self.defaultEditorMode = parsedMode
        } else {
            self.defaultEditorMode = .standard
        }

        if let rawSub = defaults.string(forKey: Keys.defaultStandardSubMode),
           let parsedSub = StandardEditorSubMode(rawValue: rawSub) {
            self.defaultStandardSubMode = parsedSub
        } else {
            self.defaultStandardSubMode = .livePreview
        }

        var resolvedSyntaxExtensions: SyntaxExtensionSettings
        if let data = defaults.data(forKey: Keys.syntaxExtensions),
           let decoded = try? JSONDecoder().decode(SyntaxExtensionSettings.self, from: data) {
            resolvedSyntaxExtensions = decoded
        } else {
            resolvedSyntaxExtensions = .allEnabled
        }

        var resolvedEnabledPlugins: Set<BuiltInPluginID>
        var shouldPersistEnabledPlugins = false
        if let data = defaults.data(forKey: Keys.enabledPlugins),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            resolvedEnabledPlugins = Set(decoded.compactMap(BuiltInPluginID.init(rawValue:)))
        } else {
            resolvedEnabledPlugins = BuiltInPluginRegistry.defaultEnabledSet
            shouldPersistEnabledPlugins = true
        }

        let knownPluginRawValues: Set<String>
        if let knownData = defaults.data(forKey: Keys.knownPlugins),
           let decodedKnown = try? JSONDecoder().decode([String].self, from: knownData) {
            knownPluginRawValues = Set(decodedKnown)
        } else {
            // Legacy preference files before `knownPlugins` existed: treat only previously released plugins as known
            // so newly added default-enabled plugins auto-enable without re-enabling user-disabled plugins.
            knownPluginRawValues = Set(
                BuiltInPluginID.allCases
                    .filter { $0 != .linter && $0 != .webClipper && $0 != .semanticSearch }
                    .map(\.rawValue)
            )
        }

        for descriptor in BuiltInPluginRegistry.allPlugins where !knownPluginRawValues.contains(descriptor.id.rawValue) {
            if descriptor.defaultEnabled {
                resolvedEnabledPlugins.insert(descriptor.id)
                shouldPersistEnabledPlugins = true
            }
        }
        self.enabledPlugins = resolvedEnabledPlugins
        resolvedSyntaxExtensions.htmlTagsPluginEnabled = resolvedEnabledPlugins.contains(.detailsMarkdown)
        self.syntaxExtensions = resolvedSyntaxExtensions
        if shouldPersistEnabledPlugins {
            let rawList = resolvedEnabledPlugins.map(\.rawValue).sorted()
            if let encoded = try? JSONEncoder().encode(rawList) {
                defaults.set(encoded, forKey: Keys.enabledPlugins)
            }
        }
        let allKnownRaw = BuiltInPluginID.allCases.map(\.rawValue).sorted()
        if allKnownRaw != knownPluginRawValues.sorted(),
           let encodedKnown = try? JSONEncoder().encode(allKnownRaw) {
            defaults.set(encodedKnown, forKey: Keys.knownPlugins)
        }

        if let data = defaults.data(forKey: Keys.linterSettings),
           let decoded = try? JSONDecoder().decode(LinterSettings.self, from: data) {
            self.linterSettings = decoded
        } else {
            self.linterSettings = LinterSettings()
        }

        if let data = defaults.data(forKey: Keys.webClipperSettings),
           let decoded = try? JSONDecoder().decode(WebClipperSettings.self, from: data) {
            self.webClipperSettings = decoded
        } else {
            self.webClipperSettings = WebClipperSettings()
        }

        if let data = defaults.data(forKey: Keys.htmlConverterSettings),
           let decoded = try? JSONDecoder().decode(HTMLConverterSettings.self, from: data) {
            self.htmlConverterSettings = decoded
        } else {
            self.htmlConverterSettings = HTMLConverterSettings()
        }

        if let data = defaults.data(forKey: Keys.semanticSearchSettings),
           let decoded = try? JSONDecoder().decode(SemanticSearchSettings.self, from: data) {
            self.semanticSearchSettings = decoded
        } else {
            self.semanticSearchSettings = SemanticSearchSettings()
        }

        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)

        let storedFontSize = defaults.double(forKey: Keys.editorFontSize)
        self.editorFontSize = storedFontSize > 8 ? storedFontSize : 15.0

        let storedLineSpacing = defaults.double(forKey: Keys.editorLineSpacing)
        self.editorLineSpacing = storedLineSpacing > 0 ? storedLineSpacing : 5.0

        if defaults.object(forKey: Keys.showLineNumbersInRawMode) != nil {
            self.showLineNumbersInRawMode = defaults.bool(forKey: Keys.showLineNumbersInRawMode)
        } else {
            self.showLineNumbersInRawMode = true
        }

        self.dailyNotesFolder = defaults.string(forKey: Keys.dailyNotesFolder) ?? "Daily Notes"
        self.templatesFolder = defaults.string(forKey: Keys.templatesFolder) ?? "Templates"

        self.folderTemplateRules = Self.loadJSON(
            from: storageDirectory.appendingPathComponent("folder_template_rules.json")
        ) ?? []

        self.vaultVisibilityConfig = Self.loadJSON(
            from: storageDirectory.appendingPathComponent("vault_visibility_rules.json")
        ) ?? VaultVisibilityConfig()

        let mcpConfigURL = storageDirectory.appendingPathComponent("mcp_bridge_config.json")
        let loadedMCP: MCPBridgeSettings
        var shouldPersistInitialMCP = false
        if let existingMCP: MCPBridgeSettings = Self.loadJSON(from: mcpConfigURL) {
            loadedMCP = existingMCP
        } else {
            loadedMCP = MCPBridgeSettings()
            shouldPersistInitialMCP = true
        }
        self.mcpBridgeSettings = loadedMCP
        if shouldPersistInitialMCP {
            Self.writeJSON(loadedMCP, to: mcpConfigURL, posixPermissions: 0o600)
        }

        if let rawFamily = defaults.string(forKey: Keys.editorFontFamily),
           let parsedFamily = EditorFontFamily(rawValue: rawFamily) {
            self.editorFontFamily = parsedFamily
        } else {
            self.editorFontFamily = .system
        }

        let storedWidth = defaults.double(forKey: Keys.editorMaxWidth)
        self.editorMaxWidth = storedWidth >= 520 ? storedWidth : 780.0

        let storedHeadingScale = defaults.double(forKey: Keys.headingScale)
        self.headingScale = storedHeadingScale >= 0.8 ? storedHeadingScale : 1.0

        self.compactSidebar = defaults.bool(forKey: Keys.compactSidebar)

        self.customNodeIcons = Self.loadJSON(
            from: storageDirectory.appendingPathComponent("node_icons.json")
        ) ?? [:]

        if defaults.object(forKey: Keys.enableFolderNotes) != nil {
            self.enableFolderNotes = defaults.bool(forKey: Keys.enableFolderNotes)
        } else {
            self.enableFolderNotes = true
        }

        self.hasDismissedEncryptionNotice = defaults.bool(forKey: Keys.hasDismissedEncryptionNotice)

        if defaults.object(forKey: Keys.encryptedNoteAutoLockMinutes) != nil {
            let rawAutoLock = defaults.integer(forKey: Keys.encryptedNoteAutoLockMinutes)
            self.encryptedNoteAutoLockMinutes = min(max(rawAutoLock, 0), 240)
        } else {
            self.encryptedNoteAutoLockMinutes = 15
        }

        if defaults.object(forKey: Keys.lockEncryptedNotesOnSystemSleep) != nil {
            self.lockEncryptedNotesOnSystemSleep = defaults.bool(forKey: Keys.lockEncryptedNotesOnSystemSleep)
        } else {
            self.lockEncryptedNotesOnSystemSleep = true
        }

        if defaults.object(forKey: Keys.urlSchemeRequireWriteConfirmation) != nil {
            self.urlSchemeRequireWriteConfirmation = defaults.bool(forKey: Keys.urlSchemeRequireWriteConfirmation)
        } else {
            self.urlSchemeRequireWriteConfirmation = true
        }

        if defaults.object(forKey: Keys.spotlightIndexingEnabled) != nil {
            self.spotlightIndexingEnabled = defaults.bool(forKey: Keys.spotlightIndexingEnabled)
        } else {
            self.spotlightIndexingEnabled = true
        }

        self.voiceAttachmentsFolder = defaults.string(forKey: Keys.voiceAttachmentsFolder) ?? "Attachments"
        self.voicePreferredLocaleIdentifier = defaults.string(forKey: Keys.voicePreferredLocaleIdentifier) ?? ""
        if let rawVoiceMode = defaults.string(forKey: Keys.voiceDefaultCaptureMode),
           let parsedVoiceMode = VoiceCaptureMode(rawValue: rawVoiceMode) {
            self.voiceDefaultCaptureMode = parsedVoiceMode
        } else {
            self.voiceDefaultCaptureMode = .audioAndTranscript
        }
        self.voiceAllowCloudSpeechFallback = defaults.bool(forKey: Keys.voiceAllowCloudSpeechFallback)
        if let rawOutlinerFormat = defaults.string(forKey: Keys.outlinerTablesOutputFormat),
           let parsedOutlinerFormat = OutlinerTablesOutputFormat(rawValue: rawOutlinerFormat) {
            self.outlinerTablesOutputFormat = parsedOutlinerFormat
        } else {
            self.outlinerTablesOutputFormat = .markdown
        }
        if defaults.object(forKey: Keys.watchSyncEnabled) != nil {
            self.watchSyncEnabled = defaults.bool(forKey: Keys.watchSyncEnabled)
        } else {
            self.watchSyncEnabled = true
        }
        if let rawWatchScope = defaults.string(forKey: Keys.watchSyncScope),
           let parsedWatchScope = WatchSyncScope(rawValue: rawWatchScope) {
            self.watchSyncScope = parsedWatchScope
        } else {
            self.watchSyncScope = .activeVault
        }
        self.watchSyncFolder = defaults.string(forKey: Keys.watchSyncFolder) ?? ""
        self.watchCaptureFolder = defaults.string(forKey: Keys.watchCaptureFolder) ?? "Watch Notes"
        if let rawWatchLock = defaults.string(forKey: Keys.watchLockedNotePolicy),
           let parsedWatchLock = WatchLockedNotePolicy(rawValue: rawWatchLock) {
            self.watchLockedNotePolicy = parsedWatchLock
        } else {
            self.watchLockedNotePolicy = .showLockedPlaceholder
        }
    }

    public func isPluginEnabled(_ id: BuiltInPluginID) -> Bool {
        enabledPlugins.contains(id)
    }

    public func setPlugin(_ id: BuiltInPluginID, enabled: Bool) {
        if enabled {
            enabledPlugins.insert(id)
        } else {
            enabledPlugins.remove(id)
        }
        if id == .detailsMarkdown {
            syntaxExtensions.htmlTagsPluginEnabled = enabled
        }
    }

    public func disableAllExtendedSyntax() {
        syntaxExtensions.isEnabled = false
        syntaxExtensions.coloredHighlights = false
        syntaxExtensions.superSubScript = false
        syntaxExtensions.multiColumnBlocks = false
        syntaxExtensions.interactiveWidgets = false
    }

    public func enableAllExtendedSyntax() {
        let keepDetails = syntaxExtensions.detailsBlocks
        let keepKeyboard = syntaxExtensions.keyboardTags
        let keepUnderline = syntaxExtensions.underlineTags
        let keepInline = syntaxExtensions.htmlInlineSemantics
        let keepBlocks = syntaxExtensions.htmlBlockStructure
        let keepInteractive = syntaxExtensions.htmlInteractiveElements
        let keepMedia = syntaxExtensions.htmlMediaAndGraphics
        let keepForms = syntaxExtensions.htmlFormsAndControls
        let keepDeprecated = syntaxExtensions.htmlDeprecatedTags
        let keepPluginEnabled = isPluginEnabled(.detailsMarkdown)
        syntaxExtensions = SyntaxExtensionSettings(
            isEnabled: true,
            coloredHighlights: true,
            superSubScript: true,
            keyboardTags: keepKeyboard,
            detailsBlocks: keepDetails,
            underlineTags: keepUnderline,
            multiColumnBlocks: true,
            interactiveWidgets: true,
            htmlTagsPluginEnabled: keepPluginEnabled,
            htmlInlineSemantics: keepInline,
            htmlBlockStructure: keepBlocks,
            htmlInteractiveElements: keepInteractive,
            htmlMediaAndGraphics: keepMedia,
            htmlFormsAndControls: keepForms,
            htmlDeprecatedTags: keepDeprecated
        )
    }

    public func customIcon(forRelativePath relativePath: String) -> String? {
        customNodeIcons[relativePath]
    }

    public func setCustomIcon(_ icon: String?, forRelativePath relativePath: String) {
        if let icon, !icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            customNodeIcons[relativePath] = icon
        } else {
            customNodeIcons.removeValue(forKey: relativePath)
        }
    }

    public func addGlobalHideRule(_ rule: VaultAutoHideRule) {
        vaultVisibilityConfig.globalAutoRules.append(rule)
    }

    public func removeGlobalHideRule(id: UUID) {
        vaultVisibilityConfig.globalAutoRules.removeAll { $0.id == id }
    }

    public func addVaultHideRule(_ rule: VaultAutoHideRule, forVaultID vaultID: String) {
        var rules = vaultVisibilityConfig.vaultAutoRules(forVaultID: vaultID)
        rules.append(rule)
        vaultVisibilityConfig.setVaultAutoRules(rules, forVaultID: vaultID)
    }

    public func removeVaultHideRule(id: UUID, forVaultID vaultID: String) {
        var rules = vaultVisibilityConfig.vaultAutoRules(forVaultID: vaultID)
        rules.removeAll { $0.id == id }
        vaultVisibilityConfig.setVaultAutoRules(rules, forVaultID: vaultID)
    }

    public func hideManually(relativePath: String, inVaultID vaultID: String) {
        vaultVisibilityConfig.addManualHiddenPath(relativePath, forVaultID: vaultID)
    }

    public func unhideManually(relativePath: String, inVaultID vaultID: String) {
        vaultVisibilityConfig.removeManualHiddenPath(relativePath, forVaultID: vaultID)
    }

    public func clearManualHidden(inVaultID vaultID: String) {
        vaultVisibilityConfig.clearManualHiddenPaths(forVaultID: vaultID)
    }

    public func resetStyleSettings() {
        editorFontFamily = .system
        editorFontSize = 15.0
        editorLineSpacing = 5.0
        editorMaxWidth = 780.0
        headingScale = 1.0
        compactSidebar = false
    }

    private func persist(_ value: Any, forKey key: String) {
        defaults.set(value, forKey: key)
    }

    private func persistCodable<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private func persistJSON<T: Encodable>(_ value: T, filename: String, posixPermissions: Int? = nil) {
        let targetURL = storageDirectory.appendingPathComponent(filename)
        Self.writeJSON(value, to: targetURL, posixPermissions: posixPermissions)
    }

    private static func writeJSON<T: Encodable>(_ value: T, to targetURL: URL, posixPermissions: Int? = nil) {
        if let data = try? JSONEncoder().encode(value) {
            try? data.write(to: targetURL, options: [.atomic])
            if let posixPermissions {
                try? FileManager.default.setAttributes(
                    [.posixPermissions: NSNumber(value: posixPermissions)],
                    ofItemAtPath: targetURL.path
                )
            }
        }
    }

    private static func loadJSON<T: Decodable>(from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
