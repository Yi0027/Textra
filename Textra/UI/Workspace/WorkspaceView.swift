//
//  WorkspaceView.swift
//  Textra
//
//  Main Obsidian-style workspace shell featuring Left Ribbon, Collapsible Sidebars,
//  Tab Bar, Split Panes, Status Bar, and Detached Preview Window.
//

#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Main workspace view hosted inside the primary window.
public struct WorkspaceView: View {
    @Bindable public var workspace: WorkspaceState
    @Environment(\.colorScheme) private var colorScheme

    @State private var newItemDialogKind: NewItemDialogKind?
    @State private var newItemTargetFolder: String?
    @State private var newItemNameInput = ""

    @State private var renameTargetPath: String?
    @State private var renameInput = ""
    @State private var isConfirmingVaultReplace = false
    @State private var draggingTabID: UUID?
    @State private var collapsedFolderPaths: Set<String> = []
    @State private var leftSidebarWidth: CGFloat = 250
    @State private var rightSidebarWidth: CGFloat = 265
    @State private var leftDragStartWidth: CGFloat?
    @State private var rightDragStartWidth: CGFloat?
    @State private var draggingNodePath: String?
    @State private var dropTargetFolderPath: String?

    private enum NewItemDialogKind {
        case note
        case canvas
        case sketch
        case kanban
        case folder
    }

    public init(workspace: WorkspaceState) {
        self.workspace = workspace
    }

    private var palette: TextraThemePalette {
        TextraThemePalette.palette(
            for: workspace.settings.themePreset,
            accentPreference: workspace.settings.accentColorPreference,
            colorScheme: colorScheme
        )
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    let totalWidth = geo.size.width > 0 ? geo.size.width : 1200
                    let ribbonWidth: CGFloat = 48
                    let minEditorWidth = WorkspaceState.minEditorWidth
                    let dividersWidth: CGFloat = 1
                        + (workspace.isLeftSidebarVisible ? WorkspaceState.panelDividerWidth : 0)
                        + (workspace.isRightSidebarVisible ? WorkspaceState.panelDividerWidth : 0)
                    let contentWidth = max(0, totalWidth - ribbonWidth - 1)
                    let maxSidebarBudget = max(0, totalWidth - ribbonWidth - minEditorWidth - dividersWidth)
                    let desiredLeft = workspace.isLeftSidebarVisible ? leftSidebarWidth : 0
                    let desiredRight = workspace.isRightSidebarVisible ? rightSidebarWidth : 0
                    let desiredTotal = desiredLeft + desiredRight
                    let scaleFactor: CGFloat = (desiredTotal > maxSidebarBudget && desiredTotal > 0)
                        ? (maxSidebarBudget / desiredTotal)
                        : 1.0
                    let effectiveLeftWidth = max(0, floor(desiredLeft * scaleFactor))
                    let effectiveRightWidth = max(0, floor(desiredRight * scaleFactor))
                    let centerWidth = max(
                        0,
                        contentWidth
                            - (workspace.isLeftSidebarVisible ? effectiveLeftWidth + WorkspaceState.panelDividerWidth : 0)
                            - (workspace.isRightSidebarVisible ? effectiveRightWidth + WorkspaceState.panelDividerWidth : 0)
                    )

                    HStack(spacing: 0) {
                        leftRibbon
                            .frame(width: ribbonWidth)
                        Divider()

                        if workspace.isLeftSidebarVisible {
                            leftSidebar
                                .frame(width: effectiveLeftWidth)
                                .clipped()
                                .transition(.move(edge: .leading).combined(with: .opacity))
                            PanelResizeDivider(borderColor: palette.border, accentColor: palette.accent) { translation in
                                let base = leftDragStartWidth ?? leftSidebarWidth
                                if leftDragStartWidth == nil { leftDragStartWidth = leftSidebarWidth }
                                leftSidebarWidth = min(460, max(WorkspaceState.minLeftSidebarWidth, base + translation))
                            } onEnd: {
                                leftDragStartWidth = nil
                            }
                        }

                        mainEditorColumn
                            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()

                        if workspace.isRightSidebarVisible {
                            PanelResizeDivider(borderColor: palette.border, accentColor: palette.accent) { translation in
                                let base = rightDragStartWidth ?? rightSidebarWidth
                                if rightDragStartWidth == nil { rightDragStartWidth = rightSidebarWidth }
                                rightSidebarWidth = min(480, max(WorkspaceState.minRightSidebarWidth, base - translation))
                            } onEnd: {
                                rightDragStartWidth = nil
                            }
                            rightSidebar
                                .frame(width: effectiveRightWidth)
                                .clipped()
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .animation(.snappy(duration: 0.22), value: workspace.isLeftSidebarVisible)
                    .animation(.snappy(duration: 0.22), value: workspace.isRightSidebarVisible)
                    .onAppear {
                        DispatchQueue.main.async {
                            workspace.updateLayoutMetrics(
                                contentWidth: contentWidth,
                                contentHeight: geo.size.height,
                                effectiveCenterWidth: centerWidth
                            )
                        }
                    }
                    .onChange(of: geo.size) { _, _ in
                        DispatchQueue.main.async {
                            workspace.updateLayoutMetrics(
                                contentWidth: contentWidth,
                                contentHeight: geo.size.height,
                                effectiveCenterWidth: centerWidth
                            )
                        }
                    }
                    .onChange(of: workspace.isLeftSidebarVisible) { _, _ in
                        DispatchQueue.main.async {
                            workspace.updateLayoutMetrics(
                                contentWidth: contentWidth,
                                contentHeight: geo.size.height,
                                effectiveCenterWidth: centerWidth
                            )
                        }
                    }
                    .onChange(of: workspace.isRightSidebarVisible) { _, _ in
                        DispatchQueue.main.async {
                            workspace.updateLayoutMetrics(
                                contentWidth: contentWidth,
                                contentHeight: geo.size.height,
                                effectiveCenterWidth: centerWidth
                            )
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                statusBar
            }
            .background(palette.windowBackground)

            if workspace.isQuickSwitcherPresented {
                QuickSwitcherView(workspace: workspace, palette: palette)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }

            if workspace.isCommandPalettePresented {
                CommandPaletteView(workspace: workspace, palette: palette)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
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
                    .padding(.bottom, 34)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.18), value: workspace.statusBannerMessage)
        .animation(.snappy(duration: 0.18), value: workspace.isQuickSwitcherPresented)
        .animation(.snappy(duration: 0.18), value: workspace.isCommandPalettePresented)
        .animation(.snappy(duration: 0.2), value: workspace.centerMode)
        .sheet(isPresented: $workspace.isOnboardingPresented) {
            OnboardingView(
                palette: palette,
                onStartTutorial: {
                    createTutorialVaultPanel()
                },
                onSkip: {
                    workspace.settings.hasCompletedOnboarding = true
                    workspace.isOnboardingPresented = false
                }
            )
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
        .sheet(item: Binding(
            get: { workspace.pendingEncryptNoticePath.map(PathModalTarget.init) },
            set: { if $0 == nil { workspace.pendingEncryptNoticePath = nil } }
        )) { target in
            let title = ((target.relativePath as NSString).lastPathComponent as NSString).deletingPathExtension
            FirstTimeEncryptionNoticeSheetView(
                noteTitle: title,
                palette: palette,
                onOK: {
                    workspace.confirmFirstTimeEncryptionNotice(dontShowAgain: false)
                },
                onOKDontShowAgain: {
                    workspace.confirmFirstTimeEncryptionNotice(dontShowAgain: true)
                },
                onCancel: {
                    workspace.cancelFirstTimeEncryptionNotice()
                }
            )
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
                onCancel: {
                    workspace.encryptSheetTargetPath = nil
                }
            )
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
                onChangePassword: { currentPw, newPw, newHint in
                    try workspace.changeNotePassword(
                        relativePath: target.relativePath,
                        currentPassword: currentPw,
                        newPassword: newPw,
                        newHint: newHint
                    )
                    workspace.changePasswordTargetPath = nil
                },
                onCancel: {
                    workspace.changePasswordTargetPath = nil
                }
            )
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
                onCancel: {
                    workspace.decryptPermanentlyTargetPath = nil
                }
            )
        }
        .sheet(isPresented: $workspace.isExportSheetPresented) {
            ExportPrintSheetView(workspace: workspace, palette: palette)
        }
        .sheet(isPresented: $workspace.isVoiceRecorderPresented) {
            VoiceRecorderSheetView(workspace: workspace, palette: palette)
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
        .sheet(item: Binding(
            get: { workspace.activeMCPApprovalRequest },
            set: { if $0 == nil { workspace.resolveActiveMCPApproval(.deny(reason: "Dismissed by user.")) } }
        )) { request in
            MCPApprovalSheetView(
                request: request,
                palette: palette,
                verifyPassword: { pw in
                    workspace.verifyPasswordForMCPApproval(relativePath: request.targetPath, password: pw)
                },
                onAllow: { pw in
                    workspace.resolveActiveMCPApproval(.allow(password: pw))
                },
                onDeny: {
                    workspace.resolveActiveMCPApproval(.deny(reason: "Denied by user in Textra."))
                }
            )
            .interactiveDismissDisabled(true)
        }
        .alert("workspace.replaceAllInVault", isPresented: $isConfirmingVaultReplace) {
            Button("common.cancel", role: .cancel) {}
            Button("workspace.replaceAll", role: .destructive) {
                workspace.performReplaceInVault()
            }
        } message: {
            Text(L10n.fmt("workspace.thisWillReplaceWith", "\(workspace.searchQuery)", "\(workspace.replaceQuery)"))
        }
        .alert("workspace.replaceComplete", isPresented: Binding(
            get: { workspace.lastReplaceSummaryMessage != nil },
            set: { if !$0 { workspace.lastReplaceSummaryMessage = nil } }
        )) {
            Button("encryption.ok", role: .cancel) { workspace.lastReplaceSummaryMessage = nil }
        } message: {
            Text(workspace.lastReplaceSummaryMessage ?? "")
        }
        .alert("workspace.newItem", isPresented: Binding(
            get: { newItemDialogKind != nil },
            set: { if !$0 { newItemDialogKind = nil } }
        )) {
            TextField("workspace.name", text: $newItemNameInput)
            Button("common.cancel", role: .cancel) { newItemDialogKind = nil }
            Button("common.create") {
                let kind = newItemDialogKind
                let folder = newItemTargetFolder
                let name = newItemNameInput
                newItemDialogKind = nil
                newItemNameInput = ""
                if kind == .note {
                    workspace.createAndOpenNote(named: name, inFolder: folder)
                } else if kind == .canvas {
                    workspace.createAndOpenCanvas(named: name, inFolder: folder)
                } else if kind == .sketch {
                    workspace.createAndOpenSketch(named: name, inFolder: folder)
                } else if kind == .kanban {
                    workspace.createAndOpenKanbanBoard(named: name, inFolder: folder)
                } else if kind == .folder {
                    workspace.createFolder(named: name, inFolder: folder)
                }
            }
        }
        .alert("common.rename", isPresented: Binding(
            get: { renameTargetPath != nil },
            set: { if !$0 { renameTargetPath = nil } }
        )) {
            TextField("workspace.newName", text: $renameInput)
            Button("common.cancel", role: .cancel) { renameTargetPath = nil }
            Button("common.rename") {
                if let oldPath = renameTargetPath {
                    workspace.renameNoteOrFolder(from: oldPath, to: renameInput)
                }
                renameTargetPath = nil
            }
        }
        .alert("workspace.error", isPresented: Binding(
            get: { workspace.lastErrorMessage != nil },
            set: { if !$0 { workspace.lastErrorMessage = nil } }
        )) {
            Button("encryption.ok", role: .cancel) { workspace.lastErrorMessage = nil }
        } message: {
            Text(workspace.lastErrorMessage ?? "")
        }
        .tint(palette.accent)
    }

    // MARK: - Left Ribbon

    private var leftRibbon: some View {
        let cannotOpenLeft = !workspace.isLeftSidebarVisible && !workspace.canFitLeftSidebar

        return VStack(spacing: 8) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ribbonButton(
                        icon: "folder",
                        help: cannotOpenLeft ? "Increase window size to open Sidebar" : "Files",
                        isDisabled: cannotOpenLeft
                    ) {
                        toggleLeftPanel(.explorer)
                    }
                    .foregroundStyle(workspace.isLeftSidebarVisible && workspace.leftSidebarTab == .explorer ? palette.accent : palette.secondaryText)

            ribbonButton(
                icon: "magnifyingglass",
                help: cannotOpenLeft ? "Increase window size to open Sidebar" : "Search Vault",
                isDisabled: cannotOpenLeft
            ) {
                toggleLeftPanel(.search)
            }
            .foregroundStyle(workspace.isLeftSidebarVisible && workspace.leftSidebarTab == .search ? palette.accent : palette.secondaryText)

            ribbonButton(
                icon: "number",
                help: cannotOpenLeft ? "Increase window size to open Sidebar" : "Tags",
                isDisabled: cannotOpenLeft
            ) {
                toggleLeftPanel(.tags)
            }
            .foregroundStyle(workspace.isLeftSidebarVisible && workspace.leftSidebarTab == .tags ? palette.accent : palette.secondaryText)

            if workspace.settings.isPluginEnabled(.calendarPeriodic) {
                ribbonButton(
                    icon: "calendar",
                    help: cannotOpenLeft ? "Increase window size to open Sidebar" : "Calendar & Periodic Notes",
                    isDisabled: cannotOpenLeft
                ) {
                    toggleLeftPanel(.calendar)
                }
                .foregroundStyle(workspace.isLeftSidebarVisible && workspace.leftSidebarTab == .calendar ? palette.accent : palette.secondaryText)
            }

            ribbonButton(
                icon: "bookmark",
                help: cannotOpenLeft ? "Increase window size to open Sidebar" : "Bookmarks",
                isDisabled: cannotOpenLeft
            ) {
                toggleLeftPanel(.bookmarks)
            }
            .foregroundStyle(workspace.isLeftSidebarVisible && workspace.leftSidebarTab == .bookmarks ? palette.accent : palette.secondaryText)

            Divider().frame(width: 22)

            ribbonButton(icon: "point.3.connected.trianglepath.dotted", help: "Global Graph View (Cmd+G)") {
                workspace.isShowingGlobalGraph.toggle()
            }
            .foregroundStyle(workspace.isShowingGlobalGraph ? palette.accent : palette.secondaryText)

            if workspace.settings.isPluginEnabled(.tasks) {
                ribbonButton(icon: "checklist", help: "Tasks Dashboard (Cmd+Shift+T)") {
                    workspace.centerMode = workspace.centerMode == .tasksDashboard ? .editor : .tasksDashboard
                }
                .foregroundStyle(workspace.centerMode == .tasksDashboard ? palette.accent : palette.secondaryText)
            }

            if workspace.settings.isPluginEnabled(.dataviewBases) {
                ribbonButton(icon: "tablecells", help: "Bases Database (Cmd+Shift+B)") {
                    if case .bases = workspace.centerMode {
                        workspace.centerMode = .editor
                    } else {
                        workspace.centerMode = .bases(folder: nil)
                    }
                }
                .foregroundStyle({
                    if case .bases = workspace.centerMode { return palette.accent }
                    return palette.secondaryText
                }())
            }

            if workspace.settings.isPluginEnabled(.templater) {
                ribbonButton(icon: "doc.badge.gearshape", help: "Insert / Apply Template (Cmd+Shift+E)") {
                    workspace.isTemplaterModalPresented = true
                }
            }

            if workspace.settings.isPluginEnabled(.outlinerTablesQuickAdd) {
                ribbonButton(icon: "bolt.circle", help: "QuickAdd Capture (Cmd+Shift+N)") {
                    workspace.isQuickAddPresented = true
                }
            }

            if workspace.settings.isPluginEnabled(.webClipper) {
                ribbonButton(icon: "globe.badge.chevron.backward", help: "Clip URL to Markdown (Option+Cmd+U)") {
                    workspace.isWebClipperPresented = true
                }
            }

            if workspace.settings.isPluginEnabled(.htmlMarkdownConverter) {
                ribbonButton(icon: "arrow.left.arrow.right.square", help: L10n.tr("converter.title")) {
                    workspace.openHTMLConverter()
                }
            }

            if workspace.settings.isPluginEnabled(.drawingFlashcards) {
                ribbonButton(icon: "rectangle.stack.badge.play", help: "Flashcards Review SM-2 (Cmd+Shift+J)") {
                    workspace.centerMode = workspace.centerMode == .flashcards ? .editor : .flashcards
                }
                .foregroundStyle(workspace.centerMode == .flashcards ? palette.accent : palette.secondaryText)
            }

            ribbonButton(icon: "calendar.badge.plus", help: "Open Today's Daily Note") {
                workspace.openDailyNote()
            }
            ribbonButton(icon: "rectangle.and.text.magnifyingglass", help: "Quick Switcher (Cmd+O)") {
                workspace.isQuickSwitcherPresented = true
            }
            ribbonButton(icon: "command", help: "Command Palette (Cmd+P)") {
                workspace.isCommandPalettePresented = true
            }
                    ribbonButton(icon: "clock.arrow.circlepath", help: "File Recovery Snapshots") {
                        workspace.isFileRecoveryPresented = true
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
                .padding(.bottom, 4)
            }

            Divider().frame(width: 22)

            VStack(spacing: 10) {
                ribbonButton(icon: "sparkles", help: "Interactive Tutorial") {
                    workspace.isOnboardingPresented = true
                }
                ribbonButton(icon: "gearshape", help: "Settings") {
                    TextraAppCoordinator.shared.openSettings()
                }
            }
            .padding(.bottom, 10)
        }
        .frame(width: 48)
        .clipped()
        .background(palette.sidebarBackground)
    }

    private func ribbonButton(icon: String, help: String, isDisabled: Bool = false, action: @escaping () -> Void) -> some View {
        Group {
            Button(action: action) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isDisabled)
        }
        .help(help)
    }

    private func toggleLeftPanel(_ tab: LeftSidebarTab) {
        withAnimation(.snappy(duration: 0.22)) {
            if workspace.isLeftSidebarVisible && workspace.leftSidebarTab == tab {
                workspace.isLeftSidebarVisible = false
            } else if workspace.isLeftSidebarVisible || workspace.canFitLeftSidebar {
                workspace.leftSidebarTab = tab
                workspace.isLeftSidebarVisible = true
            }
        }
    }

    // MARK: - Left Sidebar

    private var leftSidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    workspace.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.plain)
                .disabled(!workspace.canGoBack)
                .help("nav.back")

                Button {
                    workspace.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.plain)
                .disabled(!workspace.canGoForward)
                .help("nav.forward")

                Spacer()

                if workspace.vaultManager.activeVault != nil {
                    Button {
                        newItemTargetFolder = nil
                        newItemNameInput = ""
                        newItemDialogKind = .note
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .buttonStyle(.plain)
                    .help("vault.newNote")

                    Button {
                        newItemTargetFolder = nil
                        newItemNameInput = ""
                        newItemDialogKind = .canvas
                    } label: {
                        Image(systemName: "square.on.square.dashed")
                    }
                    .buttonStyle(.plain)
                    .help("vault.newCanvas")

                    Button {
                        newItemTargetFolder = nil
                        newItemNameInput = ""
                        newItemDialogKind = .sketch
                    } label: {
                        Image(systemName: "pencil.and.outline")
                    }
                    .buttonStyle(.plain)
                    .help("vault.newSketch")

                    if workspace.settings.isPluginEnabled(.kanban) {
                        Button {
                            newItemTargetFolder = nil
                            newItemNameInput = ""
                            newItemDialogKind = .kanban
                        } label: {
                            Image(systemName: "rectangle.split.3x1")
                        }
                        .buttonStyle(.plain)
                        .help("vault.newKanban")
                    }

                    Button {
                        newItemTargetFolder = nil
                        newItemNameInput = ""
                        newItemDialogKind = .folder
                    } label: {
                        Image(systemName: "folder.badge.plus")
                    }
                    .buttonStyle(.plain)
                    .help("vault.newFolder")
                }
            }
            .foregroundStyle(palette.secondaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            switch workspace.leftSidebarTab {
            case .explorer:
                explorerSidebarContent
            case .search:
                searchSidebarContent
            case .tags:
                tagsSidebarContent
            case .calendar:
                CalendarSidebarView(workspace: workspace, palette: palette)
            case .bookmarks:
                bookmarksSidebarContent
            }
        }
        .background(palette.sidebarBackground)
    }

    @ViewBuilder
    private var explorerSidebarContent: some View {
        if workspace.vaultManager.activeVault == nil {
            VStack(spacing: 12) {
                Image(systemName: "folder.badge.questionmark")
                    .font(.system(size: 30))
                    .foregroundStyle(palette.accent)
                Text("empty.noVault.title")
                    .font(.headline)
                Text("empty.noVault.subtitle")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
                Button("vault.openExisting") { openExistingVaultPanel() }
                    .buttonStyle(.borderedProminent)
                Button("vault.createStarter") { createStarterVaultPanel() }
                    .buttonStyle(.bordered)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let visibleRows = flattenedVisibleRows(from: workspace.vaultManager.rootNodes)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(visibleRows.enumerated()), id: \.element.id) { index, row in
                        let rowView = VaultTreeRow(
                            node: row.node,
                            depth: row.depth,
                            isExpanded: !collapsedFolderPaths.contains(row.node.relativePath),
                            isAlternateRow: index % 2 == 1,
                            isDropTarget: row.node.kind == .folder && dropTargetFolderPath == row.node.relativePath,
                            activePath: workspace.activeDocument?.relativePath,
                            isEncryptedUnlocked: workspace.encryptionSessions.isUnlocked(row.node.relativePath),
                            palette: palette,
                            settings: workspace.settings,
                            onToggleExpand: {
                                withAnimation(.snappy(duration: 0.18)) {
                                    if collapsedFolderPaths.contains(row.node.relativePath) {
                                        collapsedFolderPaths.remove(row.node.relativePath)
                                    } else {
                                        collapsedFolderPaths.insert(row.node.relativePath)
                                    }
                                }
                            },
                            onSelectNote: {
                                workspace.openNote(relativePath: $0)
                                workspace.centerMode = .editor
                            },
                            onOpenFolderNote: { folderPath in
                                workspace.openOrCreateFolderNote(folderRelativePath: folderPath)
                            },
                            onOpenInSplit: {
                                workspace.openInSplitPane(relativePath: $0)
                                workspace.centerMode = .editor
                            },
                            onOpenAsBase: { folderPath in
                                workspace.centerMode = .bases(folder: folderPath)
                            },
                            onNewNoteInFolder: { folder in
                                newItemTargetFolder = folder
                                newItemNameInput = ""
                                newItemDialogKind = .note
                            },
                            onNewFolderInFolder: { folder in
                                newItemTargetFolder = folder
                                newItemNameInput = ""
                                newItemDialogKind = .folder
                            },
                            onRename: { path, currentName in
                                renameTargetPath = path
                                renameInput = currentName
                            },
                            onToggleBookmark: { path, title in
                                workspace.vaultManager.toggleBookmark(relativePath: path, title: title)
                            },
                            onDelete: { path in
                                workspace.deleteNode(relativePath: path)
                            },
                            onCreateImageOcclusion: { imgPath in
                                workspace.createOrOpenImageOcclusionSketch(forImageRelativePath: imgPath)
                            },
                            onHideInSource: { path in
                                workspace.hideNodeInActiveVault(relativePath: path)
                            },
                            onEncryptNote: { path in
                                workspace.beginEncryptNote(relativePath: path)
                            },
                            onLockNote: { path in
                                workspace.lockNote(relativePath: path)
                            },
                            onChangePassword: { path in
                                workspace.changePasswordTargetPath = path
                            },
                            onDecryptNote: { path in
                                workspace.decryptPermanentlyTargetPath = path
                            },
                            onCopyTextraLink: { path in
                                workspace.copyTextraLink(for: path)
                            }
                        )
                        .onDrag {
                            draggingNodePath = row.node.relativePath
                            return NSItemProvider(object: row.node.relativePath as NSString)
                        }

                        if row.node.kind == .folder {
                            rowView
                                .onDrop(
                                    of: [.text],
                                    delegate: VaultNodeDropDelegate(
                                        targetFolderPath: row.node.relativePath,
                                        draggingNodePath: $draggingNodePath,
                                        dropTargetFolderPath: $dropTargetFolderPath,
                                        collapsedFolderPaths: $collapsedFolderPaths,
                                        workspace: workspace
                                    )
                                )
                        } else {
                            rowView
                        }
                    }

                    // Vault root drop zone at the bottom of Explorer so files can be dragged back to root.
                    Rectangle()
                        .fill(dropTargetFolderPath == "" ? palette.accent.opacity(0.14) : Color.clear)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .overlay {
                            if dropTargetFolderPath == "" {
                                Text("workspace.dropHereToMove")
                                    .font(.caption2)
                                    .foregroundStyle(palette.accent)
                            }
                        }
                        .onDrop(
                            of: [.text],
                            delegate: VaultNodeDropDelegate(
                                targetFolderPath: "",
                                draggingNodePath: $draggingNodePath,
                                dropTargetFolderPath: $dropTargetFolderPath,
                                collapsedFolderPaths: $collapsedFolderPaths,
                                workspace: workspace
                            )
                        )
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 6)
            }
        }
    }

    private var searchSidebarContent: some View {
        VStack(spacing: 8) {
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    TextField("workspace.searchTagPathProp", text: $workspace.searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: workspace.searchQuery) { _, _ in
                            workspace.runSearch()
                        }

                    Button {
                        workspace.searchCaseSensitive.toggle()
                        workspace.runSearch()
                    } label: {
                        Text(verbatim: "Aa")
                            .font(.caption2.monospaced().weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(workspace.searchCaseSensitive ? palette.accent.opacity(0.22) : palette.cardBackground, in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(workspace.searchCaseSensitive ? palette.accent : palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("workspace.caseSensitive")

                    Button {
                        workspace.searchIsRegex.toggle()
                        workspace.runSearch()
                    } label: {
                        Text(verbatim: ".*")
                            .font(.caption2.monospaced().weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(workspace.searchIsRegex ? palette.accent.opacity(0.22) : palette.cardBackground, in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(workspace.searchIsRegex ? palette.accent : palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("workspace.regularExpression")

                    Button {
                        withAnimation(.snappy(duration: 0.16)) {
                            workspace.toggleMediaOCRSearch()
                        }
                    } label: {
                        Image(systemName: "text.viewfinder")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(workspace.searchIncludeMediaOCR ? palette.accent.opacity(0.22) : palette.cardBackground, in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(workspace.searchIncludeMediaOCR ? palette.accent : palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("workspace.searchTextInsideImages")

                    Button {
                        workspace.isReplaceExpanded.toggle()
                    } label: {
                        Image(systemName: workspace.isReplaceExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .help("workspace.toggleFindReplace")
                }

                if workspace.isReplaceExpanded {
                    VStack(spacing: 5) {
                        TextField("workspace.replaceWith", text: $workspace.replaceQuery)
                            .textFieldStyle(.roundedBorder)
                        HStack(spacing: 6) {
                            Button("workspace.inNote") {
                                workspace.performReplaceInActiveNote()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(workspace.searchQuery.isEmpty || workspace.activeDocument == nil)

                            Button("workspace.inVault") {
                                isConfirmingVaultReplace = true
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            .disabled(workspace.searchQuery.isEmpty)

                            Spacer()
                        }
                    }
                }
                if workspace.isIndexingMediaOCR {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text(workspace.mediaOCRProgressText ?? "Indexing Images & PDFs...")
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryText)
                        Spacer()
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(workspace.searchResults) { result in
                        Button {
                            if let assetPath = result.matchedAssetPath,
                               result.relativePath != assetPath,
                               workspace.globalEditorMode == .standard,
                               workspace.globalStandardSubMode != .reading
                            {
                                workspace.globalStandardSubMode = .reading
                            }
                            workspace.centerMode = .editor
                            let targetLine = result.relativePath == result.matchedAssetPath
                                ? result.matchedPageNumber
                                : result.lineNumber
                            workspace.openNote(relativePath: result.relativePath, atLine: targetLine, highlightTarget: true)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    if let assetPath = result.matchedAssetPath {
                                        Image(systemName: VaultAssetResolver.isPDFPath(assetPath) ? "doc.richtext" : "photo")
                                            .font(.caption2)
                                            .foregroundStyle(palette.accent)
                                    }
                                    Text(result.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.primaryText)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if result.matchedAssetPath != nil {
                                        Text(result.relativePath == result.matchedAssetPath ? L10n.tr("workspace.ocr") : L10n.tr("workspace.embedOCR"))
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(palette.accent.opacity(0.16), in: Capsule())
                                            .foregroundStyle(palette.accent)
                                    }
                                }
                                Text(result.snippet)
                                    .font(.caption)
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
                .padding(.horizontal, 10)
            }
        }
        .onAppear { workspace.runSearch() }
    }

    private var tagsSidebarContent: some View {
        let tagTree = workspace.vaultManager.linkIndex.nestedTagTree()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if tagTree.isEmpty {
                    Text("workspace.noTagsFoundIn")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .padding(14)
                } else {
                    ForEach(tagTree) { node in
                        NestedTagRow(node: node, palette: palette) { selectedTag in
                            workspace.filterSearchByTag(selectedTag)
                        }
                    }
                }
            }
            .padding(8)
        }
    }

    private var bookmarksSidebarContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if workspace.vaultManager.bookmarks.isEmpty {
                    Text("workspace.rightClickAnyNote")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .padding(14)
                } else {
                    ForEach(workspace.vaultManager.bookmarks) { item in
                        Button {
                            workspace.openNote(relativePath: item.relativePath)
                        } label: {
                            HStack {
                                Image(systemName: "bookmark.fill")
                                    .foregroundStyle(palette.accent)
                                Text(item.title)
                                    .foregroundStyle(palette.primaryText)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(8)
        }
    }

    // MARK: - Main Editor & Split Container

    private var mainEditorColumn: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()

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
                Group {
                    switch workspace.splitMode {
                    case .none:
                        DualModeEditorView(workspace: workspace, palette: palette)

                    case .linkedPreview:
                        if workspace.canUseSplitPreviewForActiveDocument && workspace.canFitSplitPreview {
                            SplitLayoutView(orientation: workspace.splitOrientation) {
                                DualModeEditorView(workspace: workspace, palette: palette)
                            } secondary: {
                                linkedPreviewSplitPane
                            }
                        } else {
                            DualModeEditorView(workspace: workspace, palette: palette)
                        }

                    case .secondaryNote:
                        SplitLayoutView(orientation: workspace.splitOrientation) {
                            DualModeEditorView(workspace: workspace, palette: palette)
                        } secondary: {
                            secondaryNoteSplitPane
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(workspace.openTabs) { tab in
                        let isActive = tab.id == workspace.activeTabID
                        let isTabLocked = workspace.isNoteLocked(document: tab.document)
                        HStack(spacing: 6) {
                            if tab.document.isEncrypted {
                                Image(systemName: isTabLocked ? "lock.fill" : "lock.open.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(isTabLocked ? Color.orange : Color.green)
                            }
                            Text(tab.document.title)
                                .font(.caption.weight(isActive ? .semibold : .regular))
                                .foregroundStyle(isActive ? palette.primaryText : palette.secondaryText)
                                .lineLimit(1)
                            if tab.document.isDirty {
                                Circle().fill(palette.accent).frame(width: 5, height: 5)
                            }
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
                        .background {
                            if !isActive {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(palette.cardBackground.opacity(0.6))
                            }
                        }
                        .modifier(ActiveTabGlassModifier(
                            isActive: isActive,
                            settings: workspace.settings,
                            accent: palette.accent
                        ))
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                        .onTapGesture {
                            workspace.activeTabID = tab.id
                            workspace.centerMode = .editor
                        }
                        .onDrag {
                            draggingTabID = tab.id
                            return NSItemProvider(object: tab.id.uuidString as NSString)
                        }
                        .onDrop(
                            of: [.text],
                            delegate: TabReorderDropDelegate(
                                targetTabID: tab.id,
                                draggingTabID: $draggingTabID,
                                workspace: workspace
                            )
                        )
                    }
                }
                .padding(.horizontal, 12)
            }
            .mask(horizontalEdgeFadeMask(fadeWidth: 16))

            Spacer()

            Button {
                workspace.createAndOpenNote()
            } label: {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(palette.secondaryText)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .help("vault.newNote")

            let cannotOpenRight = !workspace.isRightSidebarVisible && !workspace.canFitRightSidebar
            Group {
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        workspace.toggleRightSidebar()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .foregroundStyle(palette.secondaryText)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .disabled(cannotOpenRight)
            }
            .help(cannotOpenRight ? "Increase window size to open Inspector" : "Toggle Inspector Sidebar (⇧⌘R)")
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .background(palette.sidebarBackground)
    }

    @ViewBuilder
    private var linkedPreviewSplitPane: some View {
        VStack(spacing: 0) {
            HStack {
                Label("workspace.liveReadingPreview", systemImage: "eye")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                let cannotSwitchToHorizontal = workspace.splitOrientation == .vertical && workspace.effectiveCenterWidth < 680
                Group {
                    Button {
                        workspace.splitOrientation = workspace.splitOrientation == .horizontal ? .vertical : .horizontal
                    } label: {
                        Image(systemName: workspace.splitOrientation == .horizontal ? "rectangle.split.1x2" : "rectangle.split.2x1")
                    }
                    .buttonStyle(.plain)
                    .disabled(cannotSwitchToHorizontal)
                }
                .help(cannotSwitchToHorizontal ? "Increase window size for side-by-side preview" : "Switch Split Direction")

                Button {
                    workspace.splitMode = .none
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.sidebarBackground.opacity(0.65))

            Divider()

            if let doc = workspace.activeDocument {
                if workspace.isNoteLocked(document: doc) {
                    LockedNoteView(
                        relativePath: doc.relativePath,
                        title: doc.title,
                        hint: NoteEncryptionEngine.extractHint(from: doc.rawText),
                        palette: palette,
                        settings: workspace.settings,
                        onUnlock: { pw in
                            try workspace.unlockNote(relativePath: doc.relativePath, password: pw)
                        }
                    )
                } else {
                    ReadingView(
                        rawMarkdown: doc.rawText,
                        syntax: workspace.settings.syntaxExtensions,
                        palette: palette,
                        fontSize: workspace.settings.editorFontSize,
                        vaultRootURL: workspace.vaultManager.activeVaultURL,
                        currentNoteRelativePath: doc.relativePath,
                        allVaultFilePaths: workspace.vaultManager.allRelativeFilePaths(),
                        resolveWikilink: { workspace.vaultManager.linkIndex.resolveWikilink($0) },
                        scrollToLine: workspace.activeTab?.scrollTargetLine,
                        pluginContext: workspace.makeReadingPluginContext(),
                        styleOptions: ReadingStyleOptions(settings: workspace.settings),
                        onOpenWikilink: { workspace.openWikilink($0) },
                        onToggleTaskLine: { workspace.toggleTaskCheckbox(atLine: $0) }
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var secondaryNoteSplitPane: some View {
        VStack(spacing: 0) {
            HStack {
                Text(workspace.secondaryNoteDocument?.title ?? "Split Note")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button {
                    workspace.splitMode = .none
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.sidebarBackground.opacity(0.65))

            Divider()

            if let sec = workspace.secondaryNoteDocument {
                if workspace.isNoteLocked(document: sec) {
                    LockedNoteView(
                        relativePath: sec.relativePath,
                        title: sec.title,
                        hint: NoteEncryptionEngine.extractHint(from: sec.rawText),
                        palette: palette,
                        settings: workspace.settings,
                        onUnlock: { pw in
                            try workspace.unlockNote(relativePath: sec.relativePath, password: pw)
                        }
                    )
                } else {
                    StandardMarkdownTextView(
                        text: Binding(
                            get: { workspace.secondaryNoteDocument?.rawText ?? sec.rawText },
                            set: { workspace.updateSecondaryNoteText($0) }
                        ),
                        subMode: .livePreview,
                        syntax: workspace.settings.syntaxExtensions,
                        palette: palette,
                        fontSize: workspace.settings.editorFontSize,
                        lineSpacing: workspace.settings.editorLineSpacing,
                        showLineNumbersInRawMode: workspace.settings.showLineNumbersInRawMode,
                        scrollToLine: nil,
                        noteTitlesForAutocomplete: workspace.vaultManager.linkIndex.entriesByPath.values.map(\.title),
                        onOpenWikilink: { workspace.openWikilink($0) }
                    )
                }
            }
        }
    }

    // MARK: - Right Inspector Sidebar

    private var rightSidebar: some View {
        let isMarkdownActive = workspace.activeDocument?.fileKind == .markdown
        let isSemanticEnabled = workspace.settings.isPluginEnabled(.semanticSearch)
        let effectiveTab: RightSidebarTab = {
            if !isMarkdownActive && (workspace.rightSidebarTab == .outline || workspace.rightSidebarTab == .properties || workspace.rightSidebarTab == .related) {
                return .backlinks
            }
            if workspace.rightSidebarTab == .related && !isSemanticEnabled {
                return .backlinks
            }
            return workspace.rightSidebarTab
        }()

        let inspectorSegments: [TextraSegmentedControl<RightSidebarTab, Image>.Segment] = {
            var items: [TextraSegmentedControl<RightSidebarTab, Image>.Segment] = []
            if isMarkdownActive {
                items.append(.init(.outline, help: "sidebar.outline") {
                    Image(systemName: "list.bullet.indent")
                })
            }
            items.append(.init(.backlinks, help: "sidebar.backlinks") {
                Image(systemName: "arrow.uturn.backward.circle")
            })
            items.append(.init(.outgoingLinks, help: "sidebar.outgoing") {
                Image(systemName: "arrow.up.right.circle")
            })
            if isMarkdownActive && isSemanticEnabled {
                items.append(.init(.related, help: "Related by Meaning (On-device RAG)") {
                    Image(systemName: "brain.head.profile")
                })
            }
            items.append(.init(.localGraph, help: "sidebar.localGraph") {
                Image(systemName: "point.3.connected.trianglepath.dotted")
            })
            if isMarkdownActive {
                items.append(.init(.properties, help: "sidebar.properties") {
                    Image(systemName: "slider.horizontal.3")
                })
            }
            return items
        }()

        return VStack(spacing: 0) {
            TextraSegmentedControl(
                selection: Binding(
                    get: { effectiveTab },
                    set: { workspace.rightSidebarTab = $0 }
                ),
                segments: inspectorSegments,
                palette: palette,
                settings: workspace.settings,
                equalWidth: true
            )
            .padding(8)

            Divider()

            ScrollView {
                switch effectiveTab {
                case .outline:
                    outlineInspector
                case .backlinks:
                    backlinksInspector
                case .outgoingLinks:
                    outgoingLinksInspector
                case .related:
                    relatedNotesInspector
                case .localGraph:
                    LocalGraphInspectorView(workspace: workspace, palette: palette)
                case .properties:
                    propertiesInspector
                }
            }
        }
        .background(palette.sidebarBackground)
        .onChange(of: workspace.activeDocument?.fileKind) { _, newKind in
            if let newKind, newKind != .markdown,
               workspace.rightSidebarTab == .outline || workspace.rightSidebarTab == .properties || workspace.rightSidebarTab == .related {
                workspace.rightSidebarTab = .backlinks
            }
        }
    }

    @ViewBuilder
    private var outlineInspector: some View {
        if let path = workspace.activeDocument?.relativePath {
            let headings = workspace.vaultManager.linkIndex.outline(for: path)
            VStack(alignment: .leading, spacing: 4) {
                Text("sidebar.outline")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                    .padding(.bottom, 4)

                if headings.isEmpty {
                    Text("workspace.noHeadingsInThis")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                } else {
                    ForEach(headings) { item in
                        Button {
                            workspace.jumpToLine(item.lineNumber)
                        } label: {
                            Text(item.title)
                                .font(.caption)
                                .foregroundStyle(palette.primaryText)
                                .padding(.leading, CGFloat((item.level - 1) * 10))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(12)
        }
    }

    @ViewBuilder
    private var backlinksInspector: some View {
        if let doc = workspace.activeDocument {
            let matches = workspace.vaultManager.linkIndex.backlinks(for: doc.relativePath)
            let linked = matches.filter { !$0.isUnlinkedMention }
            let unlinked = matches.filter { $0.isUnlinkedMention }

            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.fmt("workspace.linkedMentions", "\(linked.count)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)

                ForEach(linked) { match in
                    Button {
                        workspace.openNote(relativePath: match.sourceRelativePath, atLine: match.lineNumber, highlightTarget: true)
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
                        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }

                Divider()

                Text(L10n.fmt("workspace.unlinkedMentions", "\(unlinked.count)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)

                ForEach(unlinked) { match in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(match.sourceTitle)
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Button("canvas.link") {
                                workspace.convertUnlinkedMention(match, targetTitle: doc.title)
                            }
                            .font(.caption2)
                            .buttonStyle(.bordered)
                        }
                        Text(match.snippet)
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(2)
                    }
                    .padding(8)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 7))
                }
            }
            .padding(12)
        }
    }

    @ViewBuilder
    private var relatedNotesInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("workspace.relatedByMeaning", systemImage: "brain.head.profile")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                if workspace.isIndexingSemanticEmbeddings {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Button {
                        workspace.refreshSemanticIndex(forceRebuild: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .help("settings.rebuildSemanticIndex")
                }
            }

            if workspace.relatedMatches.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(workspace.isIndexingSemanticEmbeddings
                         ? "Computing on-device semantic embeddings…"
                         : "No conceptual matches above the current similarity threshold yet.")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                    if !workspace.isIndexingSemanticEmbeddings {
                        Text("workspace.tipCheckSettingsPlugins")
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryText.opacity(0.85))
                    }
                }
                .padding(.vertical, 6)
            } else {
                ForEach(workspace.relatedMatches) { match in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .center, spacing: 6) {
                            Button {
                                workspace.openNote(relativePath: match.relativePath)
                            } label: {
                                Text(match.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.primaryText)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Text(verbatim: "\(Int((match.score * 100).rounded()))%")
                                .font(.caption2.monospacedDigit().weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.accent.opacity(0.16), in: Capsule())
                                .foregroundStyle(palette.accent)
                        }

                        HStack(spacing: 6) {
                            Text(match.matchKind)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                            if match.isAlreadyLinked {
                                Text("workspace.linked")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.green)
                            }
                            Spacer()
                            if !match.isAlreadyLinked {
                                Button("workspace.link") {
                                    workspace.insertWikilinkToActiveNote(targetTitle: match.title)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }

                        if !match.sharedKeywords.isEmpty {
                            HStack(spacing: 4) {
                                ForEach(match.sharedKeywords, id: \.self) { kw in
                                    Text(kw)
                                        .font(.system(size: 10))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(palette.sidebarBackground, in: Capsule())
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                        }
                    }
                    .padding(8)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(12)
        .onAppear {
            if workspace.relatedMatches.isEmpty && !workspace.isIndexingSemanticEmbeddings {
                workspace.refreshSemanticIndex()
            }
        }
    }

    @ViewBuilder
    private var outgoingLinksInspector: some View {
        if let doc = workspace.activeDocument {
            let links = workspace.vaultManager.linkIndex.outgoingLinks(for: doc.relativePath)
            VStack(alignment: .leading, spacing: 6) {
                Text("sidebar.outgoing")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)

                if links.isEmpty {
                    Text("workspace.noOutgoingLinks")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                } else {
                    ForEach(links) { ref in
                        Button {
                            workspace.openWikilink(ref)
                        } label: {
                            HStack {
                                Image(systemName: ref.isEmbed ? "photo" : "link")
                                    .foregroundStyle(palette.accent)
                                Text(ref.displayText)
                                    .font(.caption)
                                Spacer()
                            }
                            .padding(6)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(12)
        }
    }

    @ViewBuilder
    private var propertiesInspector: some View {
        if let doc = workspace.activeDocument {
            PropertiesEditorView(
                properties: workspace.vaultManager.linkIndex.frontmatter(for: doc.relativePath),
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

    // MARK: - Status Bar

    private var statusBar: some View {
        let text = workspace.activeDocument?.rawText ?? ""
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        let chars = text.count
        let backlinksCount = workspace.activeDocument.map {
            workspace.vaultManager.linkIndex.backlinks(for: $0.relativePath).filter { !$0.isUnlinkedMention }.count
        } ?? 0

        return HStack(spacing: 12) {
            statusBarVaultStrip

            Spacer(minLength: 10)

            if workspace.activeTab != nil {
                Text(workspace.globalEditorMode == .simplified ? "Simplified WYSIWYG" : "Standard · \(workspace.globalStandardSubMode.rawValue)")
                    .font(.caption2)
                    .foregroundStyle(palette.accent)
                    .fixedSize()
            }

            Text(L10n.fmt("workspace.backlinks", "\(backlinksCount)"))
                .font(.caption2)
                .foregroundStyle(palette.secondaryText)
                .fixedSize()

            Text(L10n.fmt("workspace.wordsChars", "\(words)", "\(chars)"))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(palette.secondaryText)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .frame(minWidth: 0, maxWidth: .infinity)
        .clipped()
        .background(palette.sidebarBackground)
    }

    private var statusBarVaultStrip: some View {
        HStack(spacing: 6) {
            Image(systemName: "externaldrive.connected.to.line.below")
                .font(.caption2)
                .foregroundStyle(palette.secondaryText)

            if workspace.vaultManager.savedVaults.isEmpty {
                Button("workspace.noVault") {
                    openExistingVaultPanel()
                }
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(palette.secondaryText)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(workspace.vaultManager.savedVaults) { vault in
                            statusBarVaultPill(vault)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1)
                }
                .mask(horizontalEdgeFadeMask(fadeWidth: 12))
            }

            Button {
                openExistingVaultPanel()
            } label: {
                Image(systemName: "plus")
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
            }
            .buttonStyle(.plain)
            .help("settings.addAnotherSource")
        }
    }

    private func statusBarVaultPill(_ vault: VaultDescriptor) -> some View {
        let isActive = workspace.vaultManager.activeVault?.id == vault.id
        let textColor: Color = isActive ? palette.accent : palette.secondaryText

        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                workspace.switchToVault(vault)
            }
        } label: {
            let label = Text(vault.name)
                .font(.caption2.weight(isActive ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .foregroundStyle(textColor)

            if isActive {
                label
                    .textraCapsuleSurface(
                        settings: workspace.settings,
                        tint: palette.accent.opacity(0.22),
                        interactive: true
                    )
                    .overlay(Capsule().stroke(palette.accent.opacity(0.45), lineWidth: 1))
            } else {
                label
                    .background(palette.cardBackground.opacity(0.65), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .help(vault.rootPath)
    }

    private func horizontalEdgeFadeMask(fadeWidth: CGFloat = 16) -> some View {
        HStack(spacing: 0) {
            LinearGradient(
                colors: [.clear, .black],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: fadeWidth)

            Color.black

            LinearGradient(
                colors: [.black, .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: fadeWidth)
        }
    }

    private func flattenedVisibleRows(from nodes: [VaultNode], depth: Int = 0) -> [VisibleVaultRow] {
        var result: [VisibleVaultRow] = []
        for node in nodes {
            result.append(VisibleVaultRow(node: node, depth: depth))
            if node.kind == .folder,
               !collapsedFolderPaths.contains(node.relativePath),
               let children = node.children
            {
                result.append(contentsOf: flattenedVisibleRows(from: children, depth: depth + 1))
            }
        }
        return result
    }

    // MARK: - macOS Vault Folder Panels

    public func openExistingVaultPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose an Obsidian-compatible folder to open as a Textra Vault."
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try workspace.vaultManager.openVault(at: url, syntax: workspace.settings.syntaxExtensions)
                workspace.handleVaultSwitch()
            } catch {
                workspace.lastErrorMessage = error.localizedDescription
            }
        }
    }

    @discardableResult
    public func createTutorialVaultPanel() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Create Tutorial"
        panel.message = "Choose where to save the Textra Tutorial project."
        guard panel.runModal() == .OK, let url = panel.url else {
            return false
        }
        do {
            try workspace.vaultManager.createTutorialVault(at: url, syntax: workspace.settings.syntaxExtensions)
            workspace.handleVaultSwitch()
            workspace.settings.hasCompletedOnboarding = true
            workspace.isOnboardingPresented = false
            workspace.lastErrorMessage = nil
            return true
        } catch {
            workspace.lastErrorMessage = error.localizedDescription
            return false
        }
    }

    public func createStarterVaultPanel() {
        _ = createTutorialVaultPanel()
    }
}

// MARK: - Helper Subviews

private struct PanelResizeDivider: View {
    let borderColor: Color
    let accentColor: Color
    let onDrag: (CGFloat) -> Void
    let onEnd: () -> Void

    @State private var isHovering = false

    var body: some View {
        Rectangle()
            .fill(isHovering ? accentColor.opacity(0.75) : borderColor)
            .frame(width: isHovering ? 2 : 1)
            .frame(maxHeight: .infinity)
            .overlay {
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        isHovering = hovering
                        if hovering {
                            NSCursor.resizeLeftRight.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                onDrag(value.translation.width)
                            }
                            .onEnded { _ in
                                onEnd()
                            }
                    )
            }
            .zIndex(10)
    }
}

private struct SplitLayoutView<Primary: View, Secondary: View>: View {
    let orientation: SplitOrientation
    @ViewBuilder let primary: Primary
    @ViewBuilder let secondary: Secondary

    var body: some View {
        if orientation == .horizontal {
            HSplitView {
                primary.frame(minWidth: 280)
                secondary.frame(minWidth: 260)
            }
        } else {
            VSplitView {
                primary.frame(minHeight: 200)
                secondary.frame(minHeight: 180)
            }
        }
    }
}

private struct TabReorderDropDelegate: DropDelegate {
    let targetTabID: UUID
    @Binding var draggingTabID: UUID?
    let workspace: WorkspaceState

    func dropEntered(info: DropInfo) {
        guard let draggedID = draggingTabID, draggedID != targetTabID else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            workspace.moveTab(fromID: draggedID, toID: targetTabID)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingTabID = nil
        return true
    }
}

private struct VaultNodeDropDelegate: DropDelegate {
    let targetFolderPath: String
    @Binding var draggingNodePath: String?
    @Binding var dropTargetFolderPath: String?
    @Binding var collapsedFolderPaths: Set<String>
    let workspace: WorkspaceState

    private func canAccept(_ dragged: String) -> Bool {
        if dragged == targetFolderPath { return false }
        if !targetFolderPath.isEmpty && targetFolderPath.hasPrefix(dragged + "/") { return false }
        let currentParent = (dragged as NSString).deletingLastPathComponent
        if currentParent == targetFolderPath { return false }
        return true
    }

    func validateDrop(info: DropInfo) -> Bool {
        guard let dragged = draggingNodePath else { return true }
        return canAccept(dragged)
    }

    func dropEntered(info: DropInfo) {
        if let dragged = draggingNodePath, !canAccept(dragged) { return }
        dropTargetFolderPath = targetFolderPath
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if let dragged = draggingNodePath, !canAccept(dragged) {
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTargetFolderPath == targetFolderPath {
            dropTargetFolderPath = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        let dest = targetFolderPath.isEmpty ? nil : targetFolderPath
        defer {
            draggingNodePath = nil
            dropTargetFolderPath = nil
        }

        if let dragged = draggingNodePath {
            guard canAccept(dragged) else { return false }
            withAnimation(.snappy(duration: 0.2)) {
                if let dest { collapsedFolderPaths.remove(dest) }
                workspace.moveNode(from: dragged, toFolder: dest)
            }
            return true
        }

        if let provider = info.itemProviders(for: [.text]).first {
            provider.loadObject(ofClass: NSString.self) { item, _ in
                guard let path = item as? String else { return }
                DispatchQueue.main.async {
                    guard canAccept(path) else { return }
                    withAnimation(.snappy(duration: 0.2)) {
                        if let dest { collapsedFolderPaths.remove(dest) }
                        workspace.moveNode(from: path, toFolder: dest)
                    }
                }
            }
            return true
        }
        return false
    }
}

private struct VisibleVaultRow: Identifiable {
    let node: VaultNode
    let depth: Int

    var id: String { node.relativePath }
}

private struct VaultTreeRow: View {
    let node: VaultNode
    let depth: Int
    let isExpanded: Bool
    let isAlternateRow: Bool
    let isDropTarget: Bool
    let activePath: String?
    let isEncryptedUnlocked: Bool
    let palette: TextraThemePalette
    let settings: AppSettings
    let onToggleExpand: () -> Void
    let onSelectNote: (String) -> Void
    let onOpenFolderNote: (String) -> Void
    let onOpenInSplit: (String) -> Void
    let onOpenAsBase: (String) -> Void
    let onNewNoteInFolder: (String) -> Void
    let onNewFolderInFolder: (String) -> Void
    let onRename: (String, String) -> Void
    let onToggleBookmark: (String, String) -> Void
    let onDelete: (String) -> Void
    let onCreateImageOcclusion: (String) -> Void
    let onHideInSource: (String) -> Void
    let onEncryptNote: (String) -> Void
    let onLockNote: (String) -> Void
    let onChangePassword: (String) -> Void
    let onDecryptNote: (String) -> Void
    let onCopyTextraLink: (String) -> Void

    var body: some View {
        let customIcon = settings.isPluginEnabled(.omnisearchIconizeThemes)
            ? settings.customIcon(forRelativePath: node.relativePath)
            : nil
        let verticalPad: CGFloat = settings.compactSidebar ? 3 : 5
        let indentWidth = CGFloat(depth) * 14

        if node.kind == .folder {
            HStack(spacing: 4) {
                Button(action: onToggleExpand) {
                    HStack(spacing: 6) {
                        Color.clear
                            .frame(width: indentWidth, height: 1)
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                            .frame(width: 12)
                        nodeIconView(customIcon: customIcon, fallbackSystemName: "folder", isSelected: false)
                        Text(node.name)
                            .font(.subheadline)
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if settings.enableFolderNotes && settings.isPluginEnabled(.omnisearchIconizeThemes) {
                    Button {
                        onOpenFolderNote(node.relativePath)
                    } label: {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.fmt("workspace.openOrCreateFolder", "\(node.name)"))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, verticalPad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isDropTarget
                    ? palette.accent.opacity(0.22)
                    : (isAlternateRow ? palette.alternatingRowBackground : Color.clear),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isDropTarget ? palette.accent : Color.clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
            .contextMenu {
                if settings.enableFolderNotes {
                    Button("workspace.openCreateFolderNote") { onOpenFolderNote(node.relativePath) }
                }
                Button("workspace.openAsDatabaseBase") { onOpenAsBase(node.relativePath) }
                iconizeMenu(for: node.relativePath)
                Divider()
                Button("workspace.newNoteInside") { onNewNoteInFolder(node.relativePath) }
                Button("workspace.newSubfolder") { onNewFolderInFolder(node.relativePath) }
                Divider()
                Button {
                    onHideInSource(node.relativePath)
                } label: {
                    Label("workspace.hideInThisSource", systemImage: "eye.slash")
                }
                Button("common.rename") { onRename(node.relativePath, node.name) }
                Button("common.delete", role: .destructive) { onDelete(node.relativePath) }
            }
        } else {
            let isSelected = activePath == node.relativePath
            Button {
                if node.kind == .markdown || node.kind == .canvas || node.kind == .sketch || node.kind == .image || node.kind == .pdf || node.kind == .audio {
                    onSelectNote(node.relativePath)
                }
            } label: {
                HStack(spacing: 6) {
                    Color.clear
                        .frame(width: indentWidth + 12, height: 1)
                    nodeIconView(customIcon: customIcon, fallbackSystemName: iconForKind(node.kind), isSelected: isSelected)
                    Text(node.displayName)
                        .font(.subheadline)
                        .foregroundStyle(isSelected ? palette.accent : palette.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if node.isEncrypted {
                        Image(systemName: isEncryptedUnlocked ? "lock.open.fill" : "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(isEncryptedUnlocked ? Color.green : Color.orange)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, verticalPad)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    isSelected
                        ? palette.accent.opacity(0.18)
                        : (isAlternateRow ? palette.alternatingRowBackground : Color.clear),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                if node.kind == .markdown {
                    Button("workspace.openInSplitPane") { onOpenInSplit(node.relativePath) }
                    Button("workspace.toggleBookmark") { onToggleBookmark(node.relativePath, node.displayName) }
                    Button {
                        onCopyTextraLink(node.relativePath)
                    } label: {
                        Label("workspace.copyTextraLinkTextra", systemImage: "link")
                    }
                    Divider()
                    if node.isEncrypted {
                        if isEncryptedUnlocked {
                            Button {
                                onLockNote(node.relativePath)
                            } label: {
                                Label("editor.lockNow", systemImage: "lock.fill")
                            }
                        }
                        Button {
                            onChangePassword(node.relativePath)
                        } label: {
                            Label("editor.changePassword", systemImage: "key")
                        }
                        Button(role: .destructive) {
                            onDecryptNote(node.relativePath)
                        } label: {
                            Label("editor.removeEncryption", systemImage: "lock.open")
                        }
                    } else {
                        Button {
                            onEncryptNote(node.relativePath)
                        } label: {
                            Label("workspace.lockWithPassword", systemImage: "lock")
                        }
                    }
                    Divider()
                } else if node.kind == .image {
                    Button("media.createImageOcclusion") { onCreateImageOcclusion(node.relativePath) }
                    Divider()
                }
                iconizeMenu(for: node.relativePath)
                Button("common.rename") { onRename(node.relativePath, node.displayName) }
                Button("audio.revealInFinder") {
                    NSWorkspace.shared.activateFileViewerSelecting([node.url])
                }
                Divider()
                Button {
                    onHideInSource(node.relativePath)
                } label: {
                    Label("workspace.hideInThisSource", systemImage: "eye.slash")
                }
                Button("common.delete", role: .destructive) { onDelete(node.relativePath) }
            }
        }
    }

    @ViewBuilder
    private func nodeIconView(customIcon: String?, fallbackSystemName: String, isSelected: Bool) -> some View {
        if let customIcon, !customIcon.isEmpty {
            if !customIcon.contains(".") && customIcon.count <= 3 {
                Text(customIcon)
                    .font(.caption)
            } else {
                Image(systemName: customIcon)
                    .font(.caption)
                    .foregroundStyle(isSelected ? palette.accent : palette.secondaryText)
            }
        } else {
            Image(systemName: fallbackSystemName)
                .font(.caption)
                .foregroundStyle(isSelected ? palette.accent : palette.secondaryText)
        }
    }

    @ViewBuilder
    private func iconizeMenu(for relativePath: String) -> some View {
        if settings.isPluginEnabled(.omnisearchIconizeThemes) {
            Menu("workspace.setCustomIconIconize") {
                ForEach(["⭐️", "📌", "🚀", "📚", "🧠", "✅", "🔥", "🧪", "💡"], id: \.self) { emoji in
                    Button(emoji) {
                        settings.setCustomIcon(emoji, forRelativePath: relativePath)
                    }
                }
                Divider()
                ForEach([
                    ("Kanban", "rectangle.split.3x1"),
                    ("Book", "book.closed"),
                    ("Calendar", "calendar"),
                    ("Folder Star", "folder.badge.gearshape"),
                    ("Checklist", "checklist"),
                ], id: \.1) { title, symbol in
                    Button {
                        settings.setCustomIcon(symbol, forRelativePath: relativePath)
                    } label: {
                        Label(title, systemImage: symbol)
                    }
                }
                Divider()
                Button("workspace.clearCustomIcon") {
                    settings.setCustomIcon(nil, forRelativePath: relativePath)
                }
            }
        }
    }

    private func iconForKind(_ kind: VaultFileKind) -> String {
        switch kind {
        case .folder: return "folder"
        case .markdown: return "doc.text"
        case .canvas: return "square.on.square.dashed"
        case .sketch: return "pencil.and.outline"
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        case .audio: return "waveform"
        case .other: return "doc"
        }
    }
}

private struct NestedTagRow: View {
    let node: TagTreeNode
    let palette: TextraThemePalette
    let onSelectTag: (String) -> Void
    @State private var isExpanded = true

    var body: some View {
        if node.children.isEmpty {
            tagRowButton
        } else {
            DisclosureGroup(isExpanded: $isExpanded) {
                ForEach(node.children) { child in
                    NestedTagRow(node: child, palette: palette, onSelectTag: onSelectTag)
                }
            } label: {
                tagRowButton
            }
        }
    }

    private var tagRowButton: some View {
        Button {
            onSelectTag(node.fullPath)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "number")
                    .font(.caption2)
                    .foregroundStyle(palette.accent)
                Text(node.name)
                    .font(.subheadline)
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text(verbatim: "\(node.noteCount)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(palette.cardBackground, in: Capsule())
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Separate macOS window supporting Reading, Live Preview, Raw Source, and Simplified modes for the active or pinned note.
public struct DetachedPreviewWindowView: View {
    @Bindable public var workspace: WorkspaceState
    @Environment(\.colorScheme) private var colorScheme

    public init(workspace: WorkspaceState) {
        self.workspace = workspace
    }

    private var palette: TextraThemePalette {
        TextraThemePalette.palette(
            for: workspace.settings.themePreset,
            accentPreference: workspace.settings.accentColorPreference,
            colorScheme: colorScheme
        )
    }

    public var body: some View {
        let textBinding = Binding<String>(
            get: { workspace.detachedPreviewMarkdown },
            set: { workspace.updateDetachedPreviewText($0) }
        )
        let titles = workspace.vaultManager.linkIndex.entriesByPath.values.map(\.title).sorted()
        let detachedKind: VaultFileKind = {
            if let rel = workspace.detachedPreviewRelativePath {
                return VaultFileKind.classify(url: URL(fileURLWithPath: rel), isDirectory: false)
            }
            return workspace.activeDocument?.fileKind ?? .markdown
        }()

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "macwindow.on.rectangle")
                    .foregroundStyle(palette.accent)
                Text(workspace.detachedPreviewTitle)
                    .font(.headline)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)

                Spacer()

                if detachedKind == .markdown {
                    TextraSegmentedControl(
                        selection: $workspace.detachedEditorMode,
                        segments: [
                            .init(.standard) { Text("editor.mode.standard") },
                            .init(.simplified) { Text("editor.mode.simplified") }
                        ],
                        palette: palette,
                        settings: workspace.settings
                    )

                    if workspace.detachedEditorMode == .standard {
                        TextraSegmentedControl(
                            selection: $workspace.detachedStandardSubMode,
                            segments: [
                                .init(.livePreview) { Text("editor.submode.livePreview") },
                                .init(.rawSource) { Text("editor.submode.rawSource") },
                                .init(.reading) { Text("editor.submode.reading") }
                            ],
                            palette: palette,
                            settings: workspace.settings
                        )
                    }
                } else {
                    Text(detachedBadgeLabel(for: detachedKind))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(palette.accent.opacity(0.14), in: Capsule())
                }

                Toggle(isOn: Binding(
                    get: { workspace.isPreviewWindowPinned },
                    set: { pin in
                        if pin {
                            workspace.pinDetachedPreviewToCurrentNote()
                        } else {
                            workspace.unpinDetachedPreview()
                        }
                    }
                )) {
                    Label("workspace.pinToNote", systemImage: workspace.isPreviewWindowPinned ? "pin.fill" : "pin")
                        .font(.caption)
                }
                .toggleStyle(.button)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(palette.sidebarBackground)

            Divider()

            if let relPath = workspace.detachedPreviewRelativePath,
               workspace.isNoteLocked(relativePath: relPath) {
                let rawDiskHint = (try? workspace.vaultManager.readNote(relativePath: relPath).rawText)
                    .flatMap { NoteEncryptionEngine.extractHint(from: $0) }
                LockedNoteView(
                    relativePath: relPath,
                    title: workspace.detachedPreviewTitle,
                    hint: rawDiskHint,
                    palette: palette,
                    settings: workspace.settings,
                    onUnlock: { pw in
                        try workspace.unlockNote(relativePath: relPath, password: pw)
                    }
                )
            } else if workspace.detachedPreviewRelativePath == nil && workspace.detachedPreviewMarkdown.isEmpty {
                ContentUnavailableView(
                    "No Active Note",
                    systemImage: "doc.text",
                    description: Text("workspace.openOrTypeIn")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.editorBackground)
            } else {
                switch detachedKind {
                case .canvas:
                    let notePaths = workspace.vaultManager.linkIndex.entriesByPath.keys.sorted()
                    CanvasEditorView(
                        rawJSON: textBinding,
                        settings: workspace.settings,
                        palette: palette,
                        availableNotes: notePaths,
                        readNoteExcerpt: { relPath in
                            let raw = workspace.vaultManager.linkIndex.rawText(for: relPath) ?? ""
                            return String(raw.prefix(400))
                        },
                        onOpenNote: { relPath in
                            workspace.openNote(relativePath: relPath)
                        }
                    )

                case .sketch:
                    FreehandSketchView(
                        rawJSON: textBinding,
                        fileTitle: workspace.detachedPreviewTitle,
                        settings: workspace.settings,
                        palette: palette,
                        vaultRootURL: workspace.vaultManager.activeVaultURL
                    )

                case .image, .pdf, .audio:
                    if let relPath = workspace.detachedPreviewRelativePath,
                       let rootURL = workspace.vaultManager.activeVaultURL {
                        VaultMediaAssetTabView(
                            document: NoteDocument(
                                url: rootURL.appendingPathComponent(relPath),
                                relativePath: relPath,
                                title: workspace.detachedPreviewTitle,
                                rawText: "",
                                fileKind: detachedKind
                            ),
                            palette: palette,
                            onCreateImageOcclusion: detachedKind == .image ? { imgPath in
                                workspace.createOrOpenImageOcclusionSketch(forImageRelativePath: imgPath)
                            } : nil
                        )
                    } else {
                        ContentUnavailableView(
                            "No Active Media",
                            systemImage: "photo",
                            description: Text("workspace.selectAnImageOr")
                        )
                    }

                default:
                    switch workspace.detachedEditorMode {
                    case .standard:
                        switch workspace.detachedStandardSubMode {
                        case .livePreview, .rawSource:
                            StandardMarkdownTextView(
                                text: textBinding,
                                subMode: workspace.detachedStandardSubMode,
                                syntax: workspace.settings.syntaxExtensions,
                                palette: palette,
                                fontSize: workspace.settings.editorFontSize,
                                lineSpacing: workspace.settings.editorLineSpacing,
                                showLineNumbersInRawMode: workspace.settings.showLineNumbersInRawMode,
                                scrollToLine: nil,
                                noteTitlesForAutocomplete: titles,
                                onOpenWikilink: { workspace.openWikilink($0) }
                            )

                        case .reading:
                            ReadingView(
                                rawMarkdown: workspace.detachedPreviewMarkdown,
                                syntax: workspace.settings.syntaxExtensions,
                                palette: palette,
                                fontSize: workspace.settings.editorFontSize,
                                vaultRootURL: workspace.vaultManager.activeVaultURL,
                                currentNoteRelativePath: workspace.detachedPreviewRelativePath,
                                allVaultFilePaths: workspace.vaultManager.allRelativeFilePaths(),
                                resolveWikilink: { workspace.vaultManager.linkIndex.resolveWikilink($0) },
                                pluginContext: workspace.makeReadingPluginContext(),
                                styleOptions: ReadingStyleOptions(settings: workspace.settings),
                                onOpenWikilink: { workspace.openWikilink($0) },
                                onToggleTaskLine: { workspace.toggleDetachedTaskCheckbox(atLine: $0) }
                            )
                        }

                    case .simplified:
                        SimplifiedWYSIWYGEditorView(
                            rawMarkdown: textBinding,
                            settings: workspace.settings,
                            palette: palette,
                            availableNoteTitles: titles,
                            vaultRootURL: workspace.vaultManager.activeVaultURL,
                            availableFilePaths: workspace.vaultManager.allRelativeFilePaths(),
                            currentNoteRelativePath: workspace.detachedPreviewRelativePath,
                            pluginContext: workspace.makeReadingPluginContext(),
                            onOpenWikilink: { workspace.openWikilink($0) },
                            onCopySyncedBlockEmbed: { line in
                                workspace.copySyncedBlockEmbed(forBlockAtLine: line)
                            },
                            readNoteExcerpt: { relPath in
                                let resolved = workspace.vaultManager.linkIndex.resolveWikilink(relPath) ?? relPath
                                return workspace.vaultManager.linkIndex.rawText(for: resolved)
                            }
                        )
                    }
                }
            }
        }
        .preferredColorScheme(workspace.settings.themePreset.preferredColorScheme)
        .tint(palette.accent)
        .onAppear {
            workspace.isDetachedPreviewWindowOpen = true
        }
        .onDisappear {
            workspace.isDetachedPreviewWindowOpen = false
        }
    }

    private func detachedBadgeLabel(for kind: VaultFileKind) -> String {
        switch kind {
        case .canvas: return "JSON Canvas 1.0"
        case .sketch: return String(localized: "sketch.title")
        case .image: return "Image"
        case .pdf: return "PDF"
        case .audio: return "Audio"
        default: return "Document"
        }
    }
}

private struct ActiveTabGlassModifier: ViewModifier {
    let isActive: Bool
    let settings: AppSettings
    let accent: Color

    func body(content: Content) -> some View {
        if isActive {
            content
                .textraSurface(settings: settings, cornerRadius: 8, interactive: true)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(accent.opacity(0.42), lineWidth: 1)
                )
        } else {
            content
        }
    }
}
#endif
