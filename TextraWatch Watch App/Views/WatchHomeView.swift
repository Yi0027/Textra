//
//  WatchHomeView.swift
//  TextraWatch Watch App
//
//  Root watchOS navigation screen with offline search, Dictate CTA, Daily Note,
//  Tasks summary, Pinned notes, Vault notes list, and Watch settings.
//

import SwiftUI

struct WatchHomeView: View {
    @Bindable var store: WatchStore
    @Bindable var sessionManager: WatchSessionManager
    @Binding var navigationPath: [WatchRoute]
    @Binding var isDictationPresented: Bool

    @State private var searchQuery: String = ""

    private var filteredPinned: [WatchNoteSnapshot] {
        filterNotes(store.pinnedNotes)
    }

    private var filteredRegular: [WatchNoteSnapshot] {
        filterNotes(store.regularNotes)
    }

    private func filterNotes(_ source: [WatchNoteSnapshot]) -> [WatchNoteSnapshot] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return source }
        return source.filter { note in
            note.title.localizedCaseInsensitiveContains(q)
                || (note.bodyMarkdown?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List {
                Section {
                    Button {
                        isDictationPresented = true
                    } label: {
                        Label("Write Note", systemImage: "square.and.pencil")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.accentColor.gradient)
                    )

                    if let daily = store.dailyNote {
                        NavigationLink(value: WatchRoute.note(daily.relativePath)) {
                            Label("Daily Note", systemImage: "calendar")
                        }
                    }

                    NavigationLink(value: WatchRoute.tasks) {
                        HStack {
                            Label("Tasks", systemImage: "checklist")
                            Spacer()
                            if !store.openTasks.isEmpty {
                                Text("\(store.openTasks.count)")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                    }
                }

                if store.manifest == nil {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Waiting for iPhone")
                                .font(.headline)
                            Text("Open Textra on your iPhone with an active vault to sync notes to your Watch.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Button("Sync Now") {
                                sessionManager.requestSyncNow()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.vertical, 4)
                    }
                } else {
                    if !filteredPinned.isEmpty {
                        Section("Pinned") {
                            ForEach(filteredPinned) { note in
                                noteRow(note)
                            }
                        }
                    }

                    Section(store.manifest?.vaultName ?? "Notes") {
                        if filteredRegular.isEmpty && filteredPinned.isEmpty {
                            Text("No matching notes")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(filteredRegular) { note in
                                noteRow(note)
                            }
                        }
                    }
                }

                Section {
                    NavigationLink(value: WatchRoute.settings) {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
            .navigationTitle("Textra")
            .searchable(text: $searchQuery, prompt: "Search notes")
            .navigationDestination(for: WatchRoute.self) { route in
                switch route {
                case .tasks:
                    WatchTasksView(store: store, sessionManager: sessionManager)
                case .settings:
                    WatchSettingsView(store: store, sessionManager: sessionManager)
                case .note(let relPath):
                    WatchNoteDetailView(
                        relativePath: relPath,
                        store: store,
                        sessionManager: sessionManager
                    )
                }
            }
            .sheet(isPresented: $isDictationPresented) {
                WatchDictationComposerView(store: store, sessionManager: sessionManager)
            }
        }
    }

    private func noteRow(_ note: WatchNoteSnapshot) -> some View {
        NavigationLink(value: WatchRoute.note(note.relativePath)) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if note.isEncrypted {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    } else if note.isBookmarked {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                    }
                    Text(note.title)
                        .font(.body.weight(.medium))
                        .lineLimit(2)
                }

                if !note.folderPath.isEmpty || note.openTaskCount > 0 {
                    HStack(spacing: 6) {
                        if !note.folderPath.isEmpty {
                            Text(note.folderPath)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if note.openTaskCount > 0 {
                            Label("\(note.openTaskCount)", systemImage: "checkmark.circle")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}
