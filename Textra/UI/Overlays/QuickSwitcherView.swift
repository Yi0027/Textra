//
//  QuickSwitcherView.swift
//  Textra
//
//  Floating modal overlay (Cmd+O) for instant fuzzy note jumping or creation.
//

import SwiftUI

public struct QuickSwitcherView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette
    @State private var query = ""
    @FocusState private var isFocused: Bool

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
    }

    public var body: some View {
        let results = workspace.vaultManager.linkIndex.search(query: query, includeEncryptedTitles: true)

        #if os(macOS)
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { workspace.isQuickSwitcherPresented = false }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(palette.accent)
                    TextField("switcher.jumpToNoteOr", text: $query)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .focused($isFocused)
                        .onSubmit {
                            if let first = results.first {
                                workspace.openNote(relativePath: first.relativePath)
                            } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                                workspace.createAndOpenNote(named: query)
                            }
                            workspace.isQuickSwitcherPresented = false
                        }
                    Button {
                        workspace.isQuickSwitcherPresented = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)

                Divider()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(results.prefix(20)) { item in
                            Button {
                                workspace.openNote(relativePath: item.relativePath)
                                workspace.isQuickSwitcherPresented = false
                            } label: {
                                HStack {
                                    let entry = workspace.vaultManager.linkIndex.entriesByPath[item.relativePath]
                                    let isEncrypted = entry?.isEncrypted ?? false
                                    let isUnlocked = isEncrypted && workspace.encryptionSessions.isUnlocked(item.relativePath)
                                    Image(systemName: isEncrypted ? (isUnlocked ? "lock.open.fill" : "lock.fill") : "doc.text")
                                        .foregroundStyle(isEncrypted ? (isUnlocked ? Color.green : Color.orange) : palette.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(palette.primaryText)
                                        Text(item.relativePath)
                                            .font(.caption2)
                                            .foregroundStyle(palette.secondaryText)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty && !results.contains(where: { $0.title.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                            Button {
                                workspace.createAndOpenNote(named: trimmed)
                                workspace.isQuickSwitcherPresented = false
                            } label: {
                                Label("Create note \"\(trimmed)\"", systemImage: "plus.circle.fill")
                                    .foregroundStyle(palette.accent)
                                    .padding(12)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 320)
            }
            .frame(maxWidth: 540)
            .padding(.horizontal, 16)
            .textraSurface(settings: workspace.settings, cornerRadius: 16)
            .shadow(radius: 22)
        }
        .onAppear { isFocused = true }
        .textraOnExitCommand { workspace.isQuickSwitcherPresented = false }
        #else
        NavigationStack {
            List {
                ForEach(results.prefix(40)) { item in
                    Button {
                        workspace.openNote(relativePath: item.relativePath)
                        workspace.isQuickSwitcherPresented = false
                    } label: {
                        HStack(spacing: 10) {
                            let entry = workspace.vaultManager.linkIndex.entriesByPath[item.relativePath]
                            let isEncrypted = entry?.isEncrypted ?? false
                            let isUnlocked = isEncrypted && workspace.encryptionSessions.isUnlocked(item.relativePath)
                            Image(systemName: isEncrypted ? (isUnlocked ? "lock.open.fill" : "lock.fill") : "doc.text")
                                .foregroundStyle(isEncrypted ? (isUnlocked ? Color.green : Color.orange) : palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.body)
                                    .foregroundStyle(palette.primaryText)
                                Text(item.relativePath)
                                    .font(.caption)
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                        }
                    }
                    .listRowBackground(palette.cardBackground)
                }

                let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && !results.contains(where: { $0.title.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                    Button {
                        workspace.createAndOpenNote(named: trimmed)
                        workspace.isQuickSwitcherPresented = false
                    } label: {
                        Label("Create note \"\(trimmed)\"", systemImage: "plus.circle.fill")
                            .foregroundStyle(palette.accent)
                    }
                    .listRowBackground(palette.cardBackground)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground.ignoresSafeArea())
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text("switcher.jumpToNoteOr")
            )
            .navigationTitle(L10n.tr("nav.quickSwitcher"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.done") {
                        workspace.isQuickSwitcherPresented = false
                    }
                }
            }
        }
        #endif
    }
}
