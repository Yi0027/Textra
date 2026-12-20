//
//  WatchNoteDetailView.swift
//  TextraWatch Watch App
//
//  Displays a synced Markdown note on Apple Watch, showing a strict privacy lock card
//  for encrypted notes and full offline Markdown rendering otherwise.
//

import SwiftUI

struct WatchNoteDetailView: View {
    let relativePath: String
    @Bindable var store: WatchStore
    @Bindable var sessionManager: WatchSessionManager

    private var note: WatchNoteSnapshot? {
        store.note(at: relativePath)
    }

    var body: some View {
        ScrollView {
            if let note {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if note.isDailyNote {
                            Label("Daily", systemImage: "calendar")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        } else if note.isBookmarked {
                            Label("Pinned", systemImage: "star.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.yellow)
                        }
                        if !note.folderPath.isEmpty {
                            Text(note.folderPath)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    if note.isEncrypted {
                        VStack(spacing: 8) {
                            Image(systemName: "lock.fill")
                                .font(.title2)
                                .foregroundStyle(.orange)
                            Text("Locked on iPhone")
                                .font(.headline)
                            Text("Password-encrypted notes are kept private and must be unlocked on iPhone or Mac.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    } else if let bodyText = note.bodyMarkdown {
                        WatchMarkdownRendererView(
                            note: note,
                            markdown: bodyText,
                            store: store,
                            sessionManager: sessionManager
                        )
                    } else {
                        Text("Note content not synced yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
            } else {
                Text("Note not found in Watch cache.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(note?.title ?? "Note")
    }
}
