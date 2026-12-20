//
//  IOSWorkspaceShellView.swift
//  Textra
//
//  Adaptive iPhone (5-tab TabView) and iPad (NavigationSplitView + Inspector)
//  root workspace shell with Vault onboarding, file tree management, full plugins,
//  and integrated Quick Viewer sheet for external Files openings.
//

#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

public enum IOSPhoneTab: Hashable {
    case files
    case editor
    case search
    case tools
    case settings
}

public enum IOSSidebarSection: String, CaseIterable, Identifiable {
    case files
    case search
    case bookmarks
    case calendar
    case tags

    public var id: String { rawValue }
}

private enum IOSCreateItemKind {
    case note
    case canvas
    case sketch
    case kanban
    case folder
}

public struct IOSWorkspaceShellView: View {
    @Bindable public var workspace: WorkspaceState
    @Binding public var externalQuickViewerURL: URL?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var phoneTab: IOSPhoneTab = .editor
    @State private var isEditorInputActive: Bool = false
    @State private var pendingHideTabBarTask: Task<Void, Never>?
    @State private var iPadSidebarSection: IOSSidebarSection = .files
    @State private var isInspectorPresented: Bool = false
    @State private var isOpenTabsSheetPresented: Bool = false

    @State private var isCreateLocalVaultPromptPresented: Bool = false
    @State private var localVaultNameInput: String = "Textra Vault"
    @State private var isTutorialPromptPresented: Bool = false
    @State private var tutorialVaultNameInput: String = "Textra Tutorial"

    @State private var createItemKind: IOSCreateItemKind?
    @State private var createTargetFolder: String?
    @State private var createItemNameInput: String = ""
    @State private var renameTargetPath: String?
    @State private var renameInput: String = ""

    public init(
        workspace: WorkspaceState,
        externalQuickViewerURL: Binding<URL?>
    ) {
        self.workspace = workspace
        self._externalQuickViewerURL = externalQuickViewerURL
    }

    private var palette: TextraThemePalette {
        TextraThemePalette.palette(
            for: workspace.settings.themePreset,
            accentPreference: workspace.settings.accentColorPreference,
            colorScheme: colorScheme
        )
    }

    private var quickViewerAllowedContentTypes: [UTType] {
        var list: [UTType] = [.plainText, .json]
        if let md = UTType(filenameExtension: "md") { list.append(md) }
        if let markdown = UTType(filenameExtension: "markdown") { list.append(markdown) }
        if let canvas = UTType(filenameExtension: "canvas") { list.append(canvas) }
        if let sketch = UTType(filenameExtension: "textrasketch") { list.append(sketch) }
        return list
    }

    public var body: some View {
        let baseContent = ZStack {
            palette.windowBackground
                .ignoresSafeArea()

            Group {
                if workspace.vaultManager.activeVaultURL == nil {
                    vaultOnboardingScreen
                } else if horizontalSizeClass == .regular {
                    iPadSplitWorkspace
                } else {
                    iPhoneTabWorkspace
                }
            }

            if let statusMessage = workspace.statusBannerMessage {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(palette.accent)
                        Text(statusMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(palette.primaryText)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .textraCapsuleSurface(settings: workspace.settings, tint: palette.accent.opacity(0.14), interactive: false)
                    .shadow(radius: 8)
                    .padding(.bottom, horizontalSizeClass == .compact ? 68 : 24)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(30)
            }
        }
        .preferredColorScheme(workspace.settings.themePreset.preferredColorScheme)
        .tint(palette.accent)
        .onChange(of: workspace.activeTabID) { _, newValue in
            if newValue != nil && horizontalSizeClass == .compact && workspace.centerMode == .editor {
                phoneTab = .editor
            }
        }
        .onChange(of: workspace.centerMode) { _, newMode in
            if newMode != .editor && horizontalSizeClass == .compact {
                phoneTab = .editor
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) { _ in
            pendingHideTabBarTask?.cancel()
            pendingHideTabBarTask = nil
            if !isEditorInputActive {
                withAnimation(.snappy(duration: 0.16)) {
                    isEditorInputActive = true
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification)) { _ in
            pendingHideTabBarTask?.cancel()
            pendingHideTabBarTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy(duration: 0.16)) {
                    isEditorInputActive = false
                }
            }
        }

        return applyWorkspaceSheets(to: applyImportersAndAlerts(to: baseContent))
    }

    @ViewBuilder
    private func applyImportersAndAlerts<Content: View>(to content: Content) -> some View {
        content
        .alert(L10n.tr("ios.vault.createLocal"), isPresented: $isCreateLocalVaultPromptPresented) {
            TextField(L10n.tr("onboarding.vaultName"), text: $localVaultNameInput)
            Button("common.cancel", role: .cancel) {}
            Button("common.create") {
                do {
                    _ = try workspace.vaultManager.createLocalVault(
                        named: localVaultNameInput,
                        syntax: workspace.settings.syntaxExtensions
                    )
                    workspace.handleVaultSwitch()
                    workspace.settings.hasCompletedOnboarding = true
                    workspace.lastErrorMessage = nil
                } catch {
                    workspace.lastErrorMessage = error.localizedDescription
                }
            }
        } message: {
            Text("ios.vault.localLocationHint")
        }
        .alert(L10n.tr("onboarding.startTutorial"), isPresented: $isTutorialPromptPresented) {
            TextField(L10n.tr("onboarding.vaultName"), text: $tutorialVaultNameInput)
            Button("common.cancel", role: .cancel) {}
            Button("common.create") {
                do {
                    let url = try workspace.vaultManager.createLocalVault(
                        named: tutorialVaultNameInput,
                        syntax: workspace.settings.syntaxExtensions
                    )
                    try workspace.vaultManager.createStarterVault(at: url, syntax: workspace.settings.syntaxExtensions)
                    workspace.handleVaultSwitch()
                    workspace.settings.hasCompletedOnboarding = true
                    workspace.isOnboardingPresented = false
                    workspace.lastErrorMessage = nil
                } catch {
                    workspace.lastErrorMessage = error.localizedDescription
                }
            }
        }
        .alert(createAlertTitle, isPresented: Binding(
            get: { createItemKind != nil },
            set: { if !$0 { createItemKind = nil } }
        )) {
            TextField(L10n.tr("vault.name"), text: $createItemNameInput)
            Button("common.cancel", role: .cancel) { createItemKind = nil }
            Button("common.create") {
                commitCreateItem()
            }
        }
        .alert(L10n.tr("vault.rename"), isPresented: Binding(
            get: { renameTargetPath != nil },
            set: { if !$0 { renameTargetPath = nil } }
        )) {
            TextField(L10n.tr("vault.newName"), text: $renameInput)
            Button("common.cancel", role: .cancel) { renameTargetPath = nil }
            Button("vault.rename") {
                if let target = renameTargetPath {
                    workspace.renameNoteOrFolder(from: target, to: renameInput)
                }
                renameTargetPath = nil
            }
        }
        .alert(L10n.tr("common.error"), isPresented: Binding(
            get: { workspace.lastErrorMessage != nil },
            set: { if !$0 { workspace.lastErrorMessage = nil } }
        )) {
            Button("common.ok", role: .cancel) { workspace.lastErrorMessage = nil }
        } message: {
            Text(verbatim: workspace.lastErrorMessage ?? "")
        }
        .alert(L10n.tr("empty.noVault.title"), isPresented: $workspace.isOnboardingPresented) {
            Button("onboarding.startTutorial") {
                tutorialVaultNameInput = "Textra Tutorial"
                isTutorialPromptPresented = true
            }
            Button("onboarding.skip", role: .cancel) {
                workspace.settings.hasCompletedOnboarding = true
                workspace.isOnboardingPresented = false
            }
        } message: {
            Text("ios.onboarding.message")
        }
    }

    @ViewBuilder
    private func applyWorkspaceSheets<Content: View>(to content: Content) -> some View {
        content
        .sheet(isPresented: $workspace.isQuickSwitcherPresented) {
            QuickSwitcherView(workspace: workspace, palette: palette)
        }
        .sheet(isPresented: $workspace.isCommandPalettePresented) {
            CommandPaletteView(workspace: workspace, palette: palette)
        }
        .sheet(isPresented: $workspace.isFileRecoveryPresented) {
            FileRecoveryView(workspace: workspace, palette: palette)
        }
        .sheet(isPresented: $workspace.isTemplaterModalPresented) {
            TemplaterModalView(workspace: workspace, palette: palette)
        }
        .sheet(isPresented: $workspace.isQuickAddPresented) {
            QuickAddModalView(workspace: workspace, settings: workspace.settings, palette: palette)
        }
        .sheet(isPresented: $workspace.isWebClipperPresented) {
            WebClipperModalView(workspace: workspace, palette: palette)
        }
        .sheet(isPresented: $workspace.isHTMLConverterPresented) {
            HTMLConverterModalView(workspace: workspace, palette: palette)
        }
        .sheet(isPresented: $workspace.isCreateFlashcardPresented) {
            CreateFlashcardModalView(workspace: workspace, palette: palette)
        }
        .sheet(isPresented: $workspace.isTableEditorPresented) {
            AdvancedTableEditorView(
                initialTable: workspace.activeTableEditContext?.table ?? workspace.currentEditableTable(),
                palette: palette,
                onApply: { edited in
                    workspace.applyEditedTable(edited)
                }
            )
        }
        .sheet(isPresented: $workspace.isExportSheetPresented) {
            ExportPrintSheetView(workspace: workspace, palette: palette)
        }
        .sheet(isPresented: $workspace.isVoiceRecorderPresented) {
            VoiceRecorderSheetView(workspace: workspace, palette: palette)
        }
        .alert(
            L10n.fmt(
                "encryption.encrypt",
                workspace.pendingEncryptNoticePath.map {
                    (($0 as NSString).lastPathComponent as NSString).deletingPathExtension
                } ?? ""
            ),
            isPresented: Binding(
                get: { workspace.pendingEncryptNoticePath != nil },
                set: { if !$0 { workspace.cancelFirstTimeEncryptionNotice() } }
            )
        ) {
            Button("encryption.ok") {
                workspace.confirmFirstTimeEncryptionNotice(dontShowAgain: false)
            }
            Button("encryption.okDonTShow") {
                workspace.confirmFirstTimeEncryptionNotice(dontShowAgain: true)
            }
            Button("common.cancel", role: .cancel) {
                workspace.cancelFirstTimeEncryptionNotice()
            }
        } message: {
            Text("encryption.ios.firstTimeMessage")
        }
        .sheet(item: Binding(
            get: { workspace.encryptSheetTargetPath.map(PathModalTarget.init) },
            set: { if $0 == nil { workspace.encryptSheetTargetPath = nil } }
        )) { target in
            EncryptNoteSheetView(
                relativePath: target.relativePath,
                palette: palette,
                onEncrypt: { password, hint, purge in
                    try workspace.encryptNote(
                        relativePath: target.relativePath,
                        password: password,
                        hint: hint,
                        purgePlaintextSnapshots: purge
                    )
                    workspace.encryptSheetTargetPath = nil
                },
                onCancel: { workspace.encryptSheetTargetPath = nil }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(item: Binding(
            get: { workspace.changePasswordTargetPath.map(PathModalTarget.init) },
            set: { if $0 == nil { workspace.changePasswordTargetPath = nil } }
        )) { target in
            let existingHint = workspace.encryptionSessions.session(for: target.relativePath)?.hint
                ?? (try? workspace.vaultManager.readNote(relativePath: target.relativePath).rawText)
                    .flatMap { NoteEncryptionEngine.extractHint(from: $0) }
            ChangeNotePasswordSheetView(
                relativePath: target.relativePath,
                existingHint: existingHint,
                palette: palette,
                onChangePassword: { currentPW, newPW, newHint in
                    try workspace.changeNotePassword(
                        relativePath: target.relativePath,
                        currentPassword: currentPW,
                        newPassword: newPW,
                        newHint: newHint
                    )
                    workspace.changePasswordTargetPath = nil
                },
                onCancel: { workspace.changePasswordTargetPath = nil }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(item: Binding(
            get: { workspace.decryptPermanentlyTargetPath.map(PathModalTarget.init) },
            set: { if $0 == nil { workspace.decryptPermanentlyTargetPath = nil } }
        )) { target in
            DecryptNoteSheetView(
                relativePath: target.relativePath,
                palette: palette,
                onDecrypt: { pw in
                    try workspace.decryptNotePermanently(
                        relativePath: target.relativePath,
                        password: pw
                    )
                    workspace.decryptPermanentlyTargetPath = nil
                },
                onCancel: { workspace.decryptPermanentlyTargetPath = nil }
            )
            .presentationDetents([.medium])
        }
        .sheet(item: $workspace.pendingURLWriteRequest) { request in
            URLWriteConfirmationSheetView(
                request: request,
                palette: palette,
                onAllow: { workspace.confirmPendingURLWrite() },
                onDeny: { workspace.cancelPendingURLWrite() }
            )
            .interactiveDismissDisabled(true)
        }
        .sheet(isPresented: $isOpenTabsSheetPresented) {
            openTabsSheet
        }
        .sheet(item: Binding(
            get: { externalQuickViewerURL.map { QuickViewerFileTarget(url: $0) } },
            set: { if $0 == nil { externalQuickViewerURL = nil } }
        )) { target in
            IOSQuickViewerSheetView(
                fileURL: target.url,
                workspace: workspace,
                onOpenInVaultAndDismiss: {
                    externalQuickViewerURL = nil
                    if horizontalSizeClass == .compact {
                        phoneTab = .editor
                    }
                },
                onOpenSiblingURL: { siblingURL in
                    externalQuickViewerURL = siblingURL
                }
            )
        }
    }

    // MARK: - Onboarding Screen (No Active Vault)

    private var vaultOnboardingScreen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        Image(systemName: "book.pages.fill")
                            .font(.system(size: 52, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        Text("empty.noVault.title")
                            .font(.title.bold())
                            .foregroundStyle(palette.primaryText)
                        Text("ios.vault.localLocationHint")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 24)

                    VStack(spacing: 12) {
                        Button {
                            localVaultNameInput = "Textra Vault"
                            isCreateLocalVaultPromptPresented = true
                        } label: {
                            Label("ios.vault.createLocal", systemImage: "folder.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)

                        Button {
                            presentVaultFolderPicker()
                        } label: {
                            Label("ios.vault.openFromFiles", systemImage: "folder")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)

                        Button {
                            tutorialVaultNameInput = "Textra Tutorial"
                            isTutorialPromptPresented = true
                        } label: {
                            Label("onboarding.startTutorial", systemImage: "sparkles")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)

                        Button {
                            presentExternalFilePicker()
                        } label: {
                            Label("menu.openFile", systemImage: "doc.viewfinder")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                    .frame(maxWidth: 420)

                    if !workspace.vaultManager.savedVaults.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("settings.connectedVaultsSandboxSecurity")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondaryText)
                            ForEach(workspace.vaultManager.savedVaults) { vault in
                                Button {
                                    workspace.switchToVault(vault)
                                } label: {
                                    HStack {
                                        Image(systemName: "externaldrive.fill")
                                            .foregroundStyle(palette.accent)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(vault.name)
                                                .font(.headline)
                                                .foregroundStyle(palette.primaryText)
                                            Text(vault.rootPath)
                                                .font(.caption2)
                                                .foregroundStyle(palette.secondaryText)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption)
                                            .foregroundStyle(palette.secondaryText)
                                    }
                                    .padding(12)
                                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: 420)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(palette.windowBackground)
        }
    }

    // MARK: - iPad Split View Shell

    private var iPadSplitWorkspace: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                vaultSwitcherHeader
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                Picker("Sidebar", selection: $iPadSidebarSection) {
                    Image(systemName: "folder").tag(IOSSidebarSection.files)
                    Image(systemName: "magnifyingglass").tag(IOSSidebarSection.search)
                    Image(systemName: "bookmark").tag(IOSSidebarSection.bookmarks)
                    Image(systemName: "calendar").tag(IOSSidebarSection.calendar)
                    Image(systemName: "number").tag(IOSSidebarSection.tags)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)

                Divider()

                switch iPadSidebarSection {
                case .files:
                    fileExplorerList
                case .search:
                    searchView
                case .bookmarks:
                    bookmarksList
                case .calendar:
                    CalendarSidebarView(workspace: workspace, palette: palette)
                case .tags:
                    tagsList
                }
            }
            .background(palette.sidebarBackground)
            .navigationTitle(workspace.vaultManager.activeVault?.name ?? "Textra")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    newItemMenu(folder: nil)
                }
            }
        } detail: {
            VStack(spacing: 0) {
                if !workspace.openTabs.isEmpty && workspace.centerMode == .editor {
                    openTabsStrip
                    Divider()
                }
                activeCenterSurface
            }
            .background(palette.editorBackground)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    editorToolbarItems
                    Button {
                        isInspectorPresented.toggle()
                    } label: {
                        Image(systemName: "sidebar.right")
                    }
                }
            }
            .inspector(isPresented: $isInspectorPresented) {
                IOSInspectorView(workspace: workspace, palette: palette) {
                    isInspectorPresented = false
                }
            }
        }
    }

    // MARK: - iPhone 5-Tab Workspace

    private var iPhoneTabWorkspace: some View {
        TabView(selection: $phoneTab) {
            NavigationStack {
                VStack(spacing: 0) {
                    vaultSwitcherHeader
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    Divider()
                    fileExplorerList
                }
                .background {
                    palette.windowBackground.ignoresSafeArea()
                }
                .navigationTitle(workspace.vaultManager.activeVault?.name ?? L10n.tr("ios.tab.files"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        newItemMenu(folder: nil)
                    }
                }
            }
            .tabItem { Label("ios.tab.files", systemImage: "folder") }
            .tag(IOSPhoneTab.files)

            NavigationStack {
                activeCenterSurface
                    .background {
                        palette.editorBackground.ignoresSafeArea()
                    }
                    .navigationTitle(activeHeaderTitle)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            if !workspace.openTabs.isEmpty {
                                Button {
                                    isOpenTabsSheetPresented = true
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "square.stack")
                                        Text(verbatim: "\(workspace.openTabs.count)")
                                            .font(.caption.monospacedDigit())
                                    }
                                }
                            }
                        }

                        ToolbarItemGroup(placement: .primaryAction) {
                            editorToolbarItems
                            if workspace.centerMode == .editor && workspace.activeDocument?.fileKind == .markdown {
                                Button {
                                    isInspectorPresented = true
                                } label: {
                                    Image(systemName: "info.circle")
                                }
                            }
                        }
                    }
            }
            .toolbar(isEditorInputActive ? .hidden : .visible, for: .tabBar)
            .sheet(isPresented: $isInspectorPresented) {
                NavigationStack {
                    IOSInspectorView(workspace: workspace, palette: palette) {
                        isInspectorPresented = false
                    }
                    .navigationTitle(L10n.tr("ios.editor.inspector"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("common.done") { isInspectorPresented = false }
                        }
                    }
                }
            }
            .tabItem { Label("ios.tab.editor", systemImage: "doc.text") }
            .tag(IOSPhoneTab.editor)

            NavigationStack {
                searchView
                    .background {
                        palette.windowBackground.ignoresSafeArea()
                    }
                    .navigationTitle(L10n.tr("ios.tab.search"))
                    .navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label("ios.tab.search", systemImage: "magnifyingglass") }
            .tag(IOSPhoneTab.search)

            toolsHubTab
                .tabItem { Label("ios.tab.tools", systemImage: "square.grid.2x2") }
                .tag(IOSPhoneTab.tools)

            SettingsView(
                settings: workspace.settings,
                vaultManager: workspace.vaultManager,
                workspace: workspace,
                onReindex: { workspace.reindexActiveVault() },
                onRebuildSemanticIndex: { workspace.refreshSemanticIndex(forceRebuild: true) },
                onVisibilityRulesChanged: { workspace.applyVisibilityRulesChanged() },
                onShowOnboarding: { workspace.isOnboardingPresented = true },
                onVaultChanged: { workspace.handleVaultSwitch() }
            )
            .tabItem { Label("ios.tab.settings", systemImage: "gearshape") }
            .tag(IOSPhoneTab.settings)
        }
    }

    // MARK: - Active Center Surface & Editor Toolbar

    private var activeHeaderTitle: String {
        switch workspace.centerMode {
        case .globalGraph: return L10n.tr("graph.global")
        case .tasksDashboard: return L10n.tr("plugins.tasks.title")
        case .bases: return L10n.tr("plugins.bases.title")
        case .flashcards: return L10n.tr("plugins.flashcards.title")
        case .editor: return workspace.activeDocument?.title ?? "Textra"
        }
    }

    @ViewBuilder
    private var activeCenterSurface: some View {
        switch workspace.centerMode {
        case .globalGraph:
            GlobalGraphView(workspace: workspace, palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .tasksDashboard:
            TasksDashboardView(workspace: workspace, palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .bases(let folder):
            BasesView(workspace: workspace, palette: palette, initialFolder: folder)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .flashcards:
            FlashcardsReviewView(
                workspace: workspace,
                vaultManager: workspace.vaultManager,
                settings: workspace.settings,
                palette: palette
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .editor:
            DualModeEditorView(workspace: workspace, palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var editorToolbarItems: some View {
        if workspace.centerMode != .editor {
            Button("common.done") {
                workspace.centerMode = .editor
            }
        } else {
            Menu {
                Button {
                    workspace.isQuickSwitcherPresented = true
                } label: {
                    Label("palette.quickSwitcher", systemImage: "magnifyingglass")
                }

                Button {
                    workspace.isCommandPalettePresented = true
                } label: {
                    Label("Command Palette", systemImage: "command")
                }

                Button {
                    workspace.openDailyNote()
                } label: {
                    Label("nav.dailyNote", systemImage: "calendar")
                }

                Button {
                    workspace.isQuickAddPresented = true
                } label: {
                    Label("menu.quickaddCapture", systemImage: "bolt.circle")
                }

                if let doc = workspace.activeDocument, doc.fileKind == .markdown, !workspace.isNoteLocked(document: doc) {
                    Divider()

                    if workspace.settings.isPluginEnabled(.voiceNotes) {
                        Button {
                            workspace.openVoiceRecorder()
                        } label: {
                            Label("editor.voiceNoteDictate", systemImage: "mic")
                        }
                    }

                    Button {
                        workspace.openExportSheet()
                    } label: {
                        Label("editor.exportPrint", systemImage: "square.and.arrow.up")
                    }

                    if workspace.settings.isPluginEnabled(.linter) {
                        Button {
                            _ = workspace.lintActiveDocument()
                        } label: {
                            Label("editor.formatLintNote", systemImage: "wand.and.stars")
                        }
                    }

                    if workspace.settings.isPluginEnabled(.outlinerTablesQuickAdd) {
                        if let tabID = workspace.activeTabID {
                            Button {
                                workspace.toggleOutliner(for: tabID)
                            } label: {
                                Label("plugins.outliner.title", systemImage: "list.bullet.indent")
                            }
                        }

                        Button {
                            workspace.openTableEditorForActiveCursor()
                        } label: {
                            Label("plugins.tables.title", systemImage: "tablecells.badge.ellipsis")
                        }
                    }

                    Button {
                        workspace.isFileRecoveryPresented = true
                    } label: {
                        Label("palette.openFileRecoverySnapshots", systemImage: "clock.arrow.circlepath")
                    }

                    Divider()

                    if doc.isEncrypted {
                        Button {
                            workspace.lockNote(relativePath: doc.relativePath)
                        } label: {
                            Label("editor.lockNow", systemImage: "lock")
                        }
                        Button {
                            workspace.changePasswordTargetPath = doc.relativePath
                        } label: {
                            Label("editor.changePassword", systemImage: "key")
                        }
                        Button(role: .destructive) {
                            workspace.decryptPermanentlyTargetPath = doc.relativePath
                        } label: {
                            Label("editor.removeEncryption", systemImage: "lock.open")
                        }
                    } else {
                        Button {
                            workspace.beginEncryptNote(relativePath: doc.relativePath)
                        } label: {
                            Label("editor.lockNoteWithPassword", systemImage: "lock")
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    // MARK: - Vault Switcher & File Explorer

    private var vaultSwitcherHeader: some View {
        HStack {
            Menu {
                ForEach(workspace.vaultManager.savedVaults) { vault in
                    Button {
                        workspace.switchToVault(vault)
                    } label: {
                        if vault.id == workspace.vaultManager.activeVault?.id {
                            Label(vault.name, systemImage: "checkmark")
                        } else {
                            Text(vault.name)
                        }
                    }
                }
                Divider()
                Button {
                    localVaultNameInput = "Textra Vault"
                    isCreateLocalVaultPromptPresented = true
                } label: {
                    Label("ios.vault.createLocal", systemImage: "folder.badge.plus")
                }
                Button {
                    presentVaultFolderPicker()
                } label: {
                    Label("ios.vault.openFromFiles", systemImage: "folder")
                }
                Button {
                    presentExternalFilePicker()
                } label: {
                    Label("menu.openFile", systemImage: "doc.viewfinder")
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "externaldrive.fill")
                        .foregroundStyle(palette.accent)
                    Text(workspace.vaultManager.activeVault?.name ?? "Vault")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryText)
                }
            }
            Spacer()
            Button {
                workspace.reindexActiveVault()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var fileExplorerList: some View {
        List {
            if !workspace.vaultManager.bookmarks.isEmpty {
                Section("sidebar.bookmarks") {
                    ForEach(workspace.vaultManager.bookmarks) { bm in
                        Button {
                            workspace.openNote(relativePath: bm.relativePath)
                            workspace.centerMode = .editor
                        } label: {
                            Label(bm.title, systemImage: "bookmark.fill")
                                .foregroundStyle(palette.primaryText)
                        }
                        .listRowBackground(palette.editorBackground)
                    }
                }
            }

            Section("ios.tab.files") {
                if workspace.vaultManager.rootNodes.isEmpty {
                    Text("vault.noFiles")
                        .foregroundStyle(palette.secondaryText)
                        .listRowBackground(palette.editorBackground)
                } else {
                    OutlineGroup(workspace.vaultManager.rootNodes, children: \.children) { node in
                        fileNodeRow(node)
                            .listRowBackground(palette.editorBackground)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground)
    }

    @ViewBuilder
    private func fileNodeRow(_ node: VaultNode) -> some View {
        if node.kind == .folder {
            Label(node.name, systemImage: "folder.fill")
                .foregroundStyle(palette.accent)
                .contextMenu {
                    Button {
                        promptCreate(.note, inFolder: node.relativePath)
                    } label: {
                        Label("vault.newNote", systemImage: "square.and.pencil")
                    }
                    Button {
                        promptCreate(.folder, inFolder: node.relativePath)
                    } label: {
                        Label("vault.newFolder", systemImage: "folder.badge.plus")
                    }
                    Divider()
                    Button {
                        renameTargetPath = node.relativePath
                        renameInput = node.name
                    } label: {
                        Label("vault.rename", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        workspace.deleteNode(relativePath: node.relativePath)
                    } label: {
                        Label("common.delete", systemImage: "trash")
                    }
                }
        } else {
            Button {
                workspace.openNote(relativePath: node.relativePath)
                workspace.centerMode = .editor
                if horizontalSizeClass == .compact {
                    phoneTab = .editor
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: iconForNodeKind(node.kind))
                        .foregroundStyle(node.isEncrypted ? Color.orange : palette.secondaryText)
                    Text(node.name)
                        .foregroundStyle(
                            workspace.activeDocument?.relativePath == node.relativePath
                                ? palette.accent
                                : palette.primaryText
                        )
                        .lineLimit(1)
                    Spacer()
                    if node.isEncrypted {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.orange)
                    }
                }
            }
            .contextMenu {
                Button {
                    workspace.vaultManager.toggleBookmark(relativePath: node.relativePath, title: node.name)
                } label: {
                    Label(
                        workspace.vaultManager.isBookmarked(relativePath: node.relativePath) ? "Remove Bookmark" : "Add Bookmark",
                        systemImage: "bookmark"
                    )
                }
                Button {
                    renameTargetPath = node.relativePath
                    renameInput = node.name
                } label: {
                    Label("vault.rename", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    workspace.deleteNode(relativePath: node.relativePath)
                } label: {
                    Label("common.delete", systemImage: "trash")
                }
            }
        }
    }

    private func newItemMenu(folder: String?) -> some View {
        Menu {
            Button {
                promptCreate(.note, inFolder: folder)
            } label: {
                Label("vault.newNote", systemImage: "square.and.pencil")
            }
            Button {
                promptCreate(.canvas, inFolder: folder)
            } label: {
                Label("vault.newCanvas", systemImage: "square.on.square.dashed")
            }
            Button {
                promptCreate(.sketch, inFolder: folder)
            } label: {
                Label("vault.newSketch", systemImage: "pencil.and.outline")
            }
            Button {
                promptCreate(.kanban, inFolder: folder)
            } label: {
                Label("vault.newKanban", systemImage: "rectangle.split.3x1")
            }
            Button {
                promptCreate(.folder, inFolder: folder)
            } label: {
                Label("vault.newFolder", systemImage: "folder.badge.plus")
            }
            Divider()
            Button {
                presentExternalFilePicker()
            } label: {
                Label("menu.openFile", systemImage: "doc.viewfinder")
            }
        } label: {
            Image(systemName: "plus")
        }
    }

    // MARK: - Search, Tags, Bookmarks, Tools Hub

    private var searchView: some View {
        List {
            if workspace.searchResults.isEmpty {
                if workspace.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.title2)
                                .foregroundStyle(palette.secondaryText)
                            Text("search.typeToSearch")
                                .font(.subheadline)
                                .foregroundStyle(palette.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    ContentUnavailableView.search(text: workspace.searchQuery)
                        .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(workspace.searchResults) { result in
                        Button {
                            workspace.openNote(relativePath: result.relativePath, highlightTarget: true)
                            workspace.centerMode = .editor
                            if horizontalSizeClass == .compact {
                                phoneTab = .editor
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(result.title)
                                    .font(.headline)
                                    .foregroundStyle(palette.primaryText)
                                if !result.snippet.isEmpty {
                                    Text(result.snippet)
                                        .font(.caption)
                                        .foregroundStyle(palette.secondaryText)
                                        .lineLimit(2)
                                }
                                Text(result.relativePath)
                                    .font(.caption2)
                                    .foregroundStyle(palette.accent)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowBackground(palette.editorBackground)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground)
        .searchable(
            text: $workspace.searchQuery,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: Text("search.placeholder")
        )
        .onChange(of: workspace.searchQuery) { _, _ in
            workspace.runSearch()
        }
        .onSubmit(of: .search) {
            workspace.runSearch()
        }
        .onAppear { workspace.runSearch() }
    }

    private var bookmarksList: some View {
        List {
            if workspace.vaultManager.bookmarks.isEmpty {
                Text("ios.bookmarks.emptyHint")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            } else {
                ForEach(workspace.vaultManager.bookmarks) { item in
                    Button {
                        workspace.openNote(relativePath: item.relativePath)
                        workspace.centerMode = .editor
                    } label: {
                        Label(item.title, systemImage: "bookmark.fill")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground)
    }

    private var tagsList: some View {
        let tagTree = workspace.vaultManager.linkIndex.nestedTagTree()
        return List {
            if tagTree.isEmpty {
                Text("workspace.noTagsFoundIn")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            } else {
                ForEach(tagTree) { node in
                    Button {
                        workspace.filterSearchByTag(node.fullPath)
                        iPadSidebarSection = .search
                    } label: {
                        HStack {
                            Text(verbatim: "#\(node.fullPath)")
                            Spacer()
                            Text(verbatim: "\(node.noteCount)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.secondaryText)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground)
    }

    private var toolsHubTab: some View {
        NavigationStack {
            List {
                Section("plugins.captureAndTemplates") {
                    Button {
                        workspace.openDailyNote()
                        workspace.centerMode = .editor
                        phoneTab = .editor
                    } label: {
                        Label("nav.dailyNote", systemImage: "calendar")
                    }

                    Button {
                        workspace.isQuickAddPresented = true
                    } label: {
                        Label("menu.quickaddCapture", systemImage: "bolt.circle")
                    }

                    Button {
                        workspace.isTemplaterModalPresented = true
                    } label: {
                        Label("palette.insertOrApplyTemplate", systemImage: "doc.badge.gearshape")
                    }

                    if workspace.settings.isPluginEnabled(.webClipper) {
                        Button {
                            workspace.isWebClipperPresented = true
                        } label: {
                            Label("menu.clipURLToMarkdown", systemImage: "globe.badge.chevron.backward")
                        }
                    }

                    if workspace.settings.isPluginEnabled(.htmlMarkdownConverter) {
                        Button {
                            workspace.openHTMLConverter()
                        } label: {
                            Label("converter.title", systemImage: "arrow.left.arrow.right.square")
                        }
                    }
                }

                Section("plugins.knowledgeAndReview") {
                    Button {
                        workspace.centerMode = .globalGraph
                        phoneTab = .editor
                    } label: {
                        Label("graph.global", systemImage: "point.3.connected.trianglepath.dotted")
                    }

                    Button {
                        workspace.centerMode = .tasksDashboard
                        phoneTab = .editor
                    } label: {
                        Label("plugins.tasks.title", systemImage: "checklist")
                    }

                    Button {
                        workspace.centerMode = .flashcards
                        phoneTab = .editor
                    } label: {
                        Label("plugins.flashcards.title", systemImage: "rectangle.stack.badge.play")
                    }

                    Button {
                        workspace.centerMode = .bases(folder: nil)
                        phoneTab = .editor
                    } label: {
                        Label("plugins.bases.title", systemImage: "tablecells")
                    }

                    NavigationLink {
                        CalendarSidebarView(workspace: workspace, palette: palette)
                            .navigationTitle(L10n.tr("plugins.calendar.title"))
                    } label: {
                        Label("plugins.calendar.title", systemImage: "calendar.circle")
                    }
                }

                Section("ios.tab.files") {
                    Button {
                        presentExternalFilePicker()
                    } label: {
                        Label("menu.openFile", systemImage: "doc.viewfinder")
                    }

                    Button {
                        workspace.isFileRecoveryPresented = true
                    } label: {
                        Label("palette.openFileRecoverySnapshots", systemImage: "clock.arrow.circlepath")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground)
            .navigationTitle(L10n.tr("ios.tab.tools"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - iPad Tab Strip & iPhone Open Tabs Sheet

    private var openTabsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(workspace.openTabs) { tab in
                    let isActive = tab.id == workspace.activeTabID
                    HStack(spacing: 6) {
                        Button {
                            workspace.activeTabID = tab.id
                            workspace.centerMode = .editor
                        } label: {
                            HStack(spacing: 4) {
                                if tab.document.isEncrypted {
                                    Image(systemName: workspace.isNoteLocked(document: tab.document) ? "lock.fill" : "lock.open.fill")
                                        .font(.caption2)
                                        .foregroundStyle(workspace.isNoteLocked(document: tab.document) ? .orange : .green)
                                }
                                Text(tab.document.title)
                                    .font(.caption.weight(isActive ? .semibold : .regular))
                                    .lineLimit(1)
                                if tab.document.isDirty {
                                    Circle().fill(palette.accent).frame(width: 5, height: 5)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Button {
                            workspace.closeTab(tab.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(isActive ? palette.accent.opacity(0.18) : palette.cardBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isActive ? palette.accent.opacity(0.5) : palette.border.opacity(0.5), lineWidth: 1)
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(palette.sidebarBackground)
    }

    private var openTabsSheet: some View {
        NavigationStack {
            List {
                ForEach(workspace.openTabs) { tab in
                    HStack {
                        Button {
                            workspace.activeTabID = tab.id
                            workspace.centerMode = .editor
                            isOpenTabsSheetPresented = false
                        } label: {
                            HStack {
                                Image(systemName: iconForNodeKind(tab.document.fileKind))
                                    .foregroundStyle(tab.id == workspace.activeTabID ? palette.accent : palette.secondaryText)
                                VStack(alignment: .leading) {
                                    Text(tab.document.title)
                                        .font(.headline)
                                    Text(tab.document.relativePath)
                                        .font(.caption2)
                                        .foregroundStyle(palette.secondaryText)
                                }
                                Spacer()
                                if tab.document.isDirty {
                                    Circle().fill(palette.accent).frame(width: 6, height: 6)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            workspace.closeTab(tab.id)
                        } label: {
                            Label("common.close", systemImage: "xmark")
                        }
                    }
                }
            }
            .navigationTitle(L10n.tr("ios.editor.openTabs"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.done") { isOpenTabsSheetPresented = false }
                }
            }
        }
    }

    // MARK: - Helpers

    private var createAlertTitle: String {
        switch createItemKind {
        case .note: return L10n.tr("vault.newNote")
        case .canvas: return L10n.tr("vault.newCanvas")
        case .sketch: return L10n.tr("vault.newSketch")
        case .kanban: return L10n.tr("vault.newKanban")
        case .folder: return L10n.tr("vault.newFolder")
        case .none: return ""
        }
    }

    private func promptCreate(_ kind: IOSCreateItemKind, inFolder folder: String?) {
        createTargetFolder = folder
        createItemNameInput = ""
        createItemKind = kind
    }

    private func commitCreateItem() {
        let name = createItemNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = createItemKind
        let folder = createTargetFolder
        createItemKind = nil
        switch kind {
        case .note:
            workspace.createAndOpenNote(named: name.isEmpty ? nil : name, inFolder: folder)
        case .canvas:
            workspace.createAndOpenCanvas(named: name.isEmpty ? nil : name, inFolder: folder)
        case .sketch:
            workspace.createAndOpenSketch(named: name.isEmpty ? nil : name, inFolder: folder)
        case .kanban:
            workspace.createAndOpenKanbanBoard(named: name.isEmpty ? nil : name, inFolder: folder)
        case .folder:
            if !name.isEmpty {
                workspace.createFolder(named: name, inFolder: folder)
            }
        case .none:
            break
        }
    }

    private func iconForNodeKind(_ kind: VaultFileKind) -> String {
        switch kind {
        case .folder: return "folder.fill"
        case .markdown: return "doc.text"
        case .canvas: return "square.on.square.dashed"
        case .sketch: return "pencil.and.outline"
        case .pdf: return "doc.richtext"
        case .image: return "photo"
        case .audio: return "waveform"
        case .other: return "doc"
        }
    }
}

private struct QuickViewerFileTarget: Identifiable {
    let url: URL
    var id: String { QuickViewerSupportedFile.canonicalURL(for: url).path }
}

private struct IOSInspectorView: View {
    @Bindable var workspace: WorkspaceState
    let palette: TextraThemePalette
    let onClose: () -> Void

    @State private var selectedTab: RightSidebarTab = .outline

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $selectedTab) {
                Image(systemName: "list.bullet.indent").tag(RightSidebarTab.outline)
                Image(systemName: "arrow.triangle.branch").tag(RightSidebarTab.backlinks)
                Image(systemName: "sparkles").tag(RightSidebarTab.related)
                Image(systemName: "point.3.connected.trianglepath.dotted").tag(RightSidebarTab.localGraph)
                Image(systemName: "tag").tag(RightSidebarTab.properties)
            }
            .pickerStyle(.segmented)
            .padding(10)

            Divider()

            ScrollView {
                switch selectedTab {
                case .outline:
                    outlineSection
                case .backlinks, .outgoingLinks:
                    backlinksSection
                case .related:
                    relatedSection
                case .localGraph:
                    LocalGraphInspectorView(workspace: workspace, palette: palette)
                        .padding(10)
                case .properties:
                    if let doc = workspace.activeDocument {
                        let parsed = MarkdownParser.parseCached(doc.rawText, syntax: workspace.settings.syntaxExtensions)
                        PropertiesEditorView(
                            properties: parsed.frontmatter,
                            palette: palette,
                            onSaveProperty: { key, value, kind in
                                workspace.addOrUpdateYAMLProperty(key: key, value: value, kind: kind)
                            },
                            onDeleteProperty: { key in
                                workspace.removeYAMLProperty(key: key)
                            }
                        )
                    }
                }
            }
        }
        .background(palette.sidebarBackground)
    }

    @ViewBuilder
    private var outlineSection: some View {
        if let doc = workspace.activeDocument, doc.fileKind == .markdown, !workspace.isNoteLocked(document: doc) {
            let parsed = MarkdownParser.parseCached(doc.rawText, syntax: workspace.settings.syntaxExtensions)
            VStack(alignment: .leading, spacing: 6) {
                if parsed.headings.isEmpty {
                    Text("quickViewer.noHeadings")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                } else {
                    ForEach(parsed.headings) { heading in
                        Button {
                            workspace.jumpToLine(heading.lineNumber)
                            onClose()
                        } label: {
                            HStack {
                                Text(verbatim: heading.title)
                                    .font(.subheadline)
                                    .foregroundStyle(palette.primaryText)
                                Spacer()
                            }
                            .padding(.leading, CGFloat(max(0, heading.level - 1)) * 12)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private var backlinksSection: some View {
        if let doc = workspace.activeDocument {
            let matches = workspace.vaultManager.linkIndex.backlinks(for: doc.relativePath)
            VStack(alignment: .leading, spacing: 8) {
                if matches.isEmpty {
                    Text("quickViewer.noHeadings")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                } else {
                    ForEach(matches) { match in
                        Button {
                            workspace.openNote(relativePath: match.sourceRelativePath, atLine: match.lineNumber, highlightTarget: true)
                            onClose()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(match.sourceTitle)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.accent)
                                Text(match.snippet)
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private var relatedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(workspace.relatedMatches) { match in
                Button {
                    workspace.openNote(relativePath: match.relativePath, highlightTarget: true)
                    onClose()
                } label: {
                    HStack {
                        Text(match.title)
                            .font(.subheadline)
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        Text(verbatim: "\(Int((match.score * 100).rounded()))%")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.accent)
                    }
                    .padding(8)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
    }
}

extension IOSWorkspaceShellView {
    private func presentVaultFolderPicker() {
        IOSDocumentPickerPresenter.present(forOpeningContentTypes: [.folder]) { url in
            do {
                try workspace.vaultManager.openVault(at: url, syntax: workspace.settings.syntaxExtensions)
                workspace.handleVaultSwitch()
                workspace.settings.hasCompletedOnboarding = true
                workspace.lastErrorMessage = nil
            } catch {
                workspace.lastErrorMessage = error.localizedDescription
            }
        }
    }

    private func presentExternalFilePicker() {
        IOSDocumentPickerPresenter.present(forOpeningContentTypes: quickViewerAllowedContentTypes) { url in
            if QuickViewerSupportedFile.fileKind(for: url) != nil {
                externalQuickViewerURL = url
            } else {
                workspace.lastErrorMessage = L10n.tr("quickViewer.unsupportedFormat")
            }
        }
    }
}

/// Presents `UIDocumentPickerViewController` directly on the topmost active UIViewController
/// so multiple folder/file triggers in SwiftUI menus and nested NavigationStacks never collide.
@MainActor
enum IOSDocumentPickerPresenter {
    private static var activeCoordinator: Coordinator?

    static func present(
        forOpeningContentTypes contentTypes: [UTType],
        onPick: @escaping (URL) -> Void
    ) {
        presentAfterDismissalIfNeeded(
            forOpeningContentTypes: contentTypes,
            remainingRetries: 1,
            onPick: onPick
        )
    }

    private static func presentAfterDismissalIfNeeded(
        forOpeningContentTypes contentTypes: [UTType],
        remainingRetries: Int,
        onPick: @escaping (URL) -> Void
    ) {
        DispatchQueue.main.async {
            guard let rootVC = activeKeyWindowRootViewController() else { return }
            let resolved = topmostViewController(from: rootVC)
            if resolved.hasDismissingChild && remainingRetries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    presentAfterDismissalIfNeeded(
                        forOpeningContentTypes: contentTypes,
                        remainingRetries: remainingRetries - 1,
                        onPick: onPick
                    )
                }
                return
            }

            let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes)
            picker.allowsMultipleSelection = false
            picker.shouldShowFileExtensions = true

            let coordinator = Coordinator(onPick: onPick) {
                activeCoordinator = nil
            }
            activeCoordinator = coordinator
            picker.delegate = coordinator
            picker.presentationController?.delegate = coordinator
            resolved.controller.present(picker, animated: true)
        }
    }

    private static func activeKeyWindowRootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }

        for scene in scenes {
            if let keyWindow = scene.windows.first(where: { $0.isKeyWindow }),
               let root = keyWindow.rootViewController {
                return root
            }
        }
        return scenes.first?.windows.first?.rootViewController
    }

    private static func topmostViewController(
        from root: UIViewController
    ) -> (controller: UIViewController, hasDismissingChild: Bool) {
        var current = root
        while let presented = current.presentedViewController {
            if presented.isBeingDismissed {
                return (current, true)
            }
            current = presented
        }
        return (current, false)
    }

    @MainActor
    private final class Coordinator: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
        private let onPick: (URL) -> Void
        private let onFinish: () -> Void
        private var finished = false

        init(onPick: @escaping (URL) -> Void, onFinish: @escaping () -> Void) {
            self.onPick = onPick
            self.onFinish = onFinish
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !finished else { return }
            finished = true
            onFinish()
            if let url = urls.first {
                onPick(url)
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            completeWithoutPick()
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            completeWithoutPick()
        }

        private func completeWithoutPick() {
            guard !finished else { return }
            finished = true
            onFinish()
        }
    }
}
#endif
