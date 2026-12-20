import SwiftUI

private enum FlashcardQueueFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case textAndCloze = "Text & Cloze"
    case imageOcclusion = "Image Occlusion"

    var id: String { rawValue }
}

/// Interactive SuperMemo SM-2 spaced repetition review center.
struct FlashcardsReviewView: View {
    @Bindable var workspace: WorkspaceState
    @Bindable var vaultManager: VaultManager
    @Bindable var settings: AppSettings
    let palette: TextraThemePalette

    @State private var currentIndex: Int = 0
    @State private var isAnswerRevealed: Bool = false
    @State private var practiceAllMode: Bool = false
    @State private var queueFilter: FlashcardQueueFilter = .all
    @State private var reviewedThisSession: Int = 0

    private var allEntries: [IndexedNoteEntry] {
        Array(vaultManager.linkIndex.entriesByPath.values)
    }

    private var allCards: [FlashcardItem] {
        let markdownCards = SpacedRepetitionEngine.extractCards(from: allEntries)
        let occlusionCards = workspace.allVaultOcclusionFlashcards()
        let combined = markdownCards + occlusionCards
        switch queueFilter {
        case .all:
            return combined
        case .textAndCloze:
            return markdownCards
        case .imageOcclusion:
            return occlusionCards
        }
    }

    private var activeQueue: [FlashcardItem] {
        if practiceAllMode {
            return allCards
        }
        return workspace.spacedRepetitionStore.dueCards(from: allCards)
    }

    private var currentCard: FlashcardItem? {
        guard !activeQueue.isEmpty else { return nil }
        let safeIdx = min(currentIndex, activeQueue.count - 1)
        return activeQueue[safeIdx]
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if let card = currentCard {
                reviewCardStage(card)
            } else {
                emptyOrCompletedState
            }
        }
        .background {
            palette.editorBackground.ignoresSafeArea()
        }
        .onChange(of: activeQueue.count) { _, newCount in
            if newCount == 0 {
                currentIndex = 0
            } else if currentIndex >= newCount {
                currentIndex = 0
            }
        }
    }

    private var headerBar: some View {
        let dueCount = workspace.spacedRepetitionStore.dueCards(from: allCards).count
        #if os(iOS)
        return VStack(spacing: 8) {
            Picker("flashcard.filter", selection: $queueFilter) {
                ForEach(FlashcardQueueFilter.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .onChange(of: queueFilter) { _, _ in
                currentIndex = 0
                isAnswerRevealed = false
            }

            HStack(spacing: 8) {
                Text(L10n.fmt("flashcard.dueTotalReviewed", "\(dueCount)", "\(allCards.count)", "\(reviewedThisSession)"))
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)

                Spacer()

                Menu {
                    Toggle("flashcard.practiceAll", isOn: $practiceAllMode)
                    Divider()
                    Button("flashcard.resetProgress", role: .destructive) {
                        workspace.spacedRepetitionStore.resetAll()
                        currentIndex = 0
                        isAnswerRevealed = false
                    }
                } label: {
                    TextraToolbarIconLabel(
                        systemName: "slider.horizontal.3",
                        isActive: practiceAllMode,
                        palette: palette
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.85))
        #else
        return HStack(spacing: 12) {
            Button {
                workspace.centerMode = .editor
            } label: {
                Label("flashcard.backToEditor", systemImage: "chevron.left")
            }
            .buttonStyle(.bordered)

            Label("flashcard.spacedRepetitionSM2", systemImage: "rectangle.stack.badge.play")
                .font(.headline)
                .foregroundStyle(palette.primaryText)

            Text(L10n.fmt("flashcard.dueTotalReviewed", "\(dueCount)", "\(allCards.count)", "\(reviewedThisSession)"))
                .font(.caption)
                .foregroundStyle(palette.secondaryText)

            Spacer()

            Picker("flashcard.filter", selection: $queueFilter) {
                ForEach(FlashcardQueueFilter.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 270)
            .onChange(of: queueFilter) { _, _ in
                currentIndex = 0
                isAnswerRevealed = false
            }

            Toggle("flashcard.practiceAll", isOn: $practiceAllMode)
                .toggleStyle(.switch)
                .controlSize(.small)

            Button("flashcard.resetProgress") {
                workspace.spacedRepetitionStore.resetAll()
                currentIndex = 0
                isAnswerRevealed = false
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(palette.sidebarBackground.opacity(0.65))
        #endif
    }

    private func reviewCardStage(_ card: FlashcardItem) -> some View {
        let state = workspace.spacedRepetitionStore.state(for: card)

        return ScrollView {
            VStack(spacing: 22) {
                HStack {
                    Button {
                        workspace.centerMode = .editor
                        workspace.openNote(relativePath: card.sourcePath)
                    } label: {
                        Label(card.sourceTitle, systemImage: "doc.text")
                            .font(.caption)
                            .foregroundStyle(palette.wikilink)
                    }
                    .buttonStyle(.plain)

                    Text(verbatim: "#\(card.deckTag)")
                        .font(.caption2)
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(palette.accent.opacity(0.14), in: Capsule())

                    Spacer()

                    Text(L10n.fmt("flashcard.cardOf", "\(min(currentIndex + 1, activeQueue.count))", "\(activeQueue.count)"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.secondaryText)
                }

                VStack(alignment: .leading, spacing: 16) {
                    switch card.kind {
                    case .standardQA:
                        Text("flashcard.question")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryText)

                        InlineRichTextView(
                            inlines: MarkdownParser.parseInlines(card.question, syntax: settings.syntaxExtensions),
                            palette: palette,
                            baseFont: .title3.weight(.semibold),
                            onOpenWikilink: { workspace.openWikilink($0) }
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if isAnswerRevealed {
                            Divider()
                            Text("flashcard.answer")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accent)

                            InlineRichTextView(
                                inlines: MarkdownParser.parseInlines(card.answer, syntax: settings.syntaxExtensions),
                                palette: palette,
                                baseFont: .body,
                                onOpenWikilink: { workspace.openWikilink($0) }
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                    case .cloze(let prompt, let revealed, let groupIdx):
                        HStack(spacing: 6) {
                            Text("flashcard.clozeDeletion")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondaryText)
                            Text(verbatim: "C\(groupIdx)")
                                .font(.caption2.monospaced().weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.accent.opacity(0.16), in: Capsule())
                                .foregroundStyle(palette.accent)
                        }

                        Text(isAnswerRevealed ? revealed : prompt)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(palette.primaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if isAnswerRevealed {
                            Divider()
                            Text(L10n.fmt("flashcard.missingPhrase", "\(card.answer)"))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(palette.accent)
                        }

                    case .imageOcclusion(let sketchPath, let targetElementID, let occlusionIndex, let hideAll):
                        HStack(spacing: 8) {
                            Text("flashcard.imageOcclusion")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondaryText)
                            Text(L10n.fmt("flashcard.mask", "\(occlusionIndex)"))
                                .font(.caption2.monospaced().weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.accent.opacity(0.16), in: Capsule())
                                .foregroundStyle(palette.accent)
                            Spacer()
                            Text(hideAll ? L10n.tr("flashcard.hideAllGuessOne") : L10n.tr("flashcard.hideOneGuessOne"))
                                .font(.caption2)
                                .foregroundStyle(palette.secondaryText)
                        }

                        if let sketchDoc = workspace.loadSketchDocument(relativePath: sketchPath) {
                            FreehandOcclusionCardView(
                                document: sketchDoc,
                                vaultRootURL: vaultManager.activeVaultURL,
                                targetElementID: targetElementID,
                                hideAll: hideAll,
                                isAnswerRevealed: isAnswerRevealed,
                                palette: palette
                            )
                        } else {
                            Text(card.question)
                                .font(.body)
                                .foregroundStyle(palette.primaryText)
                        }

                        if isAnswerRevealed && !card.answer.isEmpty {
                            Text(L10n.fmt("flashcard.hintLabel", "\(card.answer)"))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(palette.accent)
                        }
                    }
                }
                .padding(24)
                .textraSurface(settings: settings, cornerRadius: 16, interactive: false)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(palette.border.opacity(0.35), lineWidth: 1)
                )

                if !isAnswerRevealed {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            isAnswerRevealed = true
                        }
                    } label: {
                        Text("flashcard.showAnswer")
                            .font(.headline)
                            .padding(.horizontal, 28)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.space, modifiers: [])
                } else {
                    HStack(spacing: 8) {
                        ForEach(SM2Rating.allCases, id: \.self) { rating in
                            let days = SpacedRepetitionEngine.previewIntervalDays(for: state, rating: rating)
                            Button {
                                workspace.spacedRepetitionStore.recordReview(card: card, rating: rating)
                                reviewedThisSession += 1
                                isAnswerRevealed = false
                                if practiceAllMode {
                                    currentIndex = (currentIndex + 1) % max(1, activeQueue.count)
                                } else {
                                    currentIndex = 0
                                }
                            } label: {
                                VStack(spacing: 3) {
                                    Text(rating.displayTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    Text(verbatim: "\(days)d")
                                        .font(.caption2)
                                        .opacity(0.85)
                                }
                                #if os(iOS)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                #else
                                .frame(minWidth: 96, minHeight: 42)
                                #endif
                            }
                            .buttonStyle(.bordered)
                            .tint(ratingColor(rating))
                        }
                    }
                }
            }
            #if os(iOS)
            .padding(16)
            .padding(.bottom, 86)
            #else
            .padding(32)
            .frame(maxWidth: 720)
            #endif
            .frame(maxWidth: .infinity)
        }
    }

    private var emptyOrCompletedState: some View {
        VStack(spacing: 14) {
            Image(systemName: allCards.isEmpty ? "rectangle.stack.badge.plus" : "checkmark.seal.fill")
                .font(.system(size: 44))
                .foregroundStyle(palette.accent)

            Text(allCards.isEmpty ? L10n.tr("flashcard.noFlashcardsFoundYet") : L10n.tr("flashcard.allDueFlashcardsReviewed"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.primaryText)
                .multilineTextAlignment(.center)

            Text(
                allCards.isEmpty
                    ? "Tag a note with #flashcards and write Question :: Answer, Term ::: Definition, or multiline Question / ? / Answer."
                    : "You reviewed \(reviewedThisSession) cards this session. Come back tomorrow or practice all cards."
            )
            .font(.subheadline)
            .foregroundStyle(palette.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 460)

            if !allCards.isEmpty {
                Button("Practice All Cards (\(allCards.count))") {
                    practiceAllMode = true
                    currentIndex = 0
                    isAnswerRevealed = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func ratingColor(_ rating: SM2Rating) -> Color {
        switch rating {
        case .again: return .red
        case .hard: return .orange
        case .good: return .green
        case .easy: return .blue
        }
    }
}
