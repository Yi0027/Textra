//
//  CommandPaletteView.swift
//  Textra
//
//  Searchable Command Palette (Cmd+P) exposing grouped workspace, mode, preview,
//  and vault commands with keyboard shortcuts.
//

import SwiftUI

private enum PaletteCommandCategory: String, CaseIterable, Identifiable {
    case createAndCapture = "Create & Capture"
    case periodicAndProductivity = "Periodic & Productivity"
    case editorAndTools = "Editor & Tools"
    case previewAndLayout = "Preview & Layout"
    case navigationAndVault = "Navigation & Vault"
    case appAndHelp = "App & Help"

    var id: String { rawValue }
}

private struct PaletteCommand: Identifiable {
    let id = UUID()
    let category: PaletteCommandCategory
    let title: String
    let shortcut: String
    let icon: String
    let action: () -> Void
}

public struct CommandPaletteView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette
    @State private var query = ""
    @FocusState private var isFocused: Bool

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
    }

    public var body: some View {
        let filteredCommands = buildCommands().filter {
            query.isEmpty
                || $0.title.localizedCaseInsensitiveContains(query)
                || $0.category.rawValue.localizedCaseInsensitiveContains(query)
        }
        let grouped = PaletteCommandCategory.allCases.compactMap { category -> (category: PaletteCommandCategory, items: [PaletteCommand])? in
            let items = filteredCommands.filter { $0.category == category }
            return items.isEmpty ? nil : (category, items)
        }
        #if os(macOS)
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { workspace.isCommandPalettePresented = false }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "command")
                        .foregroundStyle(palette.accent)
                    TextField("palette.typeACommand", text: $query)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .focused($isFocused)
                        .onSubmit {
                            if let first = filteredCommands.first {
                                first.action()
                                workspace.isCommandPalettePresented = false
                            }
                        }
                }
                .padding(14)

                Divider()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(grouped.enumerated()), id: \.element.category.id) { sectionIdx, group in
                            if sectionIdx > 0 {
                                Divider()
                                    .padding(.vertical, 4)
                            }

                            Text(group.category.rawValue)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.secondaryText)
                                .textCase(.uppercase)
                                .padding(.horizontal, 12)
                                .padding(.top, sectionIdx == 0 ? 4 : 2)
                                .padding(.bottom, 2)

                            ForEach(group.items) { cmd in
                                Button {
                                    cmd.action()
                                    workspace.isCommandPalettePresented = false
                                } label: {
                                    HStack {
                                        Image(systemName: cmd.icon)
                                            .foregroundStyle(palette.accent)
                                            .frame(width: 22)
                                        Text(cmd.title)
                                            .font(.subheadline)
                                        Spacer()
                                        if !cmd.shortcut.isEmpty {
                                            Text(cmd.shortcut)
                                                .font(.caption.monospaced())
                                                .foregroundStyle(palette.secondaryText)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 4))
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 380)
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 16)
            .textraSurface(settings: workspace.settings, cornerRadius: 16)
            .shadow(radius: 22)
        }
        .onAppear { isFocused = true }
        .textraOnExitCommand { workspace.isCommandPalettePresented = false }
        #else
        NavigationStack {
            List {
                ForEach(grouped, id: \.category.id) { group in
                    Section(group.category.rawValue) {
                        ForEach(group.items) { cmd in
                            Button {
                                cmd.action()
                                workspace.isCommandPalettePresented = false
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: cmd.icon)
                                        .foregroundStyle(palette.accent)
                                        .frame(width: 22)
                                    Text(cmd.title)
                                        .font(.body)
                                        .foregroundStyle(palette.primaryText)
                                    Spacer()
                                }
                            }
                            .listRowBackground(palette.cardBackground)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground.ignoresSafeArea())
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text("palette.typeACommand")
            )
            .navigationTitle(L10n.tr("nav.commandPalette"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.done") {
                        workspace.isCommandPalettePresented = false
                    }
                }
            }
        }
        #endif
    }

    private func buildCommands() -> [PaletteCommand] {
        var commands: [PaletteCommand] = [
            // Create & Capture
            PaletteCommand(category: .createAndCapture, title: L10n.tr("vault.newNote"), shortcut: "⌘N", icon: "square.and.pencil") {
                workspace.createAndOpenNote()
            },
            PaletteCommand(category: .createAndCapture, title: L10n.tr("palette.newJSONCanvasBoard"), shortcut: "⇧⌘C", icon: "square.on.square.dashed") {
                workspace.createAndOpenCanvas()
            },
            PaletteCommand(category: .createAndCapture, title: L10n.tr("palette.newFreehandSketch"), shortcut: "⇧⌘K", icon: "pencil.and.outline") {
                workspace.createAndOpenSketch()
            },
            PaletteCommand(category: .createAndCapture, title: L10n.tr("vault.newKanban"), shortcut: "⌥⌘K", icon: "rectangle.split.3x1") {
                workspace.createAndOpenKanbanBoard()
            },
            PaletteCommand(category: .createAndCapture, title: L10n.tr("menu.quickaddCapture"), shortcut: "⇧⌘N", icon: "bolt.circle") {
                workspace.isQuickAddPresented = true
            },
            PaletteCommand(category: .createAndCapture, title: L10n.tr("menu.clipURLToMarkdown"), shortcut: "⌥⌘U", icon: "globe.badge.chevron.backward") {
                workspace.isWebClipperPresented = true
            },
            PaletteCommand(category: .createAndCapture, title: L10n.tr("palette.insertOrApplyTemplate"), shortcut: "⇧⌘E", icon: "doc.badge.gearshape") {
                workspace.isTemplaterModalPresented = true
            },

            // Periodic & Productivity
            PaletteCommand(category: .periodicAndProductivity, title: L10n.tr("nav.dailyNote"), shortcut: "⇧⌘D", icon: "calendar") {
                workspace.openDailyNote()
            },
            PaletteCommand(category: .periodicAndProductivity, title: L10n.tr("menu.openThisWeekS"), shortcut: "⌥⌘W", icon: "calendar.day.timeline.left") {
                workspace.openPeriodicNote(granularity: .weekly)
            },
            PaletteCommand(category: .periodicAndProductivity, title: L10n.tr("menu.openThisMonthS"), shortcut: "⌥⌘M", icon: "calendar") {
                workspace.openPeriodicNote(granularity: .monthly)
            },
            PaletteCommand(category: .periodicAndProductivity, title: L10n.tr("palette.openGlobalTasksDashboard"), shortcut: "⇧⌘T", icon: "checklist") {
                workspace.centerMode = workspace.centerMode == .tasksDashboard ? .editor : .tasksDashboard
            },
            PaletteCommand(category: .periodicAndProductivity, title: L10n.tr("palette.openFolderDatabaseBases"), shortcut: "⇧⌘B", icon: "tablecells") {
                workspace.centerMode = .bases(folder: nil)
            },
            PaletteCommand(category: .periodicAndProductivity, title: L10n.tr("palette.reviewFlashcardsSM2"), shortcut: "⇧⌘J", icon: "rectangle.stack.badge.play") {
                workspace.centerMode = .flashcards
            },
            PaletteCommand(category: .periodicAndProductivity, title: L10n.tr("menu.createFlashcardFromSelection"), shortcut: "⌥⌘F", icon: "rectangle.stack.badge.plus") {
                workspace.openCreateFlashcard()
            },

            // Editor & Tools
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.switchToStandardMode"), shortcut: "⌘1", icon: "doc.plaintext") {
                workspace.setActiveStandardSubMode(.livePreview)
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.switchToStandardMode2"), shortcut: "⌘2", icon: "chevron.left.forwardslash.chevron.right") {
                workspace.setActiveStandardSubMode(.rawSource)
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.switchToReadingView"), shortcut: "⌘3", icon: "book") {
                workspace.setActiveStandardSubMode(.reading)
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.switchToSimplifiedMode"), shortcut: "⌘4", icon: "wand.and.stars") {
                workspace.setActiveEditorMode(.simplified)
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("menu.toggleOutlinerMode"), shortcut: "⌥⌘O", icon: "list.bullet.indent") {
                if let tabID = workspace.activeTabID {
                    workspace.toggleOutliner(for: tabID)
                }
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.editMarkdownTable"), shortcut: "⌥⌘T", icon: "tablecells.badge.ellipsis") {
                workspace.openTableEditorForActiveCursor()
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("menu.formatLintActiveNote"), shortcut: "⌥⇧F", icon: "wand.and.stars") {
                workspace.lintActiveDocument()
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("menu.copySyncedBlockEmbed"), shortcut: "⌥⌘B", icon: "arrow.triangle.2.circlepath") {
                workspace.copySyncedBlockEmbed()
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("menu.toggleExtendedSyntaxExtensions"), shortcut: "⌥⌘X", icon: "sparkles") {
                workspace.settings.syntaxExtensions.isEnabled.toggle()
                workspace.reindexActiveVault()
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.encryptCurrentNoteWith"), shortcut: "", icon: "lock") {
                if let doc = workspace.activeDocument, doc.fileKind == .markdown, !doc.isEncrypted {
                    workspace.beginEncryptNote(relativePath: doc.relativePath)
                }
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.lockCurrentEncryptedNote"), shortcut: "", icon: "lock.fill") {
                if let doc = workspace.activeDocument, doc.isEncrypted {
                    workspace.lockNote(relativePath: doc.relativePath)
                }
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("menu.lockAllEncryptedNotes"), shortcut: "⇧⌥⌘L", icon: "lock.shield") {
                workspace.lockAllEncryptedNotes()
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.recordVoiceNoteDictate"), shortcut: "⌥⌘V", icon: "mic") {
                if workspace.settings.isPluginEnabled(.voiceNotes) {
                    workspace.openVoiceRecorder()
                } else {
                    workspace.showStatusBanner("Enable Voice Notes & Local Dictation in Settings → Built-in Plugins")
                }
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("menu.exportNoteAsPDF"), shortcut: "⌥⇧⌘E", icon: "doc.richtext") {
                workspace.openExportSheet()
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.printActiveNote"), shortcut: "⌘P", icon: "printer") {
                workspace.printActiveNoteNow()
            },
            PaletteCommand(category: .editorAndTools, title: L10n.tr("palette.exportOfflineNoteDecryptor"), shortcut: "", icon: "arrow.down.doc") {
                workspace.exportOfflineDecryptorHTML()
            },

            // Preview & Layout
            PaletteCommand(category: .previewAndLayout, title: L10n.tr("menu.toggleLiveSplitPreview"), shortcut: "⌘\\", icon: "rectangle.split.2x1") {
                workspace.toggleSplitPreview()
            },
            // Navigation & Vault
            PaletteCommand(category: .navigationAndVault, title: L10n.tr("palette.toggleGlobalKnowledgeGraph"), shortcut: "⌘G", icon: "point.3.connected.trianglepath.dotted") {
                workspace.isShowingGlobalGraph.toggle()
            },
            PaletteCommand(category: .navigationAndVault, title: L10n.tr("palette.openFileRecoverySnapshots"), shortcut: "⌥⌘R", icon: "clock.arrow.circlepath") {
                workspace.isFileRecoveryPresented = true
            },

            // App & Help
            PaletteCommand(category: .appAndHelp, title: L10n.tr("palette.startInteractiveTutorial"), shortcut: "", icon: "questionmark.circle") {
                workspace.isOnboardingPresented = true
            }
        ]
        if workspace.settings.isPluginEnabled(.htmlMarkdownConverter) {
            commands.append(contentsOf: [
                PaletteCommand(category: .editorAndTools, title: L10n.tr("converter.openCommand"), shortcut: "", icon: "arrow.left.arrow.right.square") {
                    workspace.openHTMLConverter()
                },
                PaletteCommand(category: .editorAndTools, title: L10n.tr("converter.noteHTMLToMarkdown"), shortcut: "", icon: "arrow.left.arrow.right") {
                    workspace.quickConvertActiveNote(direction: .htmlToMarkdown)
                },
                PaletteCommand(category: .editorAndTools, title: L10n.tr("converter.noteMarkdownToHTML"), shortcut: "", icon: "chevron.left.forwardslash.chevron.right") {
                    workspace.quickConvertActiveNote(direction: .markdownToHTML)
                }
            ])
        }
        #if os(macOS)
        commands.append(
            PaletteCommand(category: .previewAndLayout, title: L10n.tr("menu.toggleLeftSidebar"), shortcut: "⇧⌘L", icon: "sidebar.left") {
                workspace.toggleLeftSidebar()
            }
        )
        commands.append(
            PaletteCommand(category: .previewAndLayout, title: L10n.tr("palette.toggleRightInspectorSidebar"), shortcut: "⇧⌘R", icon: "sidebar.right") {
                workspace.toggleRightSidebar()
            }
        )
        commands.append(
            PaletteCommand(category: .navigationAndVault, title: L10n.tr("palette.findReplaceInVault"), shortcut: "⇧⌘F", icon: "magnifyingglass") {
                workspace.leftSidebarTab = .search
                if !workspace.isLeftSidebarVisible {
                    workspace.toggleLeftSidebar()
                }
                workspace.isReplaceExpanded = true
            }
        )
        commands.append(
            PaletteCommand(category: .navigationAndVault, title: L10n.tr("menu.showNestedTagsPane"), shortcut: "⇧⌘G", icon: "number") {
                workspace.leftSidebarTab = .tags
                if !workspace.isLeftSidebarVisible {
                    workspace.toggleLeftSidebar()
                }
            }
        )
        commands.append(
            PaletteCommand(category: .previewAndLayout, title: L10n.tr("palette.openDetachedLivePreview"), shortcut: "⌥⌘P", icon: "macwindow.on.rectangle") {
                TextraAppCoordinator.shared.openDetachedPreviewWindow()
            }
        )
        commands.append(
            PaletteCommand(category: .appAndHelp, title: L10n.tr("palette.openSettings"), shortcut: "⌘,", icon: "gearshape") {
                TextraAppCoordinator.shared.openSettings()
            }
        )
        #endif
        return commands
    }
}
