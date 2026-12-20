//
//  FileRecoveryView.swift
//  Textra
//
//  Modal browser for inspecting and restoring automatic local File Recovery snapshots,
//  including AI-originated MCP changes across Markdown notes, Canvas boards, and Sketches.
//

import SwiftUI

public enum RecoveryFilterMode: String, CaseIterable, Identifiable {
    case all
    case aiOnly

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .all: return "All Snapshots"
        case .aiOnly: return "AI Changes"
        }
    }
}

public struct FileRecoveryView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette

    @State private var filterMode: RecoveryFilterMode = .all
    @State private var selectedNotePath: String?
    @State private var selectedSnapshot: FileSnapshot?
    @State private var snapshotContent: String = ""
    @State private var diffSummary: (added: Int, removed: Int) = (0, 0)
    @State private var previewMode: RecoverySnapshotPreviewMode = .visual
    @Environment(\.dismiss) private var dismiss

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
    }

    public var body: some View {
        #if os(macOS)
        macOSBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    private var macOSBody: some View {
        let vaultID = workspace.vaultManager.activeVault?.id
        let allNotes = vaultID.map { workspace.vaultManager.recoveryStore.listNotesWithSnapshots(vaultID: $0) } ?? []
        let aiPaths = vaultID.map { workspace.vaultManager.recoveryStore.pathsWithAISnapshots(vaultID: $0) } ?? []
        let visibleNotes = filterMode == .aiOnly
            ? allNotes.filter { aiPaths.contains($0) }
            : allNotes

        let rawSnapshots = (vaultID != nil && selectedNotePath != nil)
            ? workspace.vaultManager.recoveryStore.listSnapshots(vaultID: vaultID!, relativePath: selectedNotePath!)
            : []
        let visibleSnapshots = filterMode == .aiOnly
            ? rawSnapshots.filter { $0.origin == .ai }
            : rawSnapshots

        return VStack(spacing: 0) {
            header
            Divider()

            if vaultID == nil {
                ContentUnavailableView("recovery.noActiveVault", systemImage: "clock.arrow.circlepath")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visibleNotes.isEmpty {
                ContentUnavailableView(
                    filterMode == .aiOnly ? "No AI Changes Recorded Yet" : "No Snapshots Yet",
                    systemImage: filterMode == .aiOnly ? "sparkles" : "clock.arrow.circlepath",
                    description: Text(
                        filterMode == .aiOnly
                            ? "Edits made by connected MCP agents will be captured automatically and tagged as AI."
                            : "Snapshots are captured automatically as you edit and before vault-wide replacements."
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    // Column 1: Files
                    List(visibleNotes, id: \.self, selection: $selectedNotePath) { path in
                        HStack(spacing: 6) {
                            Image(systemName: iconName(for: path))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(path)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            if aiPaths.contains(path) {
                                Text(verbatim: "AI")
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.purple.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.purple)
                            }
                        }
                    }
                    .frame(width: 230)

                    Divider()

                    // Column 2: Snapshots
                    List(visibleSnapshots, selection: $selectedSnapshot) { snap in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                if snap.origin == .ai {
                                    Label {
                                        Text(verbatim: "AI")
                                    } icon: {
                                        Image(systemName: "sparkles")
                                    }
                                    .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.purple.opacity(0.18), in: Capsule())
                                        .foregroundStyle(.purple)
                                }
                                Text(snap.capturedAt, style: .relative)
                                    .font(.caption.weight(.semibold))
                            }
                            Text(actionSubtitle(for: snap))
                                .font(.caption2)
                                .foregroundStyle(snap.origin == .ai ? .purple : .secondary)
                                .lineLimit(1)
                            Text(L10n.fmt("recovery.b", "\(snap.capturedAt.formatted(date: .abbreviated, time: .shortened))", "\(snap.byteSize)"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .tag(snap)
                    }
                    .frame(width: 240)

                    Divider()

                    // Column 3: Preview & Actions
                    snapshotPreviewPane
                }
            }
        }
        .frame(width: 920, height: 560)
        .background(palette.windowBackground)
        .onAppear {
            if workspace.fileRecoveryInitialFilterAIOnly {
                filterMode = .aiOnly
                workspace.fileRecoveryInitialFilterAIOnly = false
            }
            selectInitialNote(from: visibleNotes)
            loadFirstSnapshotIfNeeded()
        }
        .onChange(of: filterMode) { _, _ in
            let vault = workspace.vaultManager.activeVault?.id
            let all = vault.map { workspace.vaultManager.recoveryStore.listNotesWithSnapshots(vaultID: $0) } ?? []
            let ai = vault.map { workspace.vaultManager.recoveryStore.pathsWithAISnapshots(vaultID: $0) } ?? []
            let nextVisible = filterMode == .aiOnly ? all.filter { ai.contains($0) } : all
            if let current = selectedNotePath, !nextVisible.contains(current) {
                selectedNotePath = nextVisible.first
            } else if selectedNotePath == nil {
                selectedNotePath = nextVisible.first
            }
            loadFirstSnapshotIfNeeded()
        }
        .onChange(of: selectedNotePath) { _, _ in
            previewMode = .visual
            loadFirstSnapshotIfNeeded()
        }
        .onChange(of: selectedSnapshot) { _, newSnap in
            loadSnapshotPreview(newSnap)
        }
    }
    #else
    private var iosBody: some View {
        let vaultID = workspace.vaultManager.activeVault?.id
        let allNotes = vaultID.map { workspace.vaultManager.recoveryStore.listNotesWithSnapshots(vaultID: $0) } ?? []
        let aiPaths = vaultID.map { workspace.vaultManager.recoveryStore.pathsWithAISnapshots(vaultID: $0) } ?? []
        let visibleNotes = (!aiPaths.isEmpty && filterMode == .aiOnly)
            ? allNotes.filter { aiPaths.contains($0) }
            : allNotes

        return NavigationStack {
            Group {
                if vaultID == nil {
                    ContentUnavailableView("recovery.noActiveVault", systemImage: "clock.arrow.circlepath")
                        .padding(.horizontal, 24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if visibleNotes.isEmpty {
                    ContentUnavailableView(
                        filterMode == .aiOnly ? "No AI Changes Recorded Yet" : "No Snapshots Yet",
                        systemImage: filterMode == .aiOnly ? "sparkles" : "clock.arrow.circlepath",
                        description: Text(
                            verbatim: "Snapshots are captured automatically as you edit and before vault-wide replacements."
                        )
                    )
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let vaultID {
                    List {
                        if !aiPaths.isEmpty {
                            Section {
                                Picker("", selection: $filterMode) {
                                    ForEach(RecoveryFilterMode.allCases) { mode in
                                        Text(mode.displayTitle).tag(mode)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                            }
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        }

                        Section {
                            ForEach(visibleNotes, id: \.self) { path in
                                NavigationLink {
                                    IOSRecoveryNoteSnapshotsView(
                                        workspace: workspace,
                                        palette: palette,
                                        vaultID: vaultID,
                                        notePath: path,
                                        aiOnly: !aiPaths.isEmpty && filterMode == .aiOnly,
                                        onRestoreDone: { dismiss() }
                                    )
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: iconName(for: path))
                                            .foregroundStyle(palette.accent)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text((path as NSString).lastPathComponent)
                                                .font(.body)
                                                .foregroundStyle(palette.primaryText)
                                                .lineLimit(1)
                                            if path.contains("/") {
                                                Text(path)
                                                    .font(.caption)
                                                    .foregroundStyle(palette.secondaryText)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                            }
                                        }
                                        Spacer(minLength: 4)
                                        if aiPaths.contains(path) {
                                            Text(verbatim: "AI")
                                                .font(.system(size: 10, weight: .bold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.purple.opacity(0.18), in: Capsule())
                                                .foregroundStyle(.purple)
                                        }
                                    }
                                }
                                .listRowBackground(palette.cardBackground)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(palette.windowBackground.ignoresSafeArea())
            .navigationTitle(L10n.tr("recovery.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        workspace.captureManualRecoverySnapshot()
                    } label: {
                        Image(systemName: "plus.circle")
                    }
                    .disabled(workspace.activeDocument == nil)
                }
            }
        }
        .onAppear {
            if workspace.fileRecoveryInitialFilterAIOnly {
                filterMode = .aiOnly
                workspace.fileRecoveryInitialFilterAIOnly = false
            }
        }
    }
    #endif

    private var header: some View {
        HStack(spacing: 12) {
            Label("recovery.title", systemImage: "clock.arrow.circlepath")
                .font(.headline)

            Picker("", selection: $filterMode) {
                ForEach(RecoveryFilterMode.allCases) { mode in
                    Text(mode.displayTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)

            Spacer()
            Button("recovery.captureSnapshotNow") {
                workspace.captureManualRecoverySnapshot()
                loadFirstSnapshotIfNeeded()
            }
            .buttonStyle(.bordered)
            .disabled(workspace.activeDocument == nil)

            Button("common.done") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
        .padding(14)
    }

    @ViewBuilder
    private var snapshotPreviewPane: some View {
        if let snap = selectedSnapshot {
            let parsed = RecoveryVisualSnapshot.parse(relativePath: snap.relativePath, content: snapshotContent)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if snap.origin == .ai {
                                Label {
                                    Text(verbatim: "AI")
                                } icon: {
                                    Image(systemName: "sparkles")
                                }
                                .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.purple.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.purple)
                            }
                            Text(actionSubtitle(for: snap))
                                .font(.caption.weight(.semibold))
                        }
                        HStack(spacing: 8) {
                            Text(L10n.fmt("recovery.linesVsSnapshot", "\(diffSummary.added)", "\(diffSummary.removed)"))
                                .font(.caption.monospaced())
                                .foregroundStyle(palette.secondaryText)
                            if let summaryBadge = parsed.summaryBadge {
                                Text(verbatim: "• \(summaryBadge)")
                                    .font(.caption)
                                    .foregroundStyle(palette.accent)
                            }
                        }
                    }

                    Spacer()

                    if parsed.isVisualFile {
                        Picker("", selection: $previewMode) {
                            ForEach(RecoverySnapshotPreviewMode.allCases) { mode in
                                Text(mode.displayTitle).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 140)
                    }

                    Button("reading.copy") {
                        TextraPasteboard.copyString(snapshotContent)
                    }
                    .buttonStyle(.bordered)

                    if snap.action == .created {
                        Button("recovery.revertCreationTrash", role: .destructive) {
                            workspace.restoreSnapshot(snap)
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("recovery.restoreSnapshot") {
                            workspace.restoreSnapshot(snap)
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(12)

                Divider()

                RecoverySnapshotContentView(
                    parsed: parsed,
                    mode: previewMode,
                    rawContent: snapshotContent,
                    palette: palette,
                    vaultRootURL: workspace.vaultManager.activeVaultURL,
                    readNoteExcerpt: { relPath in
                        let raw = workspace.vaultManager.linkIndex.rawText(for: relPath) ?? ""
                        return String(raw.prefix(400))
                    }
                )
            }
        } else {
            Text("recovery.selectASnapshotTo")
                .font(.subheadline)
                .foregroundStyle(palette.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func selectInitialNote(from visibleNotes: [String]) {
        if let activePath = workspace.activeDocument?.relativePath,
           visibleNotes.contains(activePath) {
            selectedNotePath = activePath
        } else {
            selectedNotePath = visibleNotes.first
        }
    }

    private func loadFirstSnapshotIfNeeded() {
        guard let vaultID = workspace.vaultManager.activeVault?.id,
              let path = selectedNotePath else {
            selectedSnapshot = nil
            snapshotContent = ""
            return
        }
        let all = workspace.vaultManager.recoveryStore.listSnapshots(vaultID: vaultID, relativePath: path)
        let snaps = filterMode == .aiOnly ? all.filter { $0.origin == .ai } : all
        selectedSnapshot = snaps.first
        loadSnapshotPreview(snaps.first)
    }

    private func loadSnapshotPreview(_ snapshot: FileSnapshot?) {
        guard let snapshot else {
            snapshotContent = ""
            diffSummary = (0, 0)
            return
        }
        let text = (try? workspace.vaultManager.recoveryStore.readSnapshot(snapshot)) ?? ""
        snapshotContent = text
        let currentText = (try? workspace.vaultManager.readNote(relativePath: snapshot.relativePath).rawText) ?? ""
        diffSummary = workspace.vaultManager.recoveryStore.computeLineDiffSummary(current: currentText, snapshot: text)
    }

    private func iconName(for path: String) -> String {
        let lower = path.lowercased()
        if lower.hasSuffix(".canvas") { return "rectangle.3.group" }
        if lower.hasSuffix(".textrasketch") { return "pencil.and.outline" }
        return "doc.text"
    }

    private func actionSubtitle(for snap: FileSnapshot) -> String {
        let baseAction: String
        switch snap.action {
        case .modified:
            baseAction = snap.origin == .ai ? "Before AI Edit" : "Snapshot"
        case .created:
            baseAction = "Created by AI"
        case .deleted:
            baseAction = "Before Trash Delete"
        }
        if let label = snap.label, !label.isEmpty {
            return "\(baseAction) · \(label)"
        }
        return baseAction
    }
}

#if os(iOS)
private struct IOSRecoveryNoteSnapshotsView: View {
    @Bindable var workspace: WorkspaceState
    let palette: TextraThemePalette
    let vaultID: UUID
    let notePath: String
    let aiOnly: Bool
    let onRestoreDone: () -> Void

    var body: some View {
        let all = workspace.vaultManager.recoveryStore.listSnapshots(vaultID: vaultID, relativePath: notePath)
        let snapshots = aiOnly ? all.filter { $0.origin == .ai } : all

        List {
            if snapshots.isEmpty {
                ContentUnavailableView(
                    "No Snapshots Yet",
                    systemImage: "clock.arrow.circlepath"
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(snapshots) { snap in
                    NavigationLink {
                        IOSRecoverySnapshotDetailView(
                            workspace: workspace,
                            palette: palette,
                            snapshot: snap,
                            onRestoreDone: onRestoreDone
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if snap.origin == .ai {
                                    Label {
                                        Text(verbatim: "AI")
                                    } icon: {
                                        Image(systemName: "sparkles")
                                    }
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.purple.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.purple)
                                }
                                Text(snap.capturedAt, style: .relative)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.primaryText)
                            }
                            Text(actionSubtitle(for: snap))
                                .font(.caption)
                                .foregroundStyle(snap.origin == .ai ? .purple : palette.secondaryText)
                            Text(L10n.fmt("recovery.b", "\(snap.capturedAt.formatted(date: .abbreviated, time: .shortened))", "\(snap.byteSize)"))
                                .font(.caption2)
                                .foregroundStyle(palette.secondaryText)
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(palette.cardBackground)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.windowBackground.ignoresSafeArea())
        .navigationTitle((notePath as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func actionSubtitle(for snap: FileSnapshot) -> String {
        let baseAction: String
        switch snap.action {
        case .modified:
            baseAction = snap.origin == .ai ? "Before AI Edit" : "Snapshot"
        case .created:
            baseAction = "Created by AI"
        case .deleted:
            baseAction = "Before Trash Delete"
        }
        if let label = snap.label, !label.isEmpty {
            return "\(baseAction) · \(label)"
        }
        return baseAction
    }
}

private struct IOSRecoverySnapshotDetailView: View {
    @Bindable var workspace: WorkspaceState
    let palette: TextraThemePalette
    let snapshot: FileSnapshot
    let onRestoreDone: () -> Void

    @State private var snapshotContent: String = ""
    @State private var diffSummary: (added: Int, removed: Int) = (0, 0)
    @State private var previewMode: RecoverySnapshotPreviewMode = .visual

    var body: some View {
        let parsed = RecoveryVisualSnapshot.parse(relativePath: snapshot.relativePath, content: snapshotContent)
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(snapshot.capturedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                    HStack(spacing: 6) {
                        Text(L10n.fmt("recovery.linesVsSnapshot", "\(diffSummary.added)", "\(diffSummary.removed)"))
                            .font(.caption.monospaced())
                            .foregroundStyle(palette.secondaryText)
                        if let summaryBadge = parsed.summaryBadge {
                            Text(verbatim: "• \(summaryBadge)")
                                .font(.caption)
                                .foregroundStyle(palette.accent)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 8)

                if parsed.isVisualFile {
                    Picker("", selection: $previewMode) {
                        ForEach(RecoverySnapshotPreviewMode.allCases) { mode in
                            Text(mode.displayTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 136)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(palette.sidebarBackground.opacity(0.75))

            Divider()

            RecoverySnapshotContentView(
                parsed: parsed,
                mode: previewMode,
                rawContent: snapshotContent,
                palette: palette,
                vaultRootURL: workspace.vaultManager.activeVaultURL,
                readNoteExcerpt: { relPath in
                    let raw = workspace.vaultManager.linkIndex.rawText(for: relPath) ?? ""
                    return String(raw.prefix(400))
                }
            )

            Divider()

            HStack(spacing: 12) {
                Button {
                    TextraPasteboard.copyString(snapshotContent)
                } label: {
                    Text("reading.copy")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                if snapshot.action == .created {
                    Button(role: .destructive) {
                        workspace.restoreSnapshot(snapshot)
                        onRestoreDone()
                    } label: {
                        Text("recovery.revertCreationTrash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        workspace.restoreSnapshot(snapshot)
                        onRestoreDone()
                    } label: {
                        Text("recovery.restoreSnapshot")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .background(palette.sidebarBackground.opacity(0.75))
        }
        .background(palette.windowBackground.ignoresSafeArea())
        .navigationTitle((snapshot.relativePath as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let text = (try? workspace.vaultManager.recoveryStore.readSnapshot(snapshot)) ?? ""
            snapshotContent = text
            let currentText = (try? workspace.vaultManager.readNote(relativePath: snapshot.relativePath).rawText) ?? ""
            diffSummary = workspace.vaultManager.recoveryStore.computeLineDiffSummary(current: currentText, snapshot: text)
        }
    }
}
#endif

private enum RecoverySnapshotPreviewMode: String, CaseIterable, Identifiable {
    case visual
    case raw

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .visual: return "Preview"
        case .raw: return "JSON"
        }
    }
}

private enum RecoveryVisualSnapshot {
    case canvas(JSONCanvasDocument)
    case sketch(SketchDocument)
    case invalidVisualJSON(kindName: String)
    case plainText

    var isVisualFile: Bool {
        switch self {
        case .plainText: return false
        case .canvas, .sketch, .invalidVisualJSON: return true
        }
    }

    var summaryBadge: String? {
        switch self {
        case .canvas(let doc):
            return "\(doc.nodes.count) nodes · \(doc.edges.count) edges"
        case .sketch(let doc):
            return "\(doc.elements.count) elements"
        case .invalidVisualJSON, .plainText:
            return nil
        }
    }

    static func parse(relativePath: String, content: String) -> RecoveryVisualSnapshot {
        let lower = relativePath.lowercased()
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)

        if lower.hasSuffix(".canvas") {
            guard !trimmed.isEmpty else { return .canvas(JSONCanvasDocument()) }
            guard let data = trimmed.data(using: .utf8),
                  let doc = try? JSONDecoder().decode(JSONCanvasDocument.self, from: data) else {
                return .invalidVisualJSON(kindName: "Canvas")
            }
            return .canvas(doc)
        }

        if lower.hasSuffix(".textrasketch") {
            guard !trimmed.isEmpty else { return .sketch(SketchDocument()) }
            guard let data = trimmed.data(using: .utf8),
                  let doc = try? JSONDecoder().decode(SketchDocument.self, from: data) else {
                return .invalidVisualJSON(kindName: "Sketch")
            }
            return .sketch(doc)
        }

        return .plainText
    }
}

private struct RecoverySnapshotContentView: View {
    let parsed: RecoveryVisualSnapshot
    let mode: RecoverySnapshotPreviewMode
    let rawContent: String
    let palette: TextraThemePalette
    let vaultRootURL: URL?
    let readNoteExcerpt: (String) -> String

    var body: some View {
        if mode == .raw {
            rawTextView
        } else {
            switch parsed {
            case .canvas(let doc):
                JSONCanvasPreviewView(
                    document: doc,
                    palette: palette,
                    readNoteExcerpt: readNoteExcerpt
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .sketch(let doc):
                FreehandSketchPreviewView(
                    document: doc,
                    palette: palette,
                    vaultRootURL: vaultRootURL,
                    fixedHeight: nil
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .invalidVisualJSON(let kindName):
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(verbatim: "Could not parse \(kindName) JSON — showing raw snapshot")
                            .font(.caption)
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.14))

                    Divider()
                    rawTextView
                }

            case .plainText:
                rawTextView
            }
        }
    }

    private var rawTextView: some View {
        ScrollView {
            Text(rawContent)
                #if os(iOS)
                .font(.system(.callout, design: .monospaced))
                #else
                .font(.system(.body, design: .monospaced))
                #endif
                .foregroundStyle(palette.primaryText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                #if os(iOS)
                .padding(16)
                #else
                .padding(14)
                #endif
        }
        .background(palette.editorBackground)
    }
}
