import SwiftUI

/// Interactive hierarchical Outliner view with indent/outdent, subtree moves, and Branch Zoom (Hoist).
struct OutlinerView: View {
    @Binding var content: String
    @Binding var lineRange: ClosedRange<Int>
    let palette: TextraThemePalette
    let settings: AppSettings

    @State private var items: [OutlineItem] = []
    @State private var lastCommittedMarkdown: String = ""
    @State private var zoomedItemID: UUID?
    @State private var hoveredItemID: UUID?
    @State private var listFormat: OutlinerTablesOutputFormat = .markdown
    @State private var isOrderedHTML: Bool = false

    private var visibleRange: Range<Int> {
        guard let zoomedID = zoomedItemID,
              let zoomIdx = items.firstIndex(where: { $0.id == zoomedID }),
              let subRange = OutlinerEngine.subtreeRange(forIndex: zoomIdx, in: items)
        else {
            return items.indices
        }
        return subRange.lowerBound..<(subRange.upperBound + 1)
    }

    private var baseIndentOffset: Int {
        guard let zoomedID = zoomedItemID,
              let zoomIdx = items.firstIndex(where: { $0.id == zoomedID })
        else { return 0 }
        return items[zoomIdx].indentLevel
    }

    var body: some View {
        VStack(spacing: 0) {
            outlinerToolbar
            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(visibleRange), id: \.self) { index in
                        if items.indices.contains(index) {
                            outlineRow(at: index)
                        }
                    }

                    Button {
                        let newIndex = OutlinerEngine.addSibling(after: max(0, visibleRange.upperBound - 1), in: &items)
                        if items.indices.contains(newIndex), zoomedItemID != nil {
                            items[newIndex].indentLevel = max(items[newIndex].indentLevel, baseIndentOffset + 1)
                        }
                        commitItems()
                    } label: {
                        Label("outliner.addBullet", systemImage: "plus.circle")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, 8)
                    .padding(.leading, 12)
                }
                .padding(20)
                .frame(maxWidth: settings.editorMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .background(palette.editorBackground)
        .onAppear { syncFromMarkdown(content) }
        .onChange(of: content) { _, newValue in
            if newValue != lastCommittedMarkdown {
                syncFromMarkdown(newValue)
            }
        }
    }

    private var outlinerToolbar: some View {
        HStack(spacing: 10) {
            Label("plugins.outliner.title", systemImage: "list.bullet.indent")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primaryText)

            if let zoomedID = zoomedItemID,
               let zoomIdx = items.firstIndex(where: { $0.id == zoomedID })
            {
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)

                Text(items[zoomIdx].text.isEmpty ? "Zoomed Branch" : items[zoomIdx].text)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)

                Button("outliner.exitZoom") {
                    zoomedItemID = nil
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Spacer()

            Picker("outliner.outputFormat", selection: $listFormat) {
                Text(verbatim: "MD").tag(OutlinerTablesOutputFormat.markdown)
                Text(verbatim: "HTML").tag(OutlinerTablesOutputFormat.html)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 112)
            .onChange(of: listFormat) { _, _ in
                commitItems()
            }

            Text(L10n.fmt("outliner.bullets", "\(items.count)"))
                .font(.caption)
                .foregroundStyle(palette.secondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.55))
    }

    private func outlineRow(at index: Int) -> some View {
        let item = items[index]
        let visualDepth = max(0, item.indentLevel - baseIndentOffset)

        return HStack(spacing: 8) {
            Spacer()
                .frame(width: CGFloat(visualDepth) * 24)

            // Zoom / bullet glyph.
            Button {
                zoomedItemID = (zoomedItemID == item.id) ? nil : item.id
            } label: {
                ZStack {
                    if zoomedItemID == item.id {
                        Circle()
                            .stroke(palette.accent, lineWidth: 2)
                            .frame(width: 12, height: 12)
                    }
                    Circle()
                        .fill(hasChildren(at: index) ? palette.accent : palette.secondaryText.opacity(0.65))
                        .frame(width: 6, height: 6)
                }
                .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .help("outliner.clickBulletToZoom")

            if item.isTask {
                Button {
                    OutlinerEngine.toggleTask(at: index, in: &items)
                    commitItems()
                } label: {
                    Image(systemName: item.isCompleted ? "checkmark.square.fill" : "square")
                        .foregroundStyle(item.isCompleted ? palette.accent : palette.secondaryText)
                }
                .buttonStyle(.plain)
            }

            TextField(
                "Bullet text...",
                text: Binding(
                    get: { items.indices.contains(index) ? items[index].text : "" },
                    set: { newText in
                        guard items.indices.contains(index) else { return }
                        items[index].text = newText
                        commitItems()
                    }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: settings.editorFontSize))
            .strikethrough(item.isTask && item.isCompleted)
            .foregroundStyle(item.isTask && item.isCompleted ? palette.secondaryText : palette.primaryText)
            .onSubmit {
                _ = OutlinerEngine.addSibling(after: index, in: &items)
                commitItems()
            }

            if hoveredItemID == item.id {
                HStack(spacing: 4) {
                    iconButton("decrease.indent", help: "Outdent") {
                        if OutlinerEngine.outdentItem(at: index, in: &items) {
                            commitItems()
                        }
                    }
                    iconButton("increase.indent", help: "Indent") {
                        if OutlinerEngine.indentItem(at: index, in: &items) {
                            commitItems()
                        }
                    }
                    iconButton("arrow.up", help: "Move Subtree Up") {
                        if OutlinerEngine.moveSubtree(at: index, direction: -1, in: &items) != nil {
                            commitItems()
                        }
                    }
                    iconButton("arrow.down", help: "Move Subtree Down") {
                        if OutlinerEngine.moveSubtree(at: index, direction: 1, in: &items) != nil {
                            commitItems()
                        }
                    }
                    iconButton(
                        item.isTask ? "checklist.checked" : "checklist",
                        help: item.isTask ? "Remove Checkbox" : "Convert to Checkbox",
                        tint: item.isTask ? palette.accent : palette.secondaryText
                    ) {
                        OutlinerEngine.toggleTaskMode(at: index, in: &items)
                        commitItems()
                    }
                    iconButton("plus.square.on.square", help: "Add Child") {
                        _ = OutlinerEngine.addChild(under: index, in: &items)
                        commitItems()
                    }
                    if items.count > 1 {
                        iconButton("trash", help: "Delete Bullet") {
                            if zoomedItemID == item.id { zoomedItemID = nil }
                            items.remove(at: index)
                            commitItems()
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(hoveredItemID == item.id ? palette.sidebarBackground.opacity(0.6) : Color.clear)
        )
        .onHover { hovering in
            hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
        }
    }

    private func iconButton(
        _ systemImage: String,
        help: String,
        tint: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.caption)
                .foregroundStyle(tint ?? palette.secondaryText)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func hasChildren(at index: Int) -> Bool {
        guard items.indices.contains(index), items.indices.contains(index + 1) else { return false }
        return items[index + 1].indentLevel > items[index].indentLevel
    }

    private func syncFromMarkdown(_ markdown: String) {
        lastCommittedMarkdown = markdown
        if let extracted = OutlinerEngine.extractList(from: markdown, atLine: lineRange.lowerBound) {
            lineRange = extracted.startLine...extracted.endLine
            items = extracted.items
            listFormat = extracted.outputFormat
            isOrderedHTML = extracted.isOrderedHTML
        } else {
            let lines = markdown.components(separatedBy: .newlines)
            listFormat = settings.outlinerTablesOutputFormat
            isOrderedHTML = false
            if lineRange.lowerBound >= 0,
               lineRange.upperBound < lines.count,
               lineRange.lowerBound <= lineRange.upperBound
            {
                let parsed = Array(lines[lineRange]).compactMap { OutlinerEngine.parseListLine($0) }
                items = parsed.isEmpty ? [OutlineItem(indentLevel: 0, text: "")] : parsed
            } else {
                items = [OutlineItem(indentLevel: 0, text: "")]
            }
        }
        if let zoomed = zoomedItemID, !items.contains(where: { $0.id == zoomed }) {
            zoomedItemID = nil
        }
    }

    private func commitItems() {
        let result = OutlinerEngine.replaceList(
            in: content,
            startLine: lineRange.lowerBound,
            endLine: lineRange.upperBound,
            with: items,
            outputFormat: listFormat,
            orderedHTML: isOrderedHTML
        )
        lineRange = result.newRange
        lastCommittedMarkdown = result.updatedMarkdown
        content = result.updatedMarkdown
    }
}
