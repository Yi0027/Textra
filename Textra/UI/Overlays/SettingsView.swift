//
//  SettingsView.swift
//  Textra
//
//  Comprehensive Preferences window covering Appearance (Liquid Glass vs Blur),
//  Dual-Mode Editor defaults, Syntax Extensions toggles, Built-in Plugins, and Vaults.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
#if os(iOS)
import UniformTypeIdentifiers
#endif

public struct SettingsView: View {
    private enum SettingsTab: Hashable {
        case appearance
        case editor
        case syntax
        case plugins
        #if os(macOS)
        case mcpBridge
        #endif
        case integrations
        case vaults
    }

    @Bindable public var settings: AppSettings
    public let vaultManager: VaultManager
    public let workspace: WorkspaceState
    public let onReindex: () -> Void
    public let onRebuildSemanticIndex: () -> Void
    public let onVisibilityRulesChanged: () -> Void
    public let onShowOnboarding: () -> Void
    public let onVaultChanged: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedTab: SettingsTab = .appearance
    @State private var contextualAssets: [SemanticLanguageAssetInfo] = []
    @State private var downloadingAssetIDs: Set<String> = []
    @State private var assetDownloadError: String?
    @State private var expandedPluginIDs: Set<BuiltInPluginID> = []
    #if os(iOS)
    @State private var isCreateLocalVaultPromptPresented = false
    @State private var newLocalVaultName = "Textra Vault"
    @State private var vaultCreationError: String?
    #endif

    private var palette: TextraThemePalette {
        TextraThemePalette.palette(
            for: settings.themePreset,
            accentPreference: settings.accentColorPreference,
            colorScheme: colorScheme
        )
    }

    public init(
        settings: AppSettings,
        vaultManager: VaultManager,
        workspace: WorkspaceState,
        onReindex: @escaping () -> Void,
        onRebuildSemanticIndex: @escaping () -> Void = {},
        onVisibilityRulesChanged: @escaping () -> Void = {},
        onShowOnboarding: @escaping () -> Void,
        onVaultChanged: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.vaultManager = vaultManager
        self.workspace = workspace
        self.onReindex = onReindex
        self.onRebuildSemanticIndex = onRebuildSemanticIndex
        self.onVisibilityRulesChanged = onVisibilityRulesChanged
        self.onShowOnboarding = onShowOnboarding
        self.onVaultChanged = onVaultChanged
    }

    public var body: some View {
        #if os(macOS)
        TabView(selection: $selectedTab) {
            appearanceTab
                .tabItem { Label("settings.tab.appearance", systemImage: "paintbrush") }
                .tag(SettingsTab.appearance)

            editorTab
                .tabItem { Label("settings.tab.editor", systemImage: "doc.text") }
                .tag(SettingsTab.editor)

            syntaxTab
                .tabItem { Label("settings.tab.syntax", systemImage: "sparkles") }
                .tag(SettingsTab.syntax)

            pluginsTab
                .tabItem { Label("settings.tab.plugins", systemImage: "puzzlepiece.extension") }
                .tag(SettingsTab.plugins)

            MCPBridgeSettingsView(workspace: workspace, settings: settings)
                .tabItem { Label("settings.tab.mcpBridge", systemImage: "antenna.radiowaves.left.and.right") }
                .tag(SettingsTab.mcpBridge)

            integrationsTab
                .tabItem { Label("settings.integrations", systemImage: "link.badge.plus") }
                .tag(SettingsTab.integrations)

            vaultsTab
                .tabItem { Label("settings.tab.vaults", systemImage: "externaldrive") }
                .tag(SettingsTab.vaults)
        }
        .frame(width: 720, height: 560)
        .tint(palette.accent)
        .preferredColorScheme(settings.themePreset.preferredColorScheme)
        #else
        NavigationStack {
            List {
                NavigationLink {
                    appearanceTab.navigationTitle(L10n.tr("settings.tab.appearance"))
                } label: {
                    Label("settings.tab.appearance", systemImage: "paintbrush")
                }

                NavigationLink {
                    editorTab.navigationTitle(L10n.tr("settings.tab.editor"))
                } label: {
                    Label("settings.tab.editor", systemImage: "doc.text")
                }

                NavigationLink {
                    syntaxTab.navigationTitle(L10n.tr("settings.tab.syntax"))
                } label: {
                    Label("settings.tab.syntax", systemImage: "sparkles")
                }

                NavigationLink {
                    pluginsTab.navigationTitle(L10n.tr("settings.tab.plugins"))
                } label: {
                    Label("settings.tab.plugins", systemImage: "puzzlepiece.extension")
                }

                NavigationLink {
                    integrationsTab.navigationTitle(L10n.tr("settings.integrations"))
                } label: {
                    Label("settings.integrations", systemImage: "link.badge.plus")
                }

                NavigationLink {
                    vaultsTab.navigationTitle(L10n.tr("settings.tab.vaults"))
                } label: {
                    Label("settings.tab.vaults", systemImage: "externaldrive")
                }
            }
            .navigationTitle(L10n.tr("ios.tab.settings"))
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground)
        }
        .tint(palette.accent)
        .preferredColorScheme(settings.themePreset.preferredColorScheme)
        #endif
    }

    // MARK: - Appearance

    private var appearanceTab: some View {
        Form {
            Section("export.theme") {
                Picker("settings.themePreset", selection: $settings.themePreset) {
                    ForEach(ThemePreset.allCases) { preset in
                        Text(preset.displayTitle).tag(preset)
                    }
                }

                Picker("settings.appearance.accentColor", selection: $settings.accentColorPreference) {
                    ForEach(AccentColorPreference.allCases) { accent in
                        Text(accent.displayTitle).tag(accent)
                    }
                }
            }

            Section("settings.windowSurfaceMaterial") {
                #if os(iOS)
                Toggle(isOn: $settings.useLiquidGlass) {
                    Text("settings.ios.liquidGlass")
                }
                .disabled(!AppSettings.isLiquidGlassSupported)

                if !AppSettings.isLiquidGlassSupported {
                    Label("settings.ios.liquidGlassUnavailable", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("settings.ios.switchLiquidGlass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                #else
                Toggle(isOn: $settings.useLiquidGlass) {
                    Text("settings.appearance.liquidGlass")
                }
                .disabled(!AppSettings.isLiquidGlassSupported)

                if !AppSettings.isLiquidGlassSupported {
                    Label("settings.appearance.liquidGlass.unavailable", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("settings.switchBetweenNativeMacOS")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                #endif
            }

            Section("settings.styleSettings") {
                Picker("settings.fontFamily", selection: $settings.editorFontFamily) {
                    ForEach(EditorFontFamily.allCases) { family in
                        Text(family.displayTitle).tag(family)
                    }
                }

                Slider(value: $settings.editorMaxWidth, in: 560...1100, step: 20) {
                    Text(L10n.fmt("settings.readingWidthPx", "\(Int(settings.editorMaxWidth))"))
                }

                Slider(value: $settings.headingScale, in: 0.85...1.35, step: 0.05) {
                    Text(L10n.fmt("settings.headingScale", String(format: "%.2fx", settings.headingScale)))
                }

                Toggle("settings.compactSidebarDensity", isOn: $settings.compactSidebar)
                Toggle("settings.folderNotesOpenFolder", isOn: $settings.enableFolderNotes)

                Button("settings.resetStyleDefaults") {
                    settings.resetStyleSettings()
                }
            }
        }
        .formStyle(.grouped)
        #if os(iOS)
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground)
        #endif
    }

    // MARK: - Editor

    private var editorTab: some View {
        Form {
            Section("settings.defaultModes") {
                Picker("settings.defaultEditorMode", selection: $settings.defaultEditorMode) {
                    Text("settings.standardLivePreviewRaw").tag(EditorMode.standard)
                    Text("settings.simplifiedSyntaxFreeWYSIWYG").tag(EditorMode.simplified)
                }

                Picker("settings.defaultStandardView", selection: $settings.defaultStandardSubMode) {
                    Text("editor.submode.livePreview").tag(StandardEditorSubMode.livePreview)
                    Text("editor.submode.rawSource").tag(StandardEditorSubMode.rawSource)
                    Text("editor.submode.reading").tag(StandardEditorSubMode.reading)
                }
            }

            Section("settings.typography") {
                Slider(value: $settings.editorFontSize, in: 11...24, step: 1) {
                    Text(L10n.fmt("settings.fontSizePt", "\(Int(settings.editorFontSize))"))
                }
                Slider(value: $settings.editorLineSpacing, in: 2...12, step: 1) {
                    Text(L10n.fmt("settings.lineSpacingPt", "\(Int(settings.editorLineSpacing))"))
                }
                Toggle("settings.showLineNumbersIn", isOn: $settings.showLineNumbersInRawMode)
            }

            Section("settings.encryptedNotes") {
                Picker("settings.autoLockTimeout", selection: $settings.encryptedNoteAutoLockMinutes) {
                    Text("settings.item5Minutes").tag(5)
                    Text("settings.item15Minutes").tag(15)
                    Text("settings.item30Minutes").tag(30)
                    Text("settings.item60Minutes").tag(60)
                    Text("settings.manualOnly").tag(0)
                }

                #if os(iOS)
                Toggle("settings.ios.lockEncryptedNotesOnBackground", isOn: $settings.lockEncryptedNotesOnSystemSleep)
                #else
                Toggle("settings.lockEncryptedNotesOn", isOn: $settings.lockEncryptedNotesOnSystemSleep)
                #endif

                #if os(iOS)
                Button("settings.exportOfflineHTMLDecryptor") {
                    workspace.exportOfflineDecryptorHTML()
                }

                Button("settings.showFirstTimeLock") {
                    settings.hasDismissedEncryptionNotice = false
                }
                .disabled(!settings.hasDismissedEncryptionNotice)
                #else
                HStack {
                    Button("settings.exportOfflineHTMLDecryptor") {
                        workspace.exportOfflineDecryptorHTML()
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button("settings.showFirstTimeLock") {
                        settings.hasDismissedEncryptionNotice = false
                    }
                    .buttonStyle(.bordered)
                    .disabled(!settings.hasDismissedEncryptionNotice)
                }
                #endif

                Text("settings.encryptedNotesUseStandard")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        #if os(iOS)
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground)
        #endif
    }

    // MARK: - Syntax Extensions

    private var integrationsTab: some View {
        Form {
            Section("settings.urlSchemeTextra") {
                Toggle(
                    "Confirm before external textra:// links create or modify notes",
                    isOn: $settings.urlSchemeRequireWriteConfirmation
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text("settings.supportedURLActions")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: "textra://open?file=Notes/Roadmap.md&heading=Tasks")
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                    Text(verbatim: "textra://search?query=architecture")
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                    Text(verbatim: "textra://daily?append=-%20Quick%20thought")
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                    Text(verbatim: "textra://new?title=Idea&folder=Inbox&content=Hello")
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                    Text(verbatim: "textra://append?file=Inbox/Idea.md&content=More")
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                }
                .padding(.vertical, 4)

                Text("settings.passwordEncryptedNotesAre")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section("settings.appleShortcutsAppIntents") {
                Text("settings.textraExposesNativeShortcuts")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            #if os(iOS)
            Section("settings.ios.spotlight") {
                Toggle("settings.indexVisibleUnencryptedNotes", isOn: Binding(
                    get: { settings.spotlightIndexingEnabled },
                    set: { enabled in
                        settings.spotlightIndexingEnabled = enabled
                        if enabled {
                            workspace.reindexActiveVaultSpotlight()
                        } else {
                            workspace.clearSpotlightIndex()
                        }
                    }
                ))

                Button("settings.reindexSpotlight") {
                    workspace.reindexActiveVaultSpotlight()
                    workspace.showStatusBanner("Spotlight index updated for active vault")
                }
                .disabled(!settings.spotlightIndexingEnabled)

                Button("settings.clearSpotlightIndex", role: .destructive) {
                    workspace.clearSpotlightIndex()
                }

                Text("settings.passwordEncryptedNotesIncluding")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section("settings.ios.appleWatch") {
                Toggle("settings.ios.watchSyncEnabled", isOn: Binding(
                    get: { settings.watchSyncEnabled },
                    set: { enabled in
                        settings.watchSyncEnabled = enabled
                        if enabled {
                            workspace.watchSyncManager.scheduleSync(immediate: true)
                        }
                    }
                ))

                Picker("settings.ios.watchSyncScope", selection: Binding(
                    get: { settings.watchSyncScope },
                    set: { newValue in
                        settings.watchSyncScope = newValue
                        workspace.watchSyncManager.scheduleSync(immediate: true)
                    }
                )) {
                    Text("settings.ios.watchScopeActive").tag(WatchSyncScope.activeVault)
                    Text("settings.ios.watchScopeFavoritesRecent").tag(WatchSyncScope.favoritesAndRecent)
                    Text("settings.ios.watchScopeFolder").tag(WatchSyncScope.specificFolder)
                }

                if settings.watchSyncScope == .specificFolder {
                    TextField("settings.ios.watchScopeFolderPlaceholder", text: $settings.watchSyncFolder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                TextField("settings.ios.watchCaptureFolder", text: $settings.watchCaptureFolder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Picker("settings.ios.watchLockedNotes", selection: Binding(
                    get: { settings.watchLockedNotePolicy },
                    set: { newValue in
                        settings.watchLockedNotePolicy = newValue
                        workspace.watchSyncManager.scheduleSync(immediate: true)
                    }
                )) {
                    Text("settings.ios.watchLockedPlaceholder").tag(WatchLockedNotePolicy.showLockedPlaceholder)
                    Text("settings.ios.watchLockedHide").tag(WatchLockedNotePolicy.hideCompletely)
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            workspace.watchSyncManager.isWatchAppInstalled
                                ? L10n.tr("settings.ios.watchInstalled")
                                : L10n.tr("settings.ios.watchNotInstalled")
                        )
                        .font(.caption.weight(.medium))

                        if let lastSync = workspace.watchSyncManager.lastSyncedAt {
                            Text(lastSync, style: .relative)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("settings.ios.watchSyncNow") {
                        workspace.watchSyncManager.scheduleSync(immediate: true)
                    }
                    .disabled(!settings.watchSyncEnabled || workspace.watchSyncManager.isSyncing)
                }
            }
            #else
            Section("settings.macosSpotlight") {
                Toggle("settings.indexVisibleUnencryptedNotes", isOn: Binding(
                    get: { settings.spotlightIndexingEnabled },
                    set: { enabled in
                        settings.spotlightIndexingEnabled = enabled
                        if enabled {
                            workspace.reindexActiveVaultSpotlight()
                        } else {
                            workspace.clearSpotlightIndex()
                        }
                    }
                ))

                HStack {
                    Button("settings.reindexSpotlight") {
                        workspace.reindexActiveVaultSpotlight()
                        workspace.showStatusBanner("Spotlight index updated for active vault")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!settings.spotlightIndexingEnabled)

                    Button("settings.clearSpotlightIndex", role: .destructive) {
                        workspace.clearSpotlightIndex()
                    }
                    .buttonStyle(.bordered)
                }

                Text("settings.passwordEncryptedNotesIncluding")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            #endif
        }
        .formStyle(.grouped)
        #if os(iOS)
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground)
        #endif
    }

    private var syntaxTab: some View {
        Form {
            Section {
                Toggle("settings.enableTextraExtendedSyntax", isOn: Binding(
                    get: { settings.syntaxExtensions.isEnabled },
                    set: { enabled in
                        settings.syntaxExtensions.isEnabled = enabled
                        onReindex()
                    }
                ))
                Text("settings.extendedSyntaxFeaturesAre")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("settings.granularExtensions") {
                Toggle(isOn: $settings.syntaxExtensions.coloredHighlights) {
                    Text(verbatim: "Colored Highlights (==color:text==)")
                }
                .disabled(!settings.syntaxExtensions.isEnabled)
                Toggle(isOn: $settings.syntaxExtensions.superSubScript) {
                    Text(verbatim: "Superscript & Subscript (^sup^, ~sub~)")
                }
                .disabled(!settings.syntaxExtensions.isEnabled)
                Toggle(isOn: $settings.syntaxExtensions.multiColumnBlocks) {
                    Text(verbatim: "Multi-Column Layouts (:::columns)")
                }
                .disabled(!settings.syntaxExtensions.isEnabled)
                Toggle(isOn: $settings.syntaxExtensions.interactiveWidgets) {
                    Text(verbatim: "Interactive Widgets (:::tabs, [progress:], [badge:])")
                }
                .disabled(!settings.syntaxExtensions.isEnabled)
            }
            .onChange(of: settings.syntaxExtensions) { _, _ in
                onReindex()
            }

            Section {
                Button("palette.startInteractiveTutorial") {
                    onShowOnboarding()
                }
            }
        }
        .formStyle(.grouped)
        #if os(iOS)
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground)
        #endif
    }

    // MARK: - Built-In Plugins

    private func isConfigurablePlugin(_ id: BuiltInPluginID) -> Bool {
        id == .detailsMarkdown || id == .linter || id == .webClipper || id == .htmlMarkdownConverter || id == .outlinerTablesQuickAdd || id == .semanticSearch || id == .voiceNotes
    }

    private func toggleExpandedPlugin(_ id: BuiltInPluginID) {
        if expandedPluginIDs.contains(id) {
            expandedPluginIDs.remove(id)
        } else {
            expandedPluginIDs.insert(id)
        }
    }

    private var visiblePlugins: [BuiltInPluginDescriptor] {
        #if os(macOS)
        BuiltInPluginRegistry.allPlugins
        #else
        BuiltInPluginRegistry.allPlugins.filter { $0.id != .mcpBridge }
        #endif
    }

    private var pluginsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(visiblePlugins) { plugin in
                    let isEnabled = settings.isPluginEnabled(plugin.id)
                    let isConfigurable = isConfigurablePlugin(plugin.id)
                    let isExpanded = expandedPluginIDs.contains(plugin.id)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: plugin.systemImage)
                                .font(.title3)
                                .foregroundStyle(.tint)
                                .frame(width: 28, height: 28)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(plugin.defaultTitle)
                                    .font(.headline)
                                Text(plugin.defaultDescription)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                #if os(macOS)
                                if plugin.id == .mcpBridge {
                                    Button {
                                        selectedTab = .mcpBridge
                                    } label: {
                                        Label("settings.openMCPBridgeTab", systemImage: "antenna.radiowaves.left.and.right")
                                            .font(.caption.weight(.medium))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .padding(.top, 2)
                                } else if isConfigurable && isEnabled {
                                    Button {
                                        withAnimation(.snappy(duration: 0.24)) {
                                            toggleExpandedPlugin(plugin.id)
                                        }
                                    } label: {
                                        Label(
                                            isExpanded ? L10n.tr("settings.plugins.hide") : L10n.tr("settings.plugins.configure"),
                                            systemImage: isExpanded ? "chevron.down" : "gearshape"
                                        )
                                        .font(.caption.weight(.medium))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .padding(.top, 2)
                                }
                                #else
                                if isConfigurable && isEnabled {
                                    Button {
                                        withAnimation(.snappy(duration: 0.24)) {
                                            toggleExpandedPlugin(plugin.id)
                                        }
                                    } label: {
                                        Label(
                                            isExpanded ? L10n.tr("settings.plugins.hide") : L10n.tr("settings.plugins.configure"),
                                            systemImage: isExpanded ? "chevron.down" : "gearshape"
                                        )
                                        .font(.caption.weight(.medium))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .padding(.top, 2)
                                }
                                #endif
                            }

                            Spacer()

                            Toggle("", isOn: Binding(
                                get: { isEnabled },
                                set: { enabled in
                                    withAnimation(.snappy(duration: 0.24)) {
                                        settings.setPlugin(plugin.id, enabled: enabled)
                                    }
                                    if plugin.id == .detailsMarkdown {
                                        onReindex()
                                    }
                                    #if os(macOS)
                                    if plugin.id == .mcpBridge {
                                        workspace.syncMCPServerWithSettings()
                                    }
                                    #endif
                                }
                            ))
                            .labelsHidden()
                        }

                        if isEnabled && isConfigurable && isExpanded {
                            pluginDetailsPanel(for: plugin.id)
                                .padding(12)
                                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.secondary.opacity(0.22), lineWidth: 1)
                                )
                                #if os(macOS)
                                .padding(.leading, 40)
                                #endif
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(12)
                    .background(palette.editorBackground.opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(palette.border, lineWidth: 0.75)
                    )
                    .clipped()
                }
            }
            .animation(.snappy(duration: 0.24), value: expandedPluginIDs)
            .padding(16)
        }
        #if os(iOS)
        .background(palette.windowBackground)
        #endif
        .onAppear {
            if contextualAssets.isEmpty {
                contextualAssets = SemanticRelatedEngine.availableContextualAssets()
            }
        }
    }

    @ViewBuilder
    private func pluginDetailsPanel(for id: BuiltInPluginID) -> some View {
        switch id {
        case .detailsMarkdown:
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $settings.syntaxExtensions.htmlInlineSemantics) {
                    Text("settings.html.inlineSemantics")
                }
                Toggle(isOn: $settings.syntaxExtensions.htmlBlockStructure) {
                    Text("settings.html.blockStructure")
                }
                Toggle(isOn: $settings.syntaxExtensions.htmlInteractiveElements) {
                    Text("settings.html.interactive")
                }
                Toggle(isOn: $settings.syntaxExtensions.htmlMediaAndGraphics) {
                    Text("settings.html.mediaGraphics")
                }
                Toggle(isOn: $settings.syntaxExtensions.htmlFormsAndControls) {
                    Text("settings.html.formsControls")
                }
                Toggle(isOn: $settings.syntaxExtensions.htmlDeprecatedTags) {
                    Text("settings.html.deprecated")
                }
                Divider().padding(.vertical, 2)
                Toggle(isOn: $settings.syntaxExtensions.detailsBlocks) {
                    Text(verbatim: "Collapsible <details><summary> Blocks")
                }
                Toggle(isOn: $settings.syntaxExtensions.keyboardTags) {
                    Text(verbatim: "Keyboard Keycaps (<kbd>Cmd+K</kbd>)")
                }
                Toggle(isOn: $settings.syntaxExtensions.underlineTags) {
                    Text(verbatim: "Underlined Text (<u>...</u>)")
                }
            }
            .font(.caption)
            .onChange(of: settings.syntaxExtensions) { _, _ in
                onReindex()
            }

        case .htmlMarkdownConverter:
            VStack(alignment: .leading, spacing: 6) {
                Toggle("converter.safeMode", isOn: $settings.htmlConverterSettings.preserveNonEquivalents)
                Divider().padding(.vertical, 2)
                Toggle("converter.rule.headings", isOn: $settings.htmlConverterSettings.convertHeadings)
                Toggle("converter.rule.emphasis", isOn: $settings.htmlConverterSettings.convertEmphasis)
                Toggle("converter.rule.linksImages", isOn: $settings.htmlConverterSettings.convertLinksAndImages)
                Toggle("converter.rule.lists", isOn: $settings.htmlConverterSettings.convertLists)
                Toggle("converter.rule.quotesHR", isOn: $settings.htmlConverterSettings.convertBlockquotesAndHR)
                Toggle("converter.rule.code", isOn: $settings.htmlConverterSettings.convertCodeBlocks)
                Toggle("converter.rule.tables", isOn: $settings.htmlConverterSettings.convertTables)
                Toggle("converter.rule.lineBreaks", isOn: $settings.htmlConverterSettings.convertLineBreaks)
                Toggle("converter.rule.textra", isOn: $settings.htmlConverterSettings.convertTextraExtensions)
            }
            .font(.caption)

        case .linter:
            VStack(alignment: .leading, spacing: 6) {
                #if os(iOS)
                Toggle("settings.ios.formatOnManualSave", isOn: $settings.linterSettings.lintOnManualSave)
                Text("settings.ios.runsOnManualSaveOrLint")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                #else
                Toggle("settings.formatAutomaticallyOnManual", isOn: $settings.linterSettings.lintOnManualSave)
                Text("settings.runsWhenPressingS")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                #endif
                Divider().padding(.vertical, 2)
                Toggle("settings.trimTrailingSpacesTabs", isOn: $settings.linterSettings.trimTrailingWhitespace)
                Toggle("settings.preserveTwoSpaceMarkdown", isOn: $settings.linterSettings.preserveTwoSpaceHardBreaks)
                    .disabled(!settings.linterSettings.trimTrailingWhitespace)
                Toggle("settings.normalizeHeadingSpacingTitle", isOn: $settings.linterSettings.normalizeHeadingSpacing)
                Toggle("settings.unifyBulletListMarkers", isOn: $settings.linterSettings.normalizeBulletListMarkers)
                Toggle("settings.alignGFMMarkdownTables", isOn: $settings.linterSettings.alignMarkdownTables)
                Toggle("settings.formatHTMLIndentation", isOn: $settings.linterSettings.formatHTMLIndentation)
                Toggle("settings.collapseRepeatedBlankLines", isOn: $settings.linterSettings.collapseMultipleBlankLines)
                Toggle("settings.ensureSingleTrailingNewline", isOn: $settings.linterSettings.ensureSingleTrailingNewline)
                Toggle("settings.normalizeFrontmatterTagsLowercase", isOn: $settings.linterSettings.normalizeFrontmatterTags)
                Toggle("settings.updateFrontmatterUpdatedDate", isOn: $settings.linterSettings.updateModifiedTimestamp)
            }
            .font(.caption)

        case .webClipper:
            VStack(alignment: .leading, spacing: 8) {
                Picker("settings.defaultOutputMode", selection: $settings.webClipperSettings.defaultMode) {
                    ForEach(WebClipperMode.allCases) { mode in
                        Text(mode.displayTitle).tag(mode)
                    }
                }
                Text("settings.webClipperModeHint")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("settings.defaultClippingsFolder")
                    Spacer()
                    TextField("settings.clippings", text: $settings.webClipperSettings.targetFolder)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                }
                Toggle("settings.includeYAMLFrontmatterMetadata", isOn: $settings.webClipperSettings.includeFrontmatter)
                Toggle("settings.downloadRemoteImagesLocally", isOn: $settings.webClipperSettings.downloadImagesLocally)
            }
            .font(.caption)

        case .outlinerTablesQuickAdd:
            VStack(alignment: .leading, spacing: 8) {
                Picker("settings.outlinerTablesFormat", selection: $settings.outlinerTablesOutputFormat) {
                    ForEach(OutlinerTablesOutputFormat.allCases) { format in
                        Text(format.displayTitle).tag(format)
                    }
                }
                Text("settings.outlinerTablesFormatHint")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .font(.caption)

        case .semanticSearch:
            VStack(alignment: .leading, spacing: 10) {
                Text("settings.builtInOfflineLanguages")
                    .font(.caption.weight(.semibold))
                let offlineLangs = SemanticRelatedEngine.builtInOfflineLanguages()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(offlineLangs) { lang in
                        HStack(spacing: 4) {
                            Image(systemName: lang.hasSentenceEmbedding ? "checkmark.circle.fill" : "text.word.spacing")
                                .foregroundStyle(lang.hasSentenceEmbedding ? .green : .blue)
                                .font(.caption2)
                            Text(lang.displayName)
                                .font(.caption2.weight(.medium))
                            Spacer(minLength: 2)
                            Text(lang.hasSentenceEmbedding ? L10n.tr("settings.sentence") : L10n.tr("settings.hybrid"))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                    }
                }

                Divider()

                HStack {
                    Text("settings.appleDownloadableContextualModels")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Button("settings.refresh") {
                        contextualAssets = SemanticRelatedEngine.availableContextualAssets()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                #if os(iOS)
                Text("settings.ios.appleDownloadsTransformerContextual")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                #else
                Text("settings.appleDownloadsTransformerContextual")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                #endif

                if let assetDownloadError {
                    Text(assetDownloadError)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }

                if contextualAssets.isEmpty {
                    Text("settings.noDownloadableAppleNLContextualEmbedding")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(contextualAssets) { asset in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(asset.scriptTitle)
                                    .font(.caption.weight(.semibold))
                                Text(asset.languageDisplayNames.prefix(8).joined(separator: ", "))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if asset.hasAvailableAssets {
                                Label("settings.installed", systemImage: "checkmark.seal.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.green)
                            } else if downloadingAssetIDs.contains(asset.id) {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Button("settings.downloadAsset") {
                                    Task {
                                        await downloadAsset(asset)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                            }
                        }
                        .padding(6)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    }
                }

                Divider()

                Stepper("Max Related Suggestions: \(settings.semanticSearchSettings.maxResults)", value: $settings.semanticSearchSettings.maxResults, in: 3...15)
                HStack {
                    Text(L10n.fmt("settings.similarityThreshold", "\(Int((settings.semanticSearchSettings.minSimilarityThreshold * 100).rounded()))"))
                    Slider(value: $settings.semanticSearchSettings.minSimilarityThreshold, in: 0.10...0.60, step: 0.02)
                }
                Toggle("settings.hideNotesAlreadyLinked", isOn: $settings.semanticSearchSettings.hideAlreadyLinkedNotes)
                Toggle("settings.preferDownloadedAppleContextual", isOn: $settings.semanticSearchSettings.preferContextualEmbeddings)

                Button("settings.rebuildSemanticIndex") {
                    onRebuildSemanticIndex()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .font(.caption)

        case .voiceNotes:
            VoicePluginSettingsPanel(settings: settings)

        default:
            EmptyView()
        }
    }

    @MainActor
    private func downloadAsset(_ asset: SemanticLanguageAssetInfo) async {
        assetDownloadError = nil
        downloadingAssetIDs.insert(asset.id)
        defer { downloadingAssetIDs.remove(asset.id) }
        do {
            let available = try await SemanticRelatedEngine.downloadContextualAsset(modelIdentifier: asset.id)
            contextualAssets = SemanticRelatedEngine.availableContextualAssets()
            if available {
                onRebuildSemanticIndex()
            } else {
                assetDownloadError = "Apple asset server returned Unavailable for \(asset.scriptTitle)."
            }
        } catch {
            assetDownloadError = "Asset download failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Vaults

    private var vaultsTab: some View {
        Form {
            Section("settings.connectedVaultsSandboxSecurity") {
                if vaultManager.savedVaults.isEmpty {
                    Text("settings.noVaultsConnectedYet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(vaultManager.savedVaults) { vault in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vault.name)
                                    .font(.headline)
                                Text(vault.rootPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if vaultManager.activeVault?.id == vault.id {
                                Text("settings.active")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.green)
                            } else {
                                Button("common.open") {
                                    if (try? vaultManager.openSavedVault(vault, syntax: settings.syntaxExtensions)) != nil {
                                        onVaultChanged()
                                    }
                                }
                            }
                            Button(role: .destructive) {
                                let wasActive = vaultManager.activeVault?.id == vault.id
                                vaultManager.removeSavedVault(vault)
                                if wasActive {
                                    onVaultChanged()
                                }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }

                #if os(macOS)
                Button {
                    addAnotherSourcePanel()
                } label: {
                    Label("settings.addAnotherSource", systemImage: "plus.circle")
                }
                .padding(.top, 2)
                #elseif os(iOS)
                Button {
                    newLocalVaultName = "Textra Vault"
                    isCreateLocalVaultPromptPresented = true
                } label: {
                    Label("ios.vault.createLocal", systemImage: "folder.badge.plus")
                }

                Button {
                    IOSDocumentPickerPresenter.present(forOpeningContentTypes: [.folder]) { url in
                        do {
                            vaultCreationError = nil
                            try vaultManager.openVault(at: url, syntax: settings.syntaxExtensions)
                            onVaultChanged()
                        } catch {
                            vaultCreationError = error.localizedDescription
                        }
                    }
                } label: {
                    Label("ios.vault.openFromFiles", systemImage: "folder")
                }

                if let vaultCreationError {
                    Text(vaultCreationError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                #endif
            }

            Section("settings.dailyNotesTemplates") {
                TextField("settings.dailyNotesFolder", text: $settings.dailyNotesFolder)
                TextField("settings.templatesFolder", text: $settings.templatesFolder)
            }

            Section("settings.folderAutoTemplateRules") {
                FolderTemplateRulesEditor(settings: settings, vaultManager: vaultManager)
            }

            Section("settings.globalAutoHideRules") {
                AutoHideRulesEditor(
                    descriptionText: "Automatically hide matching folders or files across all connected sources.",
                    emptyText: "No global auto-hide rules configured.",
                    rules: Binding(
                        get: { settings.vaultVisibilityConfig.globalAutoRules },
                        set: { updated in
                            settings.vaultVisibilityConfig.globalAutoRules = updated
                            onVisibilityRulesChanged()
                        }
                    )
                )
            }

            if let activeVault = vaultManager.activeVault {
                let vaultID = activeVault.id.uuidString

                Section("Source Auto-Hide Rules (\(activeVault.name))") {
                    AutoHideRulesEditor(
                        descriptionText: "Automatically hide matching folders or files only in '\(activeVault.name)'.",
                        emptyText: "No source-specific auto-hide rules configured.",
                        rules: Binding(
                            get: { settings.vaultVisibilityConfig.vaultAutoRules(forVaultID: vaultID) },
                            set: { updated in
                                settings.vaultVisibilityConfig.setVaultAutoRules(updated, forVaultID: vaultID)
                                onVisibilityRulesChanged()
                            }
                        )
                    )
                }

                Section("Hidden Items in \(activeVault.name) (\(vaultManager.hiddenItems.count))") {
                    HiddenVaultItemsInspector(
                        items: vaultManager.hiddenItems,
                        manualPathsCount: settings.vaultVisibilityConfig.manualHiddenPaths(forVaultID: vaultID).count,
                        onUnhideManualPath: { relPath in
                            settings.unhideManually(relativePath: relPath, inVaultID: vaultID)
                            onVisibilityRulesChanged()
                        },
                        onClearManual: {
                            settings.clearManualHidden(inVaultID: vaultID)
                            onVisibilityRulesChanged()
                        }
                    )
                }
            }
        }
        .formStyle(.grouped)
        #if os(iOS)
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground)
        .alert(L10n.tr("ios.vault.createLocal"), isPresented: $isCreateLocalVaultPromptPresented) {
            TextField(L10n.tr("onboarding.vaultName"), text: $newLocalVaultName)
            Button("common.cancel", role: .cancel) {}
            Button("common.create") {
                do {
                    vaultCreationError = nil
                    _ = try vaultManager.createLocalVault(named: newLocalVaultName, syntax: settings.syntaxExtensions)
                    onVaultChanged()
                } catch {
                    vaultCreationError = error.localizedDescription
                }
            }
        } message: {
            Text("ios.vault.localLocationHint")
        }
        #endif
    }

    #if os(macOS)
    private func addAnotherSourcePanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Add Source"
        panel.message = "Choose a folder to connect as a Textra Source."
        if panel.runModal() == .OK, let url = panel.url {
            if (try? vaultManager.openVault(at: url, syntax: settings.syntaxExtensions)) != nil {
                onVaultChanged()
            }
        }
    }
    #endif
}

private struct FolderTemplateRulesEditor: View {
    @Bindable var settings: AppSettings
    let vaultManager: VaultManager

    @State private var folderInput = ""
    @State private var selectedTemplate = ""

    var body: some View {
        let templates = vaultManager.listTemplates(inFolder: settings.templatesFolder)
        let vaultFolders = collectFolderPaths(from: vaultManager.rootNodes)
        let effectiveTemplate = templates.contains(selectedTemplate) ? selectedTemplate : (templates.first ?? "")

        VStack(alignment: .leading, spacing: 10) {
            Text("settings.whenYouCreateA")
                .font(.caption)
                .foregroundStyle(.secondary)

            if settings.folderTemplateRules.isEmpty {
                Text("settings.noFolderAutoTemplate")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(settings.folderTemplateRules) { rule in
                        HStack(spacing: 8) {
                            Label(
                                rule.folderPath.isEmpty ? "Vault Root (/)" : rule.folderPath,
                                systemImage: "folder"
                            )
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)

                            Image(systemName: "arrow.right")
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            Label(
                                (rule.templateRelativePath as NSString).lastPathComponent,
                                systemImage: "doc.badge.gearshape"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .help(rule.templateRelativePath)

                            Spacer()

                            Button(role: .destructive) {
                                settings.folderTemplateRules.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            Divider()

            if templates.isEmpty {
                Text(L10n.fmt("settings.noTemplatesFoundIn", "\(settings.templatesFolder)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("settings.whenCreatingANote")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 4) {
                            TextField("", text: $folderInput, prompt: Text("settings.eGMeetings"))
                                .labelsHidden()
                                .multilineTextAlignment(.leading)
                                .textFieldStyle(.roundedBorder)

                            if !vaultFolders.isEmpty {
                                Menu {
                                    Button("settings.vaultRoot") {
                                        folderInput = ""
                                    }
                                    Divider()
                                    ForEach(vaultFolders, id: \.self) { folder in
                                        Button(folder) {
                                            folderInput = folder
                                        }
                                    }
                                } label: {
                                    Image(systemName: "folder.badge.plus")
                                        .font(.caption)
                                }
                                .textraBorderlessMenuStyle()
                                .frame(width: 24, height: 24)
                                .help("settings.pickAnExistingFolder")
                            }
                        }
                    }

                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 6)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("settings.applyTemplate")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)

                        Picker("settings.template", selection: Binding(
                            get: { effectiveTemplate },
                            set: { selectedTemplate = $0 }
                        )) {
                            ForEach(templates, id: \.self) { tmpl in
                                Text((tmpl as NSString).lastPathComponent).tag(tmpl)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 185)
                    }

                    Button("settings.addRule") {
                        let cleanFolder = folderInput.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                        guard !effectiveTemplate.isEmpty else { return }
                        settings.folderTemplateRules.removeAll {
                            $0.folderPath.caseInsensitiveCompare(cleanFolder) == .orderedSame
                        }
                        settings.folderTemplateRules.append(
                            FolderTemplateRule(folderPath: cleanFolder, templateRelativePath: effectiveTemplate)
                        )
                        folderInput = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(effectiveTemplate.isEmpty)
                }
            }
        }
        .onAppear {
            if selectedTemplate.isEmpty, let first = templates.first {
                selectedTemplate = first
            }
        }
    }

    private func collectFolderPaths(from nodes: [VaultNode]) -> [String] {
        var folders: [String] = []
        for node in nodes where node.kind == .folder {
            folders.append(node.relativePath)
            if let children = node.children {
                folders.append(contentsOf: collectFolderPaths(from: children))
            }
        }
        return folders.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

private struct AutoHideRulesEditor: View {
    let descriptionText: String
    let emptyText: String
    @Binding var rules: [VaultAutoHideRule]

    @State private var patternInput = ""
    @State private var selectedScope: VaultHideTargetScope = .both
    @State private var isRegex = false

    private var hasInvalidRegex: Bool {
        isRegex && !patternInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !VaultVisibilityMatcher.isValidRegex(patternInput)
    }

    private var canAddRule: Bool {
        let trimmed = patternInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return !hasInvalidRegex
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(descriptionText)
                .font(.caption)
                .foregroundStyle(.secondary)

            if rules.isEmpty {
                Text(emptyText)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rules) { rule in
                        HStack(spacing: 8) {
                            Toggle("", isOn: Binding(
                                get: { rule.isEnabled },
                                set: { enabled in
                                    if let idx = rules.firstIndex(where: { $0.id == rule.id }) {
                                        var updated = rules
                                        updated[idx].isEnabled = enabled
                                        rules = updated
                                    }
                                }
                            ))
                            .labelsHidden()
                            .textraCheckboxToggleStyle()

                            Text(rule.pattern)
                                .font(.caption.monospaced())
                                .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                                .lineLimit(1)

                            Text(rule.scope.displayTitle)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14), in: Capsule())

                            if rule.isRegex {
                                Text("settings.regex")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.14), in: Capsule())
                            }

                            Spacer()

                            Button(role: .destructive) {
                                rules = rules.filter { $0.id != rule.id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Divider()

            #if os(iOS)
            VStack(alignment: .leading, spacing: 10) {
                TextField(
                    "",
                    text: $patternInput,
                    prompt: Text(isRegex ? L10n.tr("settings.regexEGDraft") : L10n.tr("settings.nameOrFragmentE"))
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)

                HStack(spacing: 12) {
                    Picker("settings.applyTo", selection: $selectedScope) {
                        ForEach(VaultHideTargetScope.allCases) { scope in
                            Text(scope.displayTitle).tag(scope)
                        }
                    }
                    .labelsHidden()

                    Spacer()

                    Toggle("settings.regex", isOn: $isRegex)
                        .fixedSize()
                }

                Button {
                    addRule()
                } label: {
                    Text("settings.addRule")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canAddRule)
            }
            #else
            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $patternInput,
                    prompt: Text(isRegex ? L10n.tr("settings.regexEGDraft") : L10n.tr("settings.nameOrFragmentE"))
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)

                Picker("settings.applyTo", selection: $selectedScope) {
                    ForEach(VaultHideTargetScope.allCases) { scope in
                        Text(scope.displayTitle).tag(scope)
                    }
                }
                .labelsHidden()
                .frame(width: 135)

                Toggle("settings.regex", isOn: $isRegex)
                    .textraCheckboxToggleStyle()

                Button("settings.addRule") {
                    addRule()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canAddRule)
            }
            #endif

            if hasInvalidRegex {
                Text("settings.invalidRegularExpressionSyntax")
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
        }
    }

    private func addRule() {
        let trimmed = patternInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !hasInvalidRegex else { return }
        rules.append(VaultAutoHideRule(
            pattern: trimmed,
            scope: selectedScope,
            isRegex: isRegex,
            isEnabled: true
        ))
        patternInput = ""
    }
}

private struct HiddenVaultItemsInspector: View {
    let items: [HiddenVaultItem]
    let manualPathsCount: Int
    let onUnhideManualPath: (String) -> Void
    let onClearManual: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if items.isEmpty {
                #if os(iOS)
                Text("settings.ios.noFilesOrFolders")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #else
                Text("settings.noFilesOrFolders")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #endif
            } else {
                ForEach(HiddenItemCategory.allCases) { category in
                    let categoryItems = items.filter { $0.category == category }
                    if !categoryItems.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label("\(category.displayTitle) (\(categoryItems.count))", systemImage: category.systemImage)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if category == .manualBlacklist && manualPathsCount > 0 {
                                    Button("settings.clearManual") {
                                        onClearManual()
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.caption2)
                                }
                            }

                            ForEach(categoryItems) { item in
                                HStack(spacing: 8) {
                                    Image(systemName: item.kind == .folder ? "folder.fill" : "doc.text")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 14)

                                    Text(item.relativePath)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .truncationMode(.middle)

                                    Spacer()

                                    if let matchedRule = item.matchedRulePattern {
                                        Text(matchedRule)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.secondary.opacity(0.12), in: Capsule())
                                    }

                                    if category == .manualBlacklist {
                                        Button("settings.unhide") {
                                            onUnhideManualPath(item.relativePath)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .padding(.bottom, 4)
                    }
                }
            }
        }
    }
}

private struct VoicePluginSettingsPanel: View {
    @Bindable var settings: AppSettings
    @State private var engine = VoiceRecorderEngine()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("settings.voice.defaultMode", selection: $settings.voiceDefaultCaptureMode) {
                Text("voice.voiceNoteAudioText").tag(VoiceCaptureMode.audioAndTranscript)
                Text("voice.dictateTextOnly").tag(VoiceCaptureMode.transcriptOnly)
            }

            Picker("settings.voice.defaultLanguage", selection: $settings.voicePreferredLocaleIdentifier) {
                Text("settings.voice.autoSystemLanguage").tag("")
                if !engine.smartLanguageOptions.isEmpty {
                    Section("voice.engine.smartSection") {
                        ForEach(engine.smartLanguageOptions) { option in
                            Text(verbatim: option.displayName).tag(option.id)
                        }
                    }
                }
                if !engine.standardLanguageOptions.isEmpty {
                    Section("voice.engine.standardSection") {
                        ForEach(engine.standardLanguageOptions) { option in
                            Text(verbatim: option.displayName).tag(option.id)
                        }
                    }
                }
            }

            HStack {
                Text("settings.voiceAttachmentsFolder")
                Spacer()
                TextField(text: $settings.voiceAttachmentsFolder, prompt: Text(verbatim: "Attachments")) { EmptyView() }
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }

            #if os(iOS)
            Text("settings.ios.voiceSpeechAnalyzerNote")
                .font(.caption2)
                .foregroundStyle(.secondary)
            #else
            Text("settings.voice.speechAnalyzerNote")
                .font(.caption2)
                .foregroundStyle(.secondary)
            #endif
        }
        .font(.caption)
        .task {
            _ = await engine.loadSupportedLocales(preferred: settings.voicePreferredLocaleIdentifier)
        }
    }
}
