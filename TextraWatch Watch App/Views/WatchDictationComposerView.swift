//
//  WatchDictationComposerView.swift
//  TextraWatch Watch App
//
//  Watch voice dictation composer with a pinned bottom formatting mini-toolbar
//  (Headings H1-H3, Bold, Italic, Strikethrough, Task) and block/word selection.
//

import SwiftUI
import WatchKit

struct WatchDictationComposerView: View {
    @Bindable var store: WatchStore
    @Bindable var sessionManager: WatchSessionManager
    @Environment(\.dismiss) private var dismiss

    @State private var composer = WatchBlockComposer()
    @State private var selectedBlockID: UUID?
    @State private var wordSelectionBlockID: UUID?
    @State private var selectedWordIDs: Set<UUID> = []
    @State private var destination: WatchCaptureDestination = .newNote
    @State private var isShowingDestinationDialog = false

    private var activeBlock: WatchComposerBlock? {
        if let selectedBlockID,
           let match = composer.blocks.first(where: { $0.id == selectedBlockID }) {
            return match
        }
        return composer.blocks.last
    }

    private var activeBlockID: UUID? {
        activeBlock?.id
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    TextFieldLink(prompt: Text("Write or dictate text...")) {
                        Label(composer.isEmpty ? "Write Note" : "Add Text", systemImage: "square.and.pencil")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    } onSubmit: { dictatedText in
                        let newID = composer.appendDictatedText(dictatedText)
                        if let newID {
                            selectedBlockID = newID
                            wordSelectionBlockID = nil
                            selectedWordIDs.removeAll()
                            WKInterfaceDevice.current().play(.click)
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    if composer.isEmpty {
                        Text("Add text, then tap H, B, I, S or Task below. Use Aa to style individual words.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                    } else {
                        Picker("Save To", selection: $destination) {
                            Text("New Note").tag(WatchCaptureDestination.newNote)
                            Text("Daily Note").tag(WatchCaptureDestination.appendDailyNote)
                        }
                        .pickerStyle(.navigationLink)

                        ForEach(composer.blocks) { block in
                            blockCard(block)
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            .navigationTitle("Write Note")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        saveNote()
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .disabled(composer.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                formattingMiniToolbar
            }
        }
    }

    @ViewBuilder
    private func blockCard(_ block: WatchComposerBlock) -> some View {
        let isSelected = (block.id == activeBlockID)
        let isWordMode = (wordSelectionBlockID == block.id)

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(blockTagLabel(for: block.style))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Spacer()

                Button {
                    selectedBlockID = block.id
                    if isWordMode {
                        wordSelectionBlockID = nil
                        selectedWordIDs.removeAll()
                    } else {
                        wordSelectionBlockID = block.id
                        selectedWordIDs.removeAll()
                    }
                    WKInterfaceDevice.current().play(.click)
                } label: {
                    Text("Aa")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isWordMode ? Color.accentColor : Color.white.opacity(0.14),
                            in: Capsule()
                        )
                        .foregroundStyle(isWordMode ? .white : .primary)
                }
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    composer.removeBlock(id: block.id)
                    if selectedBlockID == block.id {
                        selectedBlockID = composer.blocks.last?.id
                    }
                    if wordSelectionBlockID == block.id {
                        wordSelectionBlockID = nil
                        selectedWordIDs.removeAll()
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                        .foregroundStyle(.red.opacity(0.85))
                }
                .buttonStyle(.plain)
            }

            if isWordMode {
                WatchWordFlowLayout(spacing: 4) {
                    ForEach(block.words) { word in
                        let isWordSelected = selectedWordIDs.contains(word.id)
                        Button {
                            if isWordSelected {
                                selectedWordIDs.remove(word.id)
                            } else {
                                selectedWordIDs.insert(word.id)
                            }
                            WKInterfaceDevice.current().play(.click)
                        } label: {
                            Text(attributedWord(word, blockFlags: block.blockFlags))
                                .font(.caption)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(
                                    isWordSelected ? Color.accentColor.opacity(0.42) : Color.white.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(isWordSelected ? Color.accentColor : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 5) {
                    if case .task = block.style {
                        Image(systemName: "circle")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                            .padding(.top, 2)
                    }
                    Text(attributedBlockPreview(block))
                        .font(blockPreviewFont(for: block.style))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    selectedBlockID = block.id
                }
            }
        }
        .padding(7)
        .background(Color.white.opacity(isSelected ? 0.13 : 0.06), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.accentColor.opacity(0.75) : Color.clear, lineWidth: 1)
        )
    }

    private var formattingMiniToolbar: some View {
        let block = activeBlock
        let targetID = block?.id
        let isWordMode = (targetID != nil && wordSelectionBlockID == targetID)
        let activeWords: Set<UUID> = isWordMode ? selectedWordIDs : []

        let hasBold = isFlagHighlighted(.bold, in: block, selectedWordIDs: activeWords)
        let hasItalic = isFlagHighlighted(.italic, in: block, selectedWordIDs: activeWords)
        let hasStrike = isFlagHighlighted(.strikethrough, in: block, selectedWordIDs: activeWords)
        let isTask = block?.style.isTask ?? false

        return HStack(spacing: 4) {
            toolbarButton(
                title: block?.style.toolbarBadgeLabel ?? "H",
                isActive: block?.style.isHeading ?? false
            ) {
                guard let id = targetID else { return }
                composer.cycleHeading(blockID: id)
            }

            toolbarButton(title: "B", isActive: hasBold, bold: true) {
                guard let id = targetID else { return }
                composer.toggleFormat(.bold, blockID: id, selectedWordIDs: activeWords)
            }

            toolbarButton(title: "I", isActive: hasItalic, italic: true) {
                guard let id = targetID else { return }
                composer.toggleFormat(.italic, blockID: id, selectedWordIDs: activeWords)
            }

            toolbarButton(title: "S", isActive: hasStrike, strikethrough: true) {
                guard let id = targetID else { return }
                composer.toggleFormat(.strikethrough, blockID: id, selectedWordIDs: activeWords)
            }

            Button {
                guard let id = targetID else { return }
                composer.toggleTask(blockID: id)
                WKInterfaceDevice.current().play(.click)
            } label: {
                Image(systemName: isTask ? "checkmark.square.fill" : "checkmark.square")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .background(isTask ? Color.accentColor : Color.white.opacity(0.14), in: Capsule())
                    .foregroundStyle(isTask ? .white : .primary)
            }
            .buttonStyle(.plain)
            .disabled(targetID == nil)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.horizontal, 2)
    }

    private func toolbarButton(
        title: String,
        isActive: Bool,
        bold: Bool = false,
        italic: Bool = false,
        strikethrough: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            action()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: bold ? .heavy : .semibold))
                .italic(italic)
                .strikethrough(strikethrough)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(isActive ? Color.accentColor : Color.white.opacity(0.14), in: Capsule())
                .foregroundStyle(isActive ? .white : .primary)
        }
        .buttonStyle(.plain)
        .disabled(activeBlockID == nil)
    }

    private func isFlagHighlighted(
        _ flag: WatchInlineFormatFlags,
        in block: WatchComposerBlock?,
        selectedWordIDs: Set<UUID>
    ) -> Bool {
        guard let block else { return false }
        if selectedWordIDs.isEmpty {
            return block.blockFlags.contains(flag)
        }
        let matching = block.words.filter { selectedWordIDs.contains($0.id) }
        guard !matching.isEmpty else { return false }
        return matching.allSatisfy { block.effectiveFlags(for: $0).contains(flag) }
    }

    private func saveNote() {
        let markdown = composer.renderMarkdown()
        guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let title = composer.suggestedTitle()
        sessionManager.sendDictatedNote(
            destination: destination,
            suggestedTitle: title,
            markdownBody: markdown
        )
        WKInterfaceDevice.current().play(.success)
        dismiss()
    }

    private func blockTagLabel(for style: WatchBlockStyle) -> String {
        switch style {
        case .body: return "Body"
        case .heading1: return "H1"
        case .heading2: return "H2"
        case .heading3: return "H3"
        case .task: return "Task"
        }
    }

    private func blockPreviewFont(for style: WatchBlockStyle) -> Font {
        switch style {
        case .heading1: return .headline.weight(.bold)
        case .heading2: return .subheadline.weight(.bold)
        case .heading3: return .footnote.weight(.semibold)
        default: return .callout
        }
    }

    private func attributedWord(_ word: WatchComposerWord, blockFlags: WatchInlineFormatFlags) -> AttributedString {
        var attr = AttributedString(word.text)
        let flags = blockFlags.union(word.flags)
        var intent: InlinePresentationIntent = []
        if flags.contains(.bold) { intent.insert(.stronglyEmphasized) }
        if flags.contains(.italic) { intent.insert(.emphasized) }
        if !intent.isEmpty {
            attr.inlinePresentationIntent = intent
        }
        if flags.contains(.strikethrough) {
            attr.strikethroughStyle = .single
        }
        return attr
    }

    private func attributedBlockPreview(_ block: WatchComposerBlock) -> AttributedString {
        var combined = AttributedString()
        for (idx, word) in block.words.enumerated() {
            if idx > 0 { combined.append(AttributedString(" ")) }
            combined.append(attributedWord(word, blockFlags: block.blockFlags))
        }
        return combined
    }
}

private struct WatchWordFlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 160
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
