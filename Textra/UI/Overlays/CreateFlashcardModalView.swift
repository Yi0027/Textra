//
//  CreateFlashcardModalView.swift
//  Textra
//
//  One-click modal for creating SM-2 flashcards (Q :: A, Bidirectional :::, or Cloze {{c1::...}})
//  directly from selected editor text and saving into the active note or a dedicated deck note.
//

import SwiftUI

private enum FlashcardDraftType: String, CaseIterable, Identifiable {
    case single = "Question :: Answer"
    case bidirectional = "Bidirectional :::"
    case cloze = "Cloze {{c1::...}}"

    var id: String { rawValue }
}

private enum FlashcardDestinationKind: String, CaseIterable, Identifiable {
    case currentNote = "Active Note"
    case existingDeck = "Existing Deck"
    case newDeck = "New Deck Note"

    var id: String { rawValue }
}

/// Modal sheet launched from editor selection context menu or Option+Cmd+F.
struct CreateFlashcardModalView: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var workspace: WorkspaceState
    let palette: TextraThemePalette

    @State private var draftType: FlashcardDraftType = .single
    @State private var questionText: String = ""
    @State private var answerText: String = ""
    @State private var clozeText: String = ""
    @State private var selectedClozeRangeText: String = ""

    @State private var destinationKind: FlashcardDestinationKind
    @State private var selectedDeckPath: String = ""
    @State private var newDeckTitle: String = "Flashcards Deck"
    @State private var deckTag: String = "flashcards"

    init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
        let hasActiveMarkdown = workspace.activeDocument?.fileKind == .markdown
        _destinationKind = State(initialValue: hasActiveMarkdown ? .currentNote : .newDeck)
    }

    private var existingDeckNotes: [IndexedNoteEntry] {
        workspace.vaultManager.linkIndex.entriesByPath.values
            .filter { entry in
                let tags = Set(entry.tags.map { $0.lowercased() })
                return tags.contains("flashcards")
                    || tags.contains("cards")
                    || tags.contains("srs")
                    || entry.relativePath.localizedCaseInsensitiveContains("flashcard")
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var generatedCardSyntax: String {
        switch draftType {
        case .single:
            let q = collapsedSingleLine(questionText)
            let a = collapsedSingleLine(answerText)
            guard !q.isEmpty, !a.isEmpty else { return "" }
            return "\(q) :: \(a)"
        case .bidirectional:
            let q = collapsedSingleLine(questionText)
            let a = collapsedSingleLine(answerText)
            guard !q.isEmpty, !a.isEmpty else { return "" }
            return "\(q) ::: \(a)"
        case .cloze:
            return collapsedSingleLine(clozeText)
        }
    }

    private var previewCards: [FlashcardItem] {
        guard !generatedCardSyntax.isEmpty else { return [] }
        return SpacedRepetitionEngine.extractCardsFromMarkdown(
            generatedCardSyntax,
            sourcePath: "preview.md",
            sourceTitle: "Preview",
            deckTag: deckTag
        )
    }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("menu.createFlashcardFromSelection", systemImage: "rectangle.stack.badge.plus")
                    .font(.headline)
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("flashcard.f")
                    .font(.caption.monospaced())
                    .foregroundStyle(palette.secondaryText)
            }

            Picker("flashcard.cardFormat", selection: $draftType) {
                ForEach(FlashcardDraftType.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            if draftType == .cloze {
                clozeEditorSection
            } else {
                qaEditorSection
            }

            destinationSection

            if !previewCards.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.fmt("flashcard.sm2CardPreview", "\(previewCards.count)"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)
                    ForEach(previewCards.prefix(2)) { card in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.fmt("flashcard.front", "\(card.question)"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.primaryText)
                            Text(L10n.fmt("flashcard.back", "\(card.answer)"))
                                .font(.caption)
                                .foregroundStyle(palette.accent)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            Spacer(minLength: 4)

            HStack {
                Spacer()
                Button("common.cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button("flashcard.saveToDeck") {
                    saveFlashcard()
                }
                .buttonStyle(.borderedProminent)
                .disabled(previewCards.isEmpty || workspace.vaultManager.activeVaultURL == nil)
            }
        }
        .padding(18)
        .frame(width: 600, height: 500)
        .background(palette.editorBackground)
        .onAppear {
            seedFromSelection()
            if selectedDeckPath.isEmpty, let first = existingDeckNotes.first {
                selectedDeckPath = first.relativePath
            }
        }
        #else
        iosBody
            .onAppear {
                seedFromSelection()
                if selectedDeckPath.isEmpty, let first = existingDeckNotes.first {
                    selectedDeckPath = first.relativePath
                }
            }
        #endif
    }

    #if os(iOS)
    private var iosBody: some View {
        NavigationStack {
            Form {
                Section("flashcard.cardFormat") {
                    Picker("flashcard.cardFormat", selection: $draftType) {
                        ForEach(FlashcardDraftType.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                }
                .listRowBackground(palette.cardBackground)

                if draftType == .cloze {
                    Section("flashcard.clozeSentenceWrapHidden") {
                        TextEditor(text: $clozeText)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 96)

                        TextField("flashcard.exactWordPhraseTo", text: $selectedClozeRangeText)

                        HStack(spacing: 12) {
                            Button("flashcard.autoWrapKeyPhrase") {
                                autoWrapPhraseInCloze()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("flashcard.wrapAsC1") {
                                wrapSubstringInCloze()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(selectedClozeRangeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .listRowBackground(palette.cardBackground)
                } else {
                    Section("flashcard.frontQuestion") {
                        TextField("flashcard.termOrQuestion", text: $questionText)
                    }
                    .listRowBackground(palette.cardBackground)

                    Section("flashcard.backAnswer") {
                        TextEditor(text: $answerText)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 90)
                    }
                    .listRowBackground(palette.cardBackground)
                }

                Section("flashcard.saveDestination") {
                    Picker("flashcard.saveDestination", selection: $destinationKind) {
                        ForEach(FlashcardDestinationKind.allCases) { dest in
                            Text(dest.rawValue).tag(dest)
                        }
                    }

                    if destinationKind == .currentNote {
                        Text(workspace.activeDocument?.relativePath ?? "No active Markdown note")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else if destinationKind == .existingDeck {
                        if existingDeckNotes.isEmpty {
                            Text("flashcard.noFlashcardsDeckNotes")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else {
                            Picker("flashcard.deckNote", selection: $selectedDeckPath) {
                                ForEach(existingDeckNotes, id: \.relativePath) { entry in
                                    Text(entry.relativePath).tag(entry.relativePath)
                                }
                            }
                        }
                    } else {
                        TextField("flashcard.newDeckNoteTitle", text: $newDeckTitle)
                    }

                    HStack(spacing: 6) {
                        Text(verbatim: "#")
                            .font(.subheadline.monospaced())
                            .foregroundStyle(palette.secondaryText)
                        TextField("flashcard.flashcards", text: $deckTag)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
                .listRowBackground(palette.cardBackground)

                if !previewCards.isEmpty {
                    Section(L10n.fmt("flashcard.sm2CardPreview", "\(previewCards.count)")) {
                        ForEach(previewCards.prefix(2)) { card in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L10n.fmt("flashcard.front", "\(card.question)"))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(palette.primaryText)
                                Text(L10n.fmt("flashcard.back", "\(card.answer)"))
                                    .font(.caption)
                                    .foregroundStyle(palette.accent)
                            }
                        }
                    }
                    .listRowBackground(palette.cardBackground)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground.ignoresSafeArea())
            .navigationTitle(L10n.tr("menu.createFlashcardFromSelection"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("flashcard.saveToDeck") {
                        saveFlashcard()
                    }
                    .disabled(previewCards.isEmpty || workspace.vaultManager.activeVaultURL == nil)
                }
            }
        }
    }
    #endif

    private var qaEditorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("flashcard.frontQuestion")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.secondaryText)
            TextField("flashcard.termOrQuestion", text: $questionText)
                .textFieldStyle(.roundedBorder)

            Text("flashcard.backAnswer")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.secondaryText)
            TextEditor(text: $answerText)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 84)
                .background(palette.sidebarBackground.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border.opacity(0.4), lineWidth: 1))
        }
    }

    private var clozeEditorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("flashcard.clozeSentenceWrapHidden")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Button("flashcard.autoWrapKeyPhrase") {
                    autoWrapPhraseInCloze()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            TextEditor(text: $clozeText)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 92)
                .background(palette.sidebarBackground.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border.opacity(0.4), lineWidth: 1))

            HStack(spacing: 8) {
                TextField("flashcard.exactWordPhraseTo", text: $selectedClozeRangeText)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                Button("flashcard.wrapAsC1") {
                    wrapSubstringInCloze()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(selectedClozeRangeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var destinationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("flashcard.saveDestination", selection: $destinationKind) {
                ForEach(FlashcardDestinationKind.allCases) { dest in
                    Text(dest.rawValue).tag(dest)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                if destinationKind == .currentNote {
                    Text(workspace.activeDocument?.relativePath ?? "No active Markdown note")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                } else if destinationKind == .existingDeck {
                    if existingDeckNotes.isEmpty {
                        Text("flashcard.noFlashcardsDeckNotes")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        Picker("flashcard.deckNote", selection: $selectedDeckPath) {
                            ForEach(existingDeckNotes, id: \.relativePath) { entry in
                                Text(entry.relativePath).tag(entry.relativePath)
                            }
                        }
                        .labelsHidden()
                    }
                } else {
                    TextField("flashcard.newDeckNoteTitle", text: $newDeckTitle)
                        .textFieldStyle(.roundedBorder)
                }

                Spacer()

                HStack(spacing: 4) {
                    Text(verbatim: "#")
                        .font(.caption.monospaced())
                        .foregroundStyle(palette.secondaryText)
                    TextField("flashcard.flashcards", text: $deckTag)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                        .font(.caption)
                }
            }
        }
        .padding(10)
        .background(palette.sidebarBackground.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Helpers

    private func seedFromSelection() {
        let seed = workspace.flashcardSeedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !seed.isEmpty else { return }

        clozeText = seed
        if let range = seed.range(of: " — ") ?? seed.range(of: " - ") ?? seed.range(of: ": ") {
            questionText = String(seed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            answerText = String(seed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            let lines = seed.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if lines.count >= 2 {
                questionText = lines[0]
                answerText = lines.dropFirst().joined(separator: " ")
            } else {
                questionText = seed
                answerText = ""
            }
        }

        // Seed phrase helper with longest word for 1-click Cloze wrapping.
        if let longest = seed.components(separatedBy: .whitespacesAndNewlines)
            .map({ $0.trimmingCharacters(in: .punctuationCharacters) })
            .filter({ $0.count >= 4 })
            .max(by: { $0.count < $1.count }) {
            selectedClozeRangeText = longest
        }
    }

    private func wrapSubstringInCloze() {
        let target = selectedClozeRangeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, let range = clozeText.range(of: target) else { return }
        let nextIndex = countExistingClozeGroups(in: clozeText) + 1
        clozeText.replaceSubrange(range, with: "{{c\(nextIndex)::\(target)}}")
    }

    private func autoWrapPhraseInCloze() {
        let candidate = selectedClozeRangeText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !candidate.isEmpty, clozeText.contains(candidate) && !clozeText.contains("{{\(candidate)") {
            wrapSubstringInCloze()
            return
        }
        let words = clozeText.components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { $0.count >= 4 && !$0.contains("{{") && !$0.contains("}}") }
        if let target = words.max(by: { $0.count < $1.count }),
           let range = clozeText.range(of: target) {
            let nextIndex = countExistingClozeGroups(in: clozeText) + 1
            clozeText.replaceSubrange(range, with: "{{c\(nextIndex)::\(target)}}")
        }
    }

    private func countExistingClozeGroups(in text: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: #"\{\{c(\d+)::"#) else { return 0 }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).count
    }

    private func collapsedSingleLine(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func saveFlashcard() {
        let targetPath: String?
        let newDeck: String?
        switch destinationKind {
        case .currentNote:
            targetPath = workspace.activeDocument?.relativePath
            newDeck = nil
        case .existingDeck:
            targetPath = selectedDeckPath.isEmpty ? nil : selectedDeckPath
            newDeck = nil
        case .newDeck:
            targetPath = nil
            newDeck = newDeckTitle
        }

        workspace.saveGeneratedFlashcard(
            cardSyntax: generatedCardSyntax,
            destinationRelativePath: targetPath,
            newDeckName: newDeck,
            deckTag: deckTag
        )
        dismiss()
    }
}
