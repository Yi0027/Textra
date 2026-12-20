//
//  TextraApp.swift
//  Textra
//
//  Application entry point wiring AppSettings, VaultManager, WorkspaceState,
//  detached Live Preview window, Settings scene, and macOS menu commands.
//

import SwiftUI
#if os(macOS)
import AppKit

@main
struct TextraApp: App {
    @NSApplicationDelegateAdaptor(TextraAppDelegate.self) private var appDelegate
    @Environment(\.openSettings) private var openSettings
    @State private var settings: AppSettings
    @State private var vaultManager: VaultManager
    @State private var workspace: WorkspaceState

    init() {
        let appSettings = AppSettings()
        let manager = VaultManager()
        let state = WorkspaceState(settings: appSettings, vaultManager: manager)
        TextraWorkspaceBridge.shared.register(state)
        TextraAppCoordinator.shared.configure(workspace: state)
        _settings = State(initialValue: appSettings)
        _vaultManager = State(initialValue: manager)
        _workspace = State(initialValue: state)
    }

    var body: some Scene {
        let _ = TextraAppCoordinator.shared.registerOpenSettings {
            openSettings()
        }

        Settings {
            SettingsView(
                settings: settings,
                vaultManager: vaultManager,
                workspace: workspace,
                onReindex: { workspace.reindexActiveVault() },
                onRebuildSemanticIndex: { workspace.refreshSemanticIndex(forceRebuild: true) },
                onVisibilityRulesChanged: { workspace.applyVisibilityRulesChanged() },
                onShowOnboarding: { workspace.isOnboardingPresented = true },
                onVaultChanged: { workspace.handleVaultSwitch() }
            )
        }
        .commands {
            TextraMenuCommands(
                workspace: workspace,
                quickViewerManager: TextraAppCoordinator.shared.quickViewerManager
            )
        }
    }
}

/// Native macOS menu bar commands and keyboard shortcuts.
private struct TextraMenuCommands: Commands {
    let workspace: WorkspaceState
    let quickViewerManager: QuickViewerWindowManager

    var body: some Commands {
        let activeQV = quickViewerManager.activeQuickViewerState
        let isQVActive = activeQV != nil

        CommandGroup(replacing: .newItem) {
            Button("menu.openFile") {
                quickViewerManager.presentOpenFilePanel(
                    workspace: workspace,
                    onOpenMainWorkspace: {
                        TextraAppCoordinator.shared.openMainWorkspace()
                    }
                )
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])

            Divider()

            Button("vault.newNote") {
                workspace.createAndOpenNote()
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(isQVActive)

            Button("vault.newCanvas") {
                workspace.createAndOpenCanvas()
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("vault.newSketch") {
                workspace.createAndOpenSketch()
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("vault.newKanban") {
                workspace.createAndOpenKanbanBoard()
            }
            .keyboardShortcut("k", modifiers: [.command, .option])
            .disabled(isQVActive)

            Button("menu.quickaddCapture") {
                workspace.isQuickAddPresented = true
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("menu.clipURLToMarkdown") {
                workspace.isWebClipperPresented = true
            }
            .keyboardShortcut("u", modifiers: [.command, .option])
            .disabled(isQVActive)

            Button("nav.dailyNote") {
                workspace.openDailyNote()
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("menu.openThisWeekS") {
                workspace.openPeriodicNote(granularity: .weekly)
            }
            .keyboardShortcut("w", modifiers: [.command, .option])
            .disabled(isQVActive)

            Button("menu.openThisMonthS") {
                workspace.openPeriodicNote(granularity: .monthly)
            }
            .keyboardShortcut("m", modifiers: [.command, .option])
            .disabled(isQVActive)

            Button("menu.insertApplyTemplate") {
                workspace.isTemplaterModalPresented = true
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Divider()

            Button("menu.saveNote") {
                if let activeQV {
                    activeQV.saveImmediately(isManualSave: true)
                } else {
                    workspace.saveActiveTabImmediately()
                }
            }
            .keyboardShortcut("s", modifiers: .command)
        }

        CommandGroup(replacing: .printItem) {
            Button("menu.exportNoteAsPDF") {
                if let activeQV {
                    activeQV.openExportSheet()
                } else {
                    workspace.openExportSheet()
                }
            }
            .keyboardShortcut("e", modifiers: [.command, .option, .shift])

            Button("menu.print") {
                if let activeQV {
                    activeQV.printNow()
                } else {
                    workspace.printActiveNoteNow()
                }
            }
            .keyboardShortcut("p", modifiers: .command)
        }

        CommandMenu("menu.navigate") {
            Button("nav.quickSwitcher") {
                workspace.isQuickSwitcherPresented = true
            }
            .keyboardShortcut("o", modifiers: .command)
            .disabled(isQVActive)

            Button("nav.commandPalette") {
                workspace.isCommandPalettePresented = true
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("menu.globalKnowledgeGraph") {
                workspace.isShowingGlobalGraph.toggle()
            }
            .keyboardShortcut("g", modifiers: .command)
            .disabled(isQVActive)

            Button("menu.tasksDashboard") {
                workspace.centerMode = workspace.centerMode == .tasksDashboard ? .editor : .tasksDashboard
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("menu.basesDatabase") {
                workspace.centerMode = .bases(folder: nil)
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("menu.flashcardsSM2") {
                workspace.centerMode = workspace.centerMode == .flashcards ? .editor : .flashcards
            }
            .keyboardShortcut("j", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("menu.createFlashcardFromSelection") {
                workspace.openCreateFlashcard()
            }
            .keyboardShortcut("f", modifiers: [.command, .option])
            .disabled(isQVActive)

            Button("menu.searchReplaceInVault") {
                workspace.leftSidebarTab = .search
                if !workspace.isLeftSidebarVisible {
                    workspace.toggleLeftSidebar()
                }
                workspace.isReplaceExpanded = true
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("menu.showNestedTagsPane") {
                workspace.leftSidebarTab = .tags
                if !workspace.isLeftSidebarVisible {
                    workspace.toggleLeftSidebar()
                }
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("menu.fileRecoverySnapshots") {
                workspace.isFileRecoveryPresented = true
            }
            .keyboardShortcut("r", modifiers: [.command, .option])
            .disabled(isQVActive)

            Divider()

            Button("nav.back") {
                workspace.goBack()
            }
            .keyboardShortcut("[", modifiers: .command)
            .disabled(isQVActive || !workspace.canGoBack)

            Button("nav.forward") {
                workspace.goForward()
            }
            .keyboardShortcut("]", modifiers: .command)
            .disabled(isQVActive || !workspace.canGoForward)
        }

        CommandMenu("settings.tab.editor") {
            Button("menu.standardLivePreview") {
                if let activeQV {
                    activeQV.setStandardSubMode(.livePreview)
                } else {
                    workspace.setActiveStandardSubMode(.livePreview)
                }
            }
            .keyboardShortcut("1", modifiers: .command)

            Button("menu.standardRawSource") {
                if let activeQV {
                    activeQV.setStandardSubMode(.rawSource)
                } else {
                    workspace.setActiveStandardSubMode(.rawSource)
                }
            }
            .keyboardShortcut("2", modifiers: .command)

            Button("menu.standardReadingView") {
                if let activeQV {
                    activeQV.setStandardSubMode(.reading)
                } else {
                    workspace.setActiveStandardSubMode(.reading)
                }
            }
            .keyboardShortcut("3", modifiers: .command)

            Button("menu.simplifiedModeWYSIWYG") {
                if let activeQV {
                    activeQV.setEditorMode(.simplified)
                } else {
                    workspace.setActiveEditorMode(.simplified)
                }
            }
            .keyboardShortcut("4", modifiers: .command)

            Button("menu.toggleOutlinerMode") {
                if let activeQV {
                    activeQV.toggleOutliner()
                } else if let tabID = workspace.activeTabID {
                    workspace.toggleOutliner(for: tabID)
                }
            }
            .keyboardShortcut("o", modifiers: [.command, .option])

            Button("menu.openTableEditor") {
                if let activeQV {
                    activeQV.openTableEditor()
                } else {
                    workspace.openTableEditorForActiveCursor()
                }
            }
            .keyboardShortcut("t", modifiers: [.command, .option])

            Button("menu.formatLintActiveNote") {
                if let activeQV {
                    activeQV.lintDocument()
                } else {
                    workspace.lintActiveDocument()
                }
            }
            .keyboardShortcut("f", modifiers: [.option, .shift])

            Button("menu.voiceNoteDictate") {
                if let activeQV {
                    activeQV.openVoiceRecorder()
                } else {
                    workspace.openVoiceRecorder()
                }
            }
            .keyboardShortcut("v", modifiers: [.command, .option])
            .disabled(!workspace.settings.isPluginEnabled(.voiceNotes))

            Button("menu.copySyncedBlockEmbed") {
                workspace.copySyncedBlockEmbed()
            }
            .keyboardShortcut("b", modifiers: [.command, .option])
            .disabled(isQVActive)

            Button("menu.toggleExtendedSyntaxExtensions") {
                workspace.settings.syntaxExtensions.isEnabled.toggle()
                workspace.reindexActiveVault()
            }
            .keyboardShortcut("x", modifiers: [.command, .option])

            Button("menu.lockAllEncryptedNotes") {
                activeQV?.lockNote()
                workspace.lockAllEncryptedNotes()
            }
            .keyboardShortcut("l", modifiers: [.command, .option, .shift])

            Divider()

            Button("menu.toggleLiveSplitPreview") {
                if let activeQV {
                    activeQV.toggleSplitPreview()
                } else {
                    workspace.toggleSplitPreview()
                }
            }
            .keyboardShortcut("\\", modifiers: .command)

            Button("menu.openPreviewWindow") {
                TextraAppCoordinator.shared.openDetachedPreviewWindow()
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(isQVActive)

            Divider()

            Button("menu.toggleLeftSidebar") {
                workspace.toggleLeftSidebar()
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            .disabled(isQVActive)

            Button("menu.toggleRightInspector") {
                if let activeQV {
                    activeQV.isRightInspectorVisible.toggle()
                } else {
                    workspace.toggleRightSidebar()
                }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
        }

        CommandGroup(after: .windowArrangement) {
            Button("menu.openWorkspace") {
                TextraAppCoordinator.shared.openMainWorkspace()
            }
        }
    }
}

#elseif os(iOS)
#if canImport(CoreSpotlight)
import CoreSpotlight
#endif

@main
struct TextraApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var settings: AppSettings
    @State private var vaultManager: VaultManager
    @State private var workspace: WorkspaceState
    @State private var externalQuickViewerURL: URL?

    init() {
        let appSettings = AppSettings()
        let manager = VaultManager()
        let state = WorkspaceState(settings: appSettings, vaultManager: manager)
        TextraWorkspaceBridge.shared.register(state)
        _settings = State(initialValue: appSettings)
        _vaultManager = State(initialValue: manager)
        _workspace = State(initialValue: state)
    }

    var body: some Scene {
        WindowGroup {
            IOSWorkspaceShellView(
                workspace: workspace,
                externalQuickViewerURL: $externalQuickViewerURL
            )
            .onOpenURL { url in
                handleIncomingOpenURL(url)
            }
            #if canImport(CoreSpotlight)
            .onContinueUserActivity(CSSearchableItemActionType) { userActivity in
                workspace.handleSpotlightUserActivity(userActivity)
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                workspace.flushAllDirtySaves()
                if workspace.settings.lockEncryptedNotesOnSystemSleep {
                    workspace.lockAllEncryptedNotes()
                }
            case .active:
                workspace.vaultManager.refreshTreeAndIndex(syntax: workspace.settings.syntaxExtensions)
                workspace.watchSyncManager.scheduleSync()
            default:
                break
            }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("vault.newNote") {
                    workspace.createAndOpenNote()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("nav.dailyNote") {
                    workspace.openDailyNote()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            }

            CommandGroup(after: .saveItem) {
                Button("menu.saveNote") {
                    workspace.saveActiveTabImmediately()
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("menu.print") {
                    workspace.printActiveNoteNow()
                }
                .keyboardShortcut("p", modifiers: .command)
            }

            CommandGroup(after: .toolbar) {
                Button("palette.quickSwitcher") {
                    workspace.isQuickSwitcherPresented = true
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("menu.commandPalette") {
                    workspace.isCommandPalettePresented.toggle()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            }
        }
    }

    private func handleIncomingOpenURL(_ url: URL) {
        if url.scheme?.lowercased() == "textra" {
            workspace.handleIncomingURL(url)
        } else if url.isFileURL, QuickViewerSupportedFile.fileKind(for: url) != nil {
            externalQuickViewerURL = url
        }
    }
}
#endif
