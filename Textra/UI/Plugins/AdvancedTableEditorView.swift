import SwiftUI

/// Visual spreadsheet-style Markdown table editor with formula evaluation (`=SUM`, `=AVG`, `=MIN`, `=MAX`, `=COUNT`).
struct AdvancedTableEditorView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var table: EditableMarkdownTable
    let palette: TextraThemePalette
    let onApply: (EditableMarkdownTable) -> Void

    init(
        initialTable: EditableMarkdownTable,
        palette: TextraThemePalette,
        onApply: @escaping (EditableMarkdownTable) -> Void
    ) {
        _table = State(initialValue: initialTable)
        self.palette = palette
        self.onApply = onApply
    }

    var body: some View {
        #if os(iOS)
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button {
                        addColumn()
                    } label: {
                        Label("+ Column", systemImage: "plus.rectangle.portrait")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        addRow()
                    } label: {
                        Label("+ Row", systemImage: "plus.rectangle")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Picker("table.outputFormat", selection: $table.outputFormat) {
                        ForEach(OutlinerTablesOutputFormat.allCases) { format in
                            Text(format.displayTitle).tag(format)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 132)

                    Text(verbatim: "\(table.headers.count)×\(table.rows.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.secondaryText)
                }

                Text("table.formulasSUMABOVEAVG")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                tableGridScrollView(columnWidth: 124)
            }
            .padding(14)
            .background(palette.editorBackground)
            .navigationTitle(L10n.tr("table.advancedTableEditor"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("table.applyTable") {
                        onApply(table)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .tint(palette.accent)
        #else
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("table.advancedTableEditor", systemImage: "tablecells.badge.ellipsis")
                    .font(.headline)
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Picker("table.outputFormat", selection: $table.outputFormat) {
                    ForEach(OutlinerTablesOutputFormat.allCases) { format in
                        Text(format.displayTitle).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)

                Button {
                    addColumn()
                } label: {
                    Text(verbatim: "+ Column")
                }
                .buttonStyle(.bordered)
                Button {
                    addRow()
                } label: {
                    Text(verbatim: "+ Row")
                }
                .buttonStyle(.bordered)
            }

            Text("table.formulasSUMABOVEAVG")
                .font(.caption)
                .foregroundStyle(palette.secondaryText)

            tableGridScrollView(columnWidth: 145)

            HStack {
                Spacer()
                Button("common.cancel") { dismiss() }
                    .buttonStyle(.bordered)
                Button("table.applyTable") {
                    onApply(table)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(minWidth: 660, minHeight: 460)
        .background(palette.editorBackground)
        #endif
    }

    private func tableGridScrollView(columnWidth: CGFloat) -> some View {
        ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 6) {
                // Header & alignment row.
                HStack(spacing: 6) {
                    Text(verbatim: "#")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 24)

                    ForEach(table.headers.indices, id: \.self) { colIdx in
                        VStack(spacing: 4) {
                            HStack(spacing: 4) {
                                Text(columnLetter(colIdx))
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(palette.accent)
                                Spacer()
                                Button {
                                    cycleAlignment(colIdx)
                                } label: {
                                    Image(systemName: alignmentIcon(for: colIdx))
                                        .font(.caption2)
                                }
                                .buttonStyle(.plain)
                                .help("table.cycleColumnAlignment")

                                if table.headers.count > 1 {
                                    Button {
                                        removeColumn(colIdx)
                                    } label: {
                                        Image(systemName: "xmark.circle")
                                            .font(.caption2)
                                            .foregroundStyle(.red.opacity(0.8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            TextField(
                                "Header",
                                text: Binding(
                                    get: { table.headers[colIdx] },
                                    set: { table.headers[colIdx] = $0 }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .font(.subheadline.weight(.semibold))
                        }
                        .frame(width: columnWidth)
                    }
                }

                Divider()

                // Data rows.
                ForEach(table.rows.indices, id: \.self) { rowIdx in
                    HStack(alignment: .top, spacing: 6) {
                        VStack(spacing: 4) {
                            Text(verbatim: "\(rowIdx + 1)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(palette.secondaryText)
                            if table.rows.count > 1 {
                                Button {
                                    table.rows.remove(at: rowIdx)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption2)
                                        .foregroundStyle(.red.opacity(0.75))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(width: 24)

                        ForEach(table.headers.indices, id: \.self) { colIdx in
                            let rawValue = colIdx < table.rows[rowIdx].count ? table.rows[rowIdx][colIdx] : ""
                            let evaluated = AdvancedTablesEngine.evaluateCell(
                                rawValue,
                                rowIndex: rowIdx,
                                colIndex: colIdx,
                                rows: table.rows
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                TextField(
                                    "",
                                    text: Binding(
                                        get: {
                                            colIdx < table.rows[rowIdx].count ? table.rows[rowIdx][colIdx] : ""
                                        },
                                        set: { newVal in
                                            while table.rows[rowIdx].count <= colIdx {
                                                table.rows[rowIdx].append("")
                                            }
                                            table.rows[rowIdx][colIdx] = newVal
                                        }
                                    )
                                )
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.caption, design: rawValue.hasPrefix("=") ? .monospaced : .default))

                                if rawValue.trimmingCharacters(in: .whitespaces).hasPrefix("=") {
                                    Text(verbatim: "→ \(evaluated)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(palette.accent)
                                }
                            }
                            .frame(width: columnWidth)
                        }
                    }
                }
            }
            .padding(8)
        }
        .background(palette.sidebarBackground.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    private func addColumn() {
        let idx = table.headers.count + 1
        table.headers.append("Column \(idx)")
        table.alignments.append(.none)
        for r in table.rows.indices {
            table.rows[r].append("")
        }
    }

    private func removeColumn(_ colIdx: Int) {
        guard table.headers.count > 1, table.headers.indices.contains(colIdx) else { return }
        table.headers.remove(at: colIdx)
        if table.alignments.indices.contains(colIdx) {
            table.alignments.remove(at: colIdx)
        }
        for r in table.rows.indices where table.rows[r].indices.contains(colIdx) {
            table.rows[r].remove(at: colIdx)
        }
    }

    private func addRow() {
        table.rows.append(Array(repeating: "", count: table.headers.count))
    }

    private func cycleAlignment(_ colIdx: Int) {
        guard table.alignments.indices.contains(colIdx) else { return }
        switch table.alignments[colIdx] {
        case .none: table.alignments[colIdx] = .left
        case .left: table.alignments[colIdx] = .center
        case .center: table.alignments[colIdx] = .right
        case .right: table.alignments[colIdx] = .none
        }
    }

    private func alignmentIcon(for colIdx: Int) -> String {
        guard table.alignments.indices.contains(colIdx) else { return "text.alignleft" }
        switch table.alignments[colIdx] {
        case .left, .none: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .right: return "text.alignright"
        }
    }

    private func columnLetter(_ index: Int) -> String {
        var idx = index
        var result = ""
        repeat {
            let scalar = UnicodeScalar(65 + (idx % 26))!
            result = String(scalar) + result
            idx = (idx / 26) - 1
        } while idx >= 0
        return result
    }
}
