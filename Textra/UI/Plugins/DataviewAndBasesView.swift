//
//  DataviewAndBasesView.swift
//  Textra
//
//  Live Dataview query block renderer (```dataview) for ReadingView plus the
//  full Folder Database ("Bases") Table and Card Gallery view.
//

import SwiftUI

/// Renders an embedded ```dataview block inside ReadingView with a Source toggle.
public struct DataviewQueryBlockView: View {
    public let source: String
    public let entries: [IndexedNoteEntry]
    public let palette: TextraThemePalette
    public let onOpenNote: (String) -> Void
    public let onToggleTask: (VaultTask) -> Void

    @State private var showSource = false

    public init(
        source: String,
        entries: [IndexedNoteEntry],
        palette: TextraThemePalette,
        onOpenNote: @escaping (String) -> Void,
        onToggleTask: @escaping (VaultTask) -> Void
    ) {
        self.source = source
        self.entries = entries
        self.palette = palette
        self.onOpenNote = onOpenNote
        self.onToggleTask = onToggleTask
    }

    public var body: some View {
        let parsed = DataviewEngine.parseQuery(source)

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("dataview.dataview", systemImage: "tablecells")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.accent)
                Spacer()
                Button(showSource ? L10n.tr("dataview.results") : L10n.tr("dataview.query")) {
                    showSource.toggle()
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(palette.border.opacity(0.45))

            if showSource {
                Text(source)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
            } else if let query = parsed {
                let result = DataviewEngine.evaluate(query, entries: entries)
                dataviewResultView(result)
                    .padding(12)
            } else {
                Text("dataview.couldNotParseDataview")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(12)
            }
        }
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.border, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func dataviewResultView(_ result: DataviewResult) -> some View {
        switch result {
        case .table(let headers, let rows):
            if rows.isEmpty {
                Text("dataview.noMatchingNotes")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                        GridRow {
                            ForEach(headers, id: \.self) { header in
                                Text(header)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.secondaryText)
                            }
                        }
                        Divider()
                        ForEach(rows) { row in
                            GridRow {
                                Button(row.title) {
                                    onOpenNote(row.relativePath)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(palette.wikilink)
                                .font(.caption.weight(.medium))

                                ForEach(Array(row.cells.enumerated()), id: \.offset) { _, cell in
                                    Text(cell)
                                        .font(.caption)
                                        .foregroundStyle(palette.primaryText)
                                }
                            }
                        }
                    }
                }
            }

        case .list(let items):
            if items.isEmpty {
                Text("dataview.noMatchingNotes")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items) { item in
                        HStack(spacing: 6) {
                            Text("reading.label").foregroundStyle(palette.accent)
                            Button(item.title) {
                                onOpenNote(item.relativePath)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(palette.wikilink)
                            if let extra = item.extraValue, !extra.isEmpty {
                                Text(verbatim: "— \(extra)")
                                    .font(.caption)
                                    .foregroundStyle(palette.secondaryText)
                            }
                        }
                        .font(.subheadline)
                    }
                }
            }

        case .tasks(let items):
            if items.isEmpty {
                Text("dataview.noMatchingTasks")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items) { task in
                        HStack(spacing: 8) {
                            Button {
                                onToggleTask(task)
                            } label: {
                                Image(systemName: task.isCompleted ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(task.isCompleted ? palette.accent : palette.secondaryText)
                            }
                            .buttonStyle(.plain)

                            Text(task.cleanText)
                                .font(.subheadline)
                                .strikethrough(task.isCompleted)
                                .foregroundStyle(task.isCompleted ? palette.secondaryText : palette.primaryText)

                            Spacer()

                            Button(task.noteTitle) {
                                onOpenNote(task.relativePath)
                            }
                            .buttonStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(palette.wikilink)
                        }
                    }
                }
            }
        }
    }
}

/// Full-pane Bases Folder Database view supporting Table and Card Gallery layouts.
public struct BasesView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette
    @State public var selectedFolder: String

    @State private var layoutMode: BaseLayoutMode = .table
    @State private var filterText = ""
    @State private var sortColumn = "title"
    @State private var sortAscending = true

    private enum BaseLayoutMode: String, CaseIterable, Identifiable {
        case table = "Table"
        case gallery = "Gallery"
        var id: String { rawValue }
    }

    public init(workspace: WorkspaceState, palette: TextraThemePalette, initialFolder: String?) {
        self.workspace = workspace
        self.palette = palette
        self._selectedFolder = State(initialValue: initialFolder ?? "")
    }

    public var body: some View {
        let entries = Array(workspace.vaultManager.linkIndex.entriesByPath.values)
        let built = DataviewEngine.buildBaseRows(
            folderFilter: selectedFolder.isEmpty ? nil : selectedFolder,
            entries: entries
        )
        let folders = availableFolders(from: entries)
        let filteredRows = applyFilterAndSort(rows: built.rows)

        VStack(spacing: 0) {
            basesToolbar(folders: folders, rowCount: filteredRows.count)
            Divider()

            if filteredRows.isEmpty {
                ContentUnavailableView(
                    "No Notes Found",
                    systemImage: "tablecells",
                    description: Text("dataview.addNotesOrAdjust")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if layoutMode == .table {
                tableView(columns: built.columns, rows: filteredRows)
            } else {
                galleryView(columns: built.columns, rows: filteredRows)
            }
        }
        .background {
            palette.editorBackground.ignoresSafeArea()
        }
    }

    private func basesToolbar(folders: [String], rowCount: Int) -> some View {
        #if os(iOS)
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("dataview.filterRows", text: $filterText)
                    .textFieldStyle(.roundedBorder)

                Picker("dataview.layout", selection: $layoutMode) {
                    ForEach(BaseLayoutMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 132)
            }

            HStack(spacing: 8) {
                Picker("mcp.folder", selection: $selectedFolder) {
                    Text("dataview.allVaultNotes").tag("")
                    ForEach(folders, id: \.self) { folder in
                        Text(folder).tag(folder)
                    }
                }
                .labelsHidden()

                Spacer()

                Text(L10n.fmt("dataview.notes", "\(rowCount)"))
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.85))
        #else
        HStack(spacing: 10) {
            Label("plugins.bases.title", systemImage: "tablecells")
                .font(.headline)

            Picker("mcp.folder", selection: $selectedFolder) {
                Text("dataview.allVaultNotes").tag("")
                ForEach(folders, id: \.self) { folder in
                    Text(folder).tag(folder)
                }
            }
            .frame(width: 170)

            TextField("dataview.filterRows", text: $filterText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)

            Picker("dataview.layout", selection: $layoutMode) {
                ForEach(BaseLayoutMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 150)

            Text(L10n.fmt("dataview.notes", "\(rowCount)"))
                .font(.caption)
                .foregroundStyle(palette.secondaryText)

            Spacer()

            Button {
                workspace.centerMode = .editor
            } label: {
                Label("common.close", systemImage: "xmark")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(palette.sidebarBackground.opacity(0.75))
        #endif
    }

    private func tableView(columns: [String], rows: [BaseNoteRow]) -> some View {
        ScrollView([.horizontal, .vertical]) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    sortableHeader("Note", key: "title")
                    Text("mcp.folder")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)
                    Text("sidebar.tags")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)
                    ForEach(columns, id: \.self) { col in
                        sortableHeader(col, key: col)
                    }
                }
                .padding(.bottom, 4)

                Divider()

                ForEach(rows) { row in
                    GridRow {
                        Button(row.title) {
                            workspace.openNote(relativePath: row.relativePath)
                            workspace.centerMode = .editor
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.wikilink)
                        .font(.subheadline.weight(.medium))

                        Text(row.folder)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)

                        Text(row.tags.map { "#\($0)" }.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(palette.accent)
                            .lineLimit(1)

                        ForEach(columns, id: \.self) { col in
                            Text(row.properties[col] ?? "—")
                                .font(.caption)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                        }
                    }
                    Divider()
                }
            }
            #if os(iOS)
            .padding(14)
            .padding(.bottom, 86)
            #else
            .padding(18)
            #endif
        }
    }

    private func galleryView(columns: [String], rows: [BaseNoteRow]) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                ForEach(rows) { row in
                    Button {
                        workspace.openNote(relativePath: row.relativePath)
                        workspace.centerMode = .editor
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "doc.text")
                                    .foregroundStyle(palette.accent)
                                Text(row.title)
                                    .font(.headline)
                                    .foregroundStyle(palette.primaryText)
                                    .lineLimit(1)
                            }

                            Text(row.folder)
                                .font(.caption2)
                                .foregroundStyle(palette.secondaryText)

                            if !row.tags.isEmpty {
                                Text(row.tags.prefix(4).map { "#\($0)" }.joined(separator: " "))
                                    .font(.caption2)
                                    .foregroundStyle(palette.accent)
                                    .lineLimit(1)
                            }

                            Divider()

                            ForEach(columns.prefix(4), id: \.self) { col in
                                if let val = row.properties[col], !val.isEmpty {
                                    HStack {
                                        Text(col)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(palette.secondaryText)
                                        Spacer()
                                        Text(val)
                                            .font(.caption2)
                                            .foregroundStyle(palette.primaryText)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(palette.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            #if os(iOS)
            .padding(14)
            .padding(.bottom, 86)
            #else
            .padding(18)
            #endif
        }
    }

    private func sortableHeader(_ title: String, key: String) -> some View {
        Button {
            if sortColumn == key {
                sortAscending.toggle()
            } else {
                sortColumn = key
                sortAscending = true
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if sortColumn == key {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9))
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(sortColumn == key ? palette.accent : palette.secondaryText)
        }
        .buttonStyle(.plain)
    }

    private func availableFolders(from entries: [IndexedNoteEntry]) -> [String] {
        let folders = Set(entries.map { ($0.relativePath as NSString).deletingLastPathComponent }.filter { !$0.isEmpty })
        return folders.sorted()
    }

    private func applyFilterAndSort(rows: [BaseNoteRow]) -> [BaseNoteRow] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = q.isEmpty ? rows : rows.filter { row in
            row.title.localizedCaseInsensitiveContains(q)
                || row.properties.values.contains { $0.localizedCaseInsensitiveContains(q) }
                || row.tags.contains { $0.localizedCaseInsensitiveContains(q) }
        }
        return filtered.sorted { lhs, rhs in
            let lv = sortColumn == "title" ? lhs.title : (lhs.properties[sortColumn] ?? "")
            let rv = sortColumn == "title" ? rhs.title : (rhs.properties[sortColumn] ?? "")
            let cmp = lv.localizedStandardCompare(rv)
            return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
        }
    }
}
