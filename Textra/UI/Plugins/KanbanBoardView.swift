import SwiftUI

/// Interactive Markdown-backed Kanban board view (`kanban-plugin: board`).
struct KanbanBoardView: View {
    @Binding var content: String
    let palette: TextraThemePalette
    let settings: AppSettings
    let onOpenWikilink: (String) -> Void

    @State private var board: KanbanBoard = KanbanBoard()
    @State private var lastCommittedMarkdown: String = ""
    @State private var draftCardTextByColumn: [UUID: String] = [:]
    @State private var newColumnTitle: String = ""
    @State private var isAddingColumn: Bool = false
    @State private var editingCardID: UUID?
    @State private var editingCardText: String = ""
    @State private var editingColumnID: UUID?
    @State private var editingColumnTitle: String = ""

    var body: some View {
        VStack(spacing: 0) {
            boardHeader
            Divider()

            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(board.columns) { column in
                        columnView(column)
                    }
                    addColumnSlot
                }
                #if os(iOS)
                .padding(16)
                .padding(.bottom, 86)
                #else
                .padding(18)
                #endif
            }
        }
        .background(palette.editorBackground)
        .onAppear {
            syncFromMarkdown(content)
        }
        .onChange(of: content) { _, newValue in
            if newValue != lastCommittedMarkdown {
                syncFromMarkdown(newValue)
            }
        }
    }

    private var boardHeader: some View {
        HStack(spacing: 12) {
            Label("plugins.kanban.title", systemImage: "rectangle.split.3x1")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primaryText)

            let totalCards = board.columns.reduce(0) { $0 + $1.cards.count }
            let completedCards = board.columns.reduce(0) { $0 + $1.cards.filter(\.isCompleted).count }
            Text(L10n.fmt("kanban.columnsDone", "\(board.columns.count)", "\(completedCards)", "\(totalCards)"))
                .font(.caption)
                .foregroundStyle(palette.secondaryText)

            Spacer()

            #if os(macOS)
            Text("kanban.dragCardsBetweenColumns")
                .font(.caption)
                .foregroundStyle(palette.secondaryText)
            #endif
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.6))
    }

    private func columnView(_ column: KanbanColumn) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if editingColumnID == column.id {
                    TextField("kanban.columnTitle", text: $editingColumnTitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline.weight(.semibold))
                        .onSubmit {
                            KanbanEngine.renameColumn(columnID: column.id, title: editingColumnTitle, in: &board)
                            editingColumnID = nil
                            commitBoard()
                        }
                } else {
                    Text(column.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                        .onTapGesture(count: 2) {
                            editingColumnID = column.id
                            editingColumnTitle = column.title
                        }
                }

                Text(verbatim: "\(column.cards.count)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(palette.border.opacity(0.28), in: Capsule())

                Spacer()

                Menu {
                    Button("kanban.renameColumn") {
                        editingColumnID = column.id
                        editingColumnTitle = column.title
                    }
                    if board.columns.count > 1 {
                        Button("kanban.deleteColumn", role: .destructive) {
                            KanbanEngine.deleteColumn(columnID: column.id, in: &board)
                            commitBoard()
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .textraBorderlessMenuStyle()
            }

            VStack(spacing: 8) {
                ForEach(column.cards) { card in
                    cardView(card, columnID: column.id)
                }
            }

            // Quick add card row.
            HStack(spacing: 6) {
                TextField(
                    "Add card...",
                    text: Binding(
                        get: { draftCardTextByColumn[column.id] ?? "" },
                        set: { draftCardTextByColumn[column.id] = $0 }
                    )
                )
                .textFieldStyle(.plain)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(palette.editorBackground.opacity(0.85), in: RoundedRectangle(cornerRadius: 7))
                .onSubmit {
                    submitNewCard(in: column.id)
                }

                Button {
                    submitNewCard(in: column.id)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(palette.accent)
                }
                .buttonStyle(.plain)
                .disabled((draftCardTextByColumn[column.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 2)
        }
        .padding(12)
        .frame(width: 280, alignment: .topLeading)
        .textraSurface(settings: settings, cornerRadius: 12, interactive: false)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(palette.border.opacity(0.35), lineWidth: 1)
        )
        .dropDestination(for: String.self) { items, _ in
            guard let idString = items.first,
                  let cardUUID = UUID(uuidString: idString)
            else { return false }
            KanbanEngine.moveCard(cardID: cardUUID, toColumnID: column.id, in: &board)
            commitBoard()
            return true
        }
    }

    private func cardView(_ card: KanbanCard, columnID: UUID) -> some View {
        let split = KanbanEngine.splitDisplayBodyAndTrailingTags(from: card.title)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    KanbanEngine.toggleCard(cardID: card.id, in: &board)
                    commitBoard()
                } label: {
                    Image(systemName: card.isCompleted ? "checkmark.square.fill" : "square")
                        .foregroundStyle(card.isCompleted ? palette.accent : palette.secondaryText)
                }
                .buttonStyle(.plain)
                .padding(.top, 1)

                if editingCardID == card.id {
                    TextField("kanban.cardTitle", text: $editingCardText)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)
                        .onSubmit {
                            KanbanEngine.updateCardTitle(cardID: card.id, title: editingCardText, in: &board)
                            editingCardID = nil
                            commitBoard()
                        }
                } else if !split.displayBody.isEmpty {
                    InlineRichTextView(
                        inlines: MarkdownParser.parseInlines(split.displayBody, syntax: settings.syntaxExtensions),
                        palette: palette,
                        baseFont: .subheadline,
                        strikethroughOverride: card.isCompleted,
                        onOpenWikilink: { ref in
                            onOpenWikilink(ref.target)
                        }
                    )
                    .opacity(card.isCompleted ? 0.65 : 1.0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        startEditingCard(card)
                    }
                } else {
                    Spacer(minLength: 0)
                }

                Menu {
                    Button("kanban.editCard") {
                        startEditingCard(card)
                    }
                    Menu("kanban.moveToColumn") {
                        ForEach(board.columns.filter { $0.id != columnID }) { targetCol in
                            Button(targetCol.title) {
                                KanbanEngine.moveCard(cardID: card.id, toColumnID: targetCol.id, in: &board)
                                commitBoard()
                            }
                        }
                    }
                    Divider()
                    Button("kanban.deleteCard", role: .destructive) {
                        KanbanEngine.deleteCard(cardID: card.id, in: &board)
                        commitBoard()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                .textraBorderlessMenuStyle()
            }

            if !split.trailingTags.isEmpty {
                KanbanTagFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(split.trailingTags, id: \.self) { tag in
                        Text(verbatim: "#\(tag)")
                            .font(.caption2)
                            .lineLimit(1)
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.accent.opacity(0.12), in: Capsule())
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    startEditingCard(card)
                }
            }
        }
        .padding(10)
        .background(palette.editorBackground.opacity(0.95), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(palette.border.opacity(0.3), lineWidth: 1)
        )
        .draggable(card.id.uuidString)
    }

    private func startEditingCard(_ card: KanbanCard) {
        editingCardID = card.id
        editingCardText = card.title
    }

    private var addColumnSlot: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isAddingColumn {
                TextField("kanban.columnName", text: $newColumnTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        commitNewColumn()
                    }
                HStack {
                    Button("canvas.add") {
                        commitNewColumn()
                    }
                    .buttonStyle(.borderedProminent)
                    Button("common.cancel") {
                        isAddingColumn = false
                        newColumnTitle = ""
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                Button {
                    isAddingColumn = true
                } label: {
                    Label("kanban.addColumn", systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .frame(width: 240)
        .background(palette.sidebarBackground.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
    }

    private func submitNewCard(in columnID: UUID) {
        let text = draftCardTextByColumn[columnID] ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        KanbanEngine.addCard(title: text, toColumnID: columnID, in: &board)
        draftCardTextByColumn[columnID] = ""
        commitBoard()
    }

    private func commitNewColumn() {
        KanbanEngine.addColumn(title: newColumnTitle, in: &board)
        newColumnTitle = ""
        isAddingColumn = false
        commitBoard()
    }

    private func syncFromMarkdown(_ markdown: String) {
        lastCommittedMarkdown = markdown
        board = KanbanEngine.parse(markdown)
    }

    private func commitBoard() {
        let serialized = KanbanEngine.serialize(board)
        lastCommittedMarkdown = serialized
        content = serialized
    }
}

/// Wrapping horizontal flow layout for Kanban tag capsules (Swift 6 safe).
private struct KanbanTagFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    nonisolated func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let itemProposal = maxWidth.isFinite ? ProposedViewSize(width: maxWidth, height: nil) : .unspecified

        var currentRowWidth: CGFloat = 0
        var currentRowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0
        var totalHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(itemProposal)
            if currentRowWidth > 0 && currentRowWidth + horizontalSpacing + size.width > maxWidth {
                totalWidth = max(totalWidth, currentRowWidth)
                totalHeight += currentRowHeight + verticalSpacing
                currentRowWidth = size.width
                currentRowHeight = size.height
            } else {
                if currentRowWidth > 0 {
                    currentRowWidth += horizontalSpacing
                }
                currentRowWidth += size.width
                currentRowHeight = max(currentRowHeight, size.height)
            }
        }

        totalWidth = max(totalWidth, currentRowWidth)
        totalHeight += currentRowHeight
        return CGSize(width: maxWidth.isFinite ? maxWidth : totalWidth, height: totalHeight)
    }

    nonisolated func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let maxWidth = bounds.width
        let itemProposal = maxWidth.isFinite ? ProposedViewSize(width: maxWidth, height: nil) : .unspecified

        var x = bounds.minX
        var y = bounds.minY
        var currentRowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(itemProposal)
            if x > bounds.minX && (x - bounds.minX) + size.width > maxWidth {
                x = bounds.minX
                y += currentRowHeight + verticalSpacing
                currentRowHeight = 0
            }

            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            x += size.width + horizontalSpacing
            currentRowHeight = max(currentRowHeight, size.height)
        }
    }
}
