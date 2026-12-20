//
//  MCPBridgeSettingsView.swift
//  Textra
//
//  Dedicated settings tab for configuring the local on-device MCP Bridge:
//  Server & Bearer Auth, Permissions & Folder Scope, AI Recovery browser, and Activity Log.
//

#if os(macOS)
import SwiftUI
import AppKit

public enum MCPBridgeSettingsSection: String, CaseIterable, Identifiable {
    case server
    case permissions
    case aiRecovery
    case activity

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .server: return "Server"
        case .permissions: return "Permissions"
        case .aiRecovery: return "AI Recovery"
        case .activity: return "Activity"
        }
    }
}

public struct MCPBridgeSettingsView: View {
    @Bindable public var workspace: WorkspaceState
    @Bindable public var settings: AppSettings

    @State private var activeSection: MCPBridgeSettingsSection = .server
    @State private var portInput: String = ""
    @State private var revealToken: Bool = false
    @State private var selectedAISnapshot: FileSnapshot?
    @State private var aiSnapshotContent: String = ""
    @State private var aiSnapshotDiff: (added: Int, removed: Int) = (0, 0)
    @State private var copyFeedback: String?

    public init(workspace: WorkspaceState, settings: AppSettings) {
        self.workspace = workspace
        self.settings = settings
    }

    private var isPluginEnabled: Bool {
        settings.isPluginEnabled(.mcpBridge)
    }

    public var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.title2)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text("plugin.mcpBridge.title")
                                .font(.headline)
                            statusBadge
                        }
                        Text("mcp.streamableHTTPMCPServer")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { isPluginEnabled },
                        set: { enabled in
                            settings.setPlugin(.mcpBridge, enabled: enabled)
                            workspace.syncMCPServerWithSettings()
                        }
                    ))
                    .labelsHidden()
                }

                Picker("", selection: $activeSection) {
                    ForEach(MCPBridgeSettingsSection.allCases) { section in
                        Text(section.title).tag(section)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            Group {
                switch activeSection {
                case .server:
                    serverSection
                case .permissions:
                    permissionsSection
                case .aiRecovery:
                    aiRecoverySection
                case .activity:
                    activitySection
                }
            }
        }
        .onAppear {
            portInput = "\(settings.mcpBridgeSettings.port)"
        }
    }

    private var statusBadge: some View {
        let color: Color = {
            switch workspace.mcpServerStatus {
            case .running: return .green
            case .starting: return .orange
            case .failed: return .red
            case .stopped: return .secondary
            }
        }()
        return HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(workspace.mcpServerStatus.displayTitle)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(color.opacity(0.14), in: Capsule())
    }

    // MARK: - Section 1: Server & Auth

    private var serverSection: some View {
        Form {
            Section("mcp.serverLifecycle") {
                Toggle("mcp.autoStartMCPBridge", isOn: $settings.mcpBridgeSettings.autoStartOnLaunch)

                HStack {
                    Text("mcp.loopbackEndpoint")
                    Spacer()
                    Text(verbatim: "http://127.0.0.1:\(settings.mcpBridgeSettings.port)/mcp")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    Text("mcp.port")
                    Spacer()
                    TextField(text: $portInput, prompt: Text(verbatim: "27124")) { EmptyView() }
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                        .multilineTextAlignment(.trailing)
                    Button("mcp.applyRestart") {
                        if let parsed = Int(portInput.trimmingCharacters(in: .whitespacesAndNewlines)) {
                            settings.mcpBridgeSettings.port = MCPBridgeSettings.clampedPort(parsed)
                            portInput = "\(settings.mcpBridgeSettings.port)"
                        }
                        if isPluginEnabled {
                            workspace.restartMCPServer()
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }

            Section("mcp.authenticationBearerToken") {
                Toggle("mcp.requireAuthorizationBearerToken", isOn: $settings.mcpBridgeSettings.requireBearerAuth)
                    .onChange(of: settings.mcpBridgeSettings.requireBearerAuth) { _, _ in
                        workspace.syncMCPServerWithSettings()
                    }

                HStack(spacing: 8) {
                    Text("mcp.token")
                    Spacer()
                    Text(revealToken ? settings.mcpBridgeSettings.bearerToken : maskedToken(settings.mcpBridgeSettings.bearerToken))
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                    Button {
                        revealToken.toggle()
                    } label: {
                        Image(systemName: revealToken ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(revealToken ? "Hide token" : "Reveal token")

                    Button("mcp.copyToken") {
                        copyToPasteboard(settings.mcpBridgeSettings.bearerToken, label: "Token copied")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("mcp.regenerate") {
                        settings.mcpBridgeSettings.bearerToken = MCPTokenGenerator.generate()
                        workspace.syncMCPServerWithSettings()
                        showCopyToast("Generated new token")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Section("mcp.clientConnection") {
                HStack(spacing: 8) {
                    Button {
                        let snippet = settings.mcpBridgeSettings.clientConfigJSONSnippet()
                        copyToPasteboard(snippet, label: "Client JSON config copied")
                    } label: {
                        Label("mcp.copyJSON", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        let snippet = settings.mcpBridgeSettings.clientConfigTOMLSnippet()
                        copyToPasteboard(snippet, label: "Client TOML config copied")
                    } label: {
                        Label("mcp.copyTOML", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        let snippet = settings.mcpBridgeSettings.clientConfigYAMLSnippet()
                        copyToPasteboard(snippet, label: "Client YAML config copied")
                    } label: {
                        Label("mcp.copyYAML", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.bordered)

                    if let copyFeedback {
                        Text(copyFeedback)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }

                Text("mcp.noteCopyingTheClient")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Text("mcp.privacyBoundExclusivelyTo")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Section 2: Permissions & Folder Scope

    private var permissionsSection: some View {
        Form {
            Section("mcp.accessLevel") {
                Picker("mcp.permissionMode", selection: $settings.mcpBridgeSettings.permissionMode) {
                    ForEach(MCPPermissionMode.allCases) { mode in
                        Text(mode.displayTitle).tag(mode)
                    }
                }
                .onChange(of: settings.mcpBridgeSettings.permissionMode) { _, newValue in
                    if newValue != .fullReadWrite {
                        settings.mcpBridgeSettings.allowTrashDeletion = false
                    }
                }

                Text(permissionDescription)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Toggle("mcp.allowMovingFilesTo", isOn: $settings.mcpBridgeSettings.allowTrashDeletion)
                    .disabled(settings.mcpBridgeSettings.permissionMode != .fullReadWrite)

                Toggle("mcp.allowSwitchingActiveSource", isOn: $settings.mcpBridgeSettings.allowSourceSwitching)
                Text("mcp.letsAISwitchOnly")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Toggle("mcp.allowControllingAppUI", isOn: $settings.mcpBridgeSettings.allowAppUIAndSettingsControl)
                Text("mcp.letsAISwitchViews")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Toggle("mcp.autoCaptureAIRecovery", isOn: $settings.mcpBridgeSettings.autoCaptureAIRecoverySnapshots)
            }

            Section("mcp.enabledToolGroups") {
                ForEach(MCPToolGroup.allCases) { group in
                    Toggle(group.displayTitle, isOn: Binding(
                        get: { settings.mcpBridgeSettings.enabledToolGroups.contains(group) },
                        set: { enabled in
                            if enabled {
                                settings.mcpBridgeSettings.enabledToolGroups.insert(group)
                            } else {
                                settings.mcpBridgeSettings.enabledToolGroups.remove(group)
                            }
                        }
                    ))
                }
            }

            Section {
                MCPHiddenVaultsEditor(
                    hiddenVaultIDs: $settings.mcpBridgeSettings.hiddenVaultIDs,
                    savedVaults: workspace.vaultManager.savedVaults,
                    activeVault: workspace.vaultManager.activeVault
                )
            } header: {
                Text(verbatim: "Hidden Sources (Vaults)")
            }

            Section("mcp.privacyPathScope") {
                Toggle("mcp.respectVaultHiddenRules", isOn: $settings.mcpBridgeSettings.respectVaultHiddenRules)
                Text("mcp.filesAndFoldersHidden")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Picker("mcp.encryptedNotesAccess", selection: $settings.mcpBridgeSettings.encryptedNotesPolicy) {
                    ForEach(MCPEncryptedNotesPolicy.allCases) { policy in
                        Text(policy.displayTitle).tag(policy)
                    }
                }
                Text(encryptedNotesPolicyDescription)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Divider()

                MCPScopeRuleListEditor(
                    title: "Blocked Paths (invisible — no read or write)",
                    folderPlaceholder: "e.g. Private/Journal",
                    filePlaceholder: "e.g. Secret.md",
                    folderIcon: "folder.badge.minus",
                    fileIcon: "doc.badge.ellipsis",
                    tintColor: .red,
                    rules: $settings.mcpBridgeSettings.blockedScopeRules,
                    availableFolders: availableVaultFolders,
                    availableFiles: availableVaultFiles
                )

                Divider()

                MCPScopeRuleListEditor(
                    title: "Title-Only Paths (names visible — no content read or write)",
                    folderPlaceholder: "e.g. Financials",
                    filePlaceholder: "e.g. Keys.md",
                    folderIcon: "folder.fill",
                    fileIcon: "doc.text.fill",
                    tintColor: .blue,
                    rules: $settings.mcpBridgeSettings.titleOnlyScopeRules,
                    availableFolders: availableVaultFolders,
                    availableFiles: availableVaultFiles
                )

                Divider()

                MCPScopeRuleListEditor(
                    title: "Allowed Write Paths (empty = entire visible vault)",
                    folderPlaceholder: "e.g. Inbox or Clippings",
                    filePlaceholder: "e.g. Daily Tasks.md",
                    folderIcon: "folder.badge.plus",
                    fileIcon: "doc.text.fill",
                    tintColor: .green,
                    rules: $settings.mcpBridgeSettings.allowedWriteScopeRules,
                    availableFolders: availableVaultFolders,
                    availableFiles: availableVaultFiles
                )

                Divider()

                MCPScopeRuleListEditor(
                    title: "Confirm Before Modifying (ask via confirmation window)",
                    folderPlaceholder: "e.g. Important/Contracts",
                    filePlaceholder: "e.g. Roadmap.md",
                    folderIcon: "folder.badge.questionmark",
                    fileIcon: "doc.text.fill",
                    tintColor: .orange,
                    rules: $settings.mcpBridgeSettings.confirmWriteScopeRules,
                    availableFolders: availableVaultFolders,
                    availableFiles: availableVaultFiles
                )
            }
        }
        .formStyle(.grouped)
    }

    private var permissionDescription: String {
        switch settings.mcpBridgeSettings.permissionMode {
        case .readOnly:
            return "Read-Only: AI can read, search, query RAG/Graph/Tasks/Dataview, and inspect canvases & sketches, but cannot modify files."
        case .readAppendCreate:
            return "Read + Create & Append: AI can create notes/canvases/sketches/templates/clippings, append text, add cards/shapes, and star files, without overwriting or deleting existing work."
        case .fullReadWrite:
            return "Full Read / Write: AI can update notes, patch synced blocks, toggle tasks, lint, rename/move files, and modify/remove canvas nodes & sketch elements."
        }
    }

    // MARK: - Section 3: AI Recovery

    private var aiRecoverySection: some View {
        let vaultID = workspace.vaultManager.activeVault?.id
        let aiSnapshots = vaultID.map { workspace.vaultManager.recoveryStore.listAISnapshots(vaultID: $0, limit: 150) } ?? []

        return VStack(spacing: 0) {
            HStack {
                Label("\(aiSnapshots.count) AI Snapshots in Active Vault", systemImage: "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("mcp.openFullFileRecovery") {
                    workspace.fileRecoveryInitialFilterAIOnly = true
                    workspace.isFileRecoveryPresented = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            Divider()

            if vaultID == nil {
                ContentUnavailableView("recovery.noActiveVault", systemImage: "externaldrive")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if aiSnapshots.isEmpty {
                ContentUnavailableView(
                    "No AI Changes Recorded Yet",
                    systemImage: "sparkles",
                    description: Text("mcp.everyNoteCanvasBoard")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    List(aiSnapshots, selection: $selectedAISnapshot) { snap in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Image(systemName: fileIcon(for: snap.relativePath))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(snap.relativePath)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 2)
                                Text(verbatim: "AI")
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.purple.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.purple)
                            }
                            Text(aiActionSummary(for: snap))
                                .font(.caption2)
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                            Text(snap.capturedAt, style: .relative)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .tag(snap)
                    }
                    .frame(width: 260)

                    Divider()

                    if let snap = selectedAISnapshot {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(snap.relativePath)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Text(L10n.fmt("mcp.linesVsCurrent", "\(aiSnapshotDiff.added)", "\(aiSnapshotDiff.removed)"))
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if snap.action == .created {
                                    Button("recovery.revertCreationTrash", role: .destructive) {
                                        workspace.restoreSnapshot(snap)
                                        selectedAISnapshot = nil
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                } else {
                                    Button("recovery.restoreSnapshot") {
                                        workspace.restoreSnapshot(snap)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                            }
                            .padding(10)

                            Divider()

                            ScrollView {
                                Text(aiSnapshotContent)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12)
                            }
                        }
                    } else {
                        Text("mcp.selectAnAISnapshot")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .onAppear {
            if selectedAISnapshot == nil {
                selectedAISnapshot = aiSnapshots.first
                loadAISnapshotPreview(selectedAISnapshot)
            }
        }
        .onChange(of: selectedAISnapshot) { _, newSnap in
            loadAISnapshotPreview(newSnap)
        }
    }

    // MARK: - Section 4: Activity Log

    private var activitySection: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.fmt("mcp.recentMCPRequests", "\(workspace.mcpActivityLog.count)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("mcp.clearLog") {
                    workspace.clearMCPActivityLog()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(workspace.mcpActivityLog.isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            Divider()

            if workspace.mcpActivityLog.isEmpty {
                ContentUnavailableView(
                    "No MCP Activity Yet",
                    systemImage: "waveform.path.ecg",
                    description: Text("mcp.callsFromConnectedAI")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(workspace.mcpActivityLog) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        statusPill(entry.status)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(entry.toolName ?? entry.method)
                                    .font(.caption.weight(.semibold).monospaced())
                                if let target = entry.targetPath {
                                    Text(target)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            Text(entry.summary)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                            Text(verbatim: "\(entry.durationMs) ms")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func statusPill(_ status: MCPActivityStatus) -> some View {
        let color: Color = {
            switch status {
            case .ok: return .green
            case .denied: return .orange
            case .error: return .red
            }
        }()
        return Text(status.rawValue.uppercased())
            .font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }

    // MARK: - Helpers

    private func maskedToken(_ token: String) -> String {
        guard token.count > 12 else { return String(repeating: "•", count: max(8, token.count)) }
        return "\(token.prefix(10))••••••••••••\(token.suffix(4))"
    }

    private func copyToPasteboard(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showCopyToast(label)
    }

    private func showCopyToast(_ label: String) {
        copyFeedback = label
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if copyFeedback == label {
                copyFeedback = nil
            }
        }
    }

    private func fileIcon(for path: String) -> String {
        let lower = path.lowercased()
        if lower.hasSuffix(".canvas") { return "rectangle.3.group" }
        if lower.hasSuffix(".textrasketch") { return "pencil.and.outline" }
        return "doc.text"
    }

    private func aiActionSummary(for snap: FileSnapshot) -> String {
        let actionText: String
        switch snap.action {
        case .modified: actionText = "Before AI Edit"
        case .created: actionText = "Created by AI"
        case .deleted: actionText = "Before AI Trash"
        }
        if let label = snap.label, !label.isEmpty {
            return "\(actionText) · \(label)"
        }
        return actionText
    }

    private func loadAISnapshotPreview(_ snapshot: FileSnapshot?) {
        guard let snapshot else {
            aiSnapshotContent = ""
            aiSnapshotDiff = (0, 0)
            return
        }
        let text = (try? workspace.vaultManager.recoveryStore.readSnapshot(snapshot)) ?? ""
        aiSnapshotContent = text
        let current = (try? workspace.vaultManager.readNote(relativePath: snapshot.relativePath).rawText) ?? ""
        aiSnapshotDiff = workspace.vaultManager.recoveryStore.computeLineDiffSummary(current: current, snapshot: text)
    }

    private var encryptedNotesPolicyDescription: String {
        switch settings.mcpBridgeSettings.encryptedNotesPolicy {
        case .invisible:
            return "Invisible: Encrypted notes never appear in file listings, search, or tool outputs."
        case .titlesOnly:
            return "Visible Titles Only: AI sees encrypted note filenames (with is_encrypted: true) but cannot read or modify them."
        case .askOnRequest:
            return "Ask Permission on Request: Textra shows a confirmation popup (and password prompt if locked) whenever AI tries to access an encrypted note."
        }
    }

    private var availableVaultFolders: [String] {
        var folders: [String] = []
        func walk(_ nodes: [VaultNode]) {
            for node in nodes where node.kind == .folder {
                folders.append(node.relativePath)
                if let children = node.children {
                    walk(children)
                }
            }
        }
        walk(workspace.vaultManager.rootNodes)
        return folders.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var availableVaultFiles: [String] {
        workspace.vaultManager.allRelativeFilePaths()
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

private struct MCPHiddenVaultsEditor: View {
    @Binding var hiddenVaultIDs: [String]
    let savedVaults: [VaultDescriptor]
    let activeVault: VaultDescriptor?

    private var allKnownVaults: [VaultDescriptor] {
        var list = savedVaults
        if let activeVault, !list.contains(where: { $0.id == activeVault.id }) {
            list.insert(activeVault, at: 0)
        }
        return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var availableToHide: [VaultDescriptor] {
        allKnownVaults.filter { descriptor in
            !hiddenVaultIDs.contains { $0.caseInsensitiveCompare(descriptor.id.uuidString) == .orderedSame }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "Hidden sources never appear in MCP source listings, cannot be switched to by AI, and return a hidden error with no data if currently active.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Menu {
                    ForEach(availableToHide) { vault in
                        Button {
                            hideVault(vault)
                        } label: {
                            Label(vault.name, systemImage: "externaldrive")
                        }
                    }
                } label: {
                    Label {
                        Text(verbatim: "Hide a Source…")
                    } icon: {
                        Image(systemName: "eye.slash")
                    }
                }
                .disabled(availableToHide.isEmpty)

                if allKnownVaults.isEmpty {
                    Text(verbatim: "No sources added yet")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if availableToHide.isEmpty {
                    Text(verbatim: "All added sources are hidden")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(hiddenVaultIDs, id: \.self) { hiddenID in
                let matched = allKnownVaults.first {
                    $0.id.uuidString.caseInsensitiveCompare(hiddenID) == .orderedSame
                }
                let isActive = activeVault.map {
                    $0.id.uuidString.caseInsensitiveCompare(hiddenID) == .orderedSame
                } ?? false

                HStack(spacing: 6) {
                    Image(systemName: "externaldrive.badge.minus")
                        .font(.caption)
                        .foregroundStyle(.red)
                    Text(verbatim: matched?.name ?? String(hiddenID.prefix(8)))
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if matched == nil {
                        Text(verbatim: "Removed source")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    } else if isActive {
                        Text(verbatim: "Active")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                    }
                    Spacer()
                    Button {
                        hiddenVaultIDs.removeAll { $0.caseInsensitiveCompare(hiddenID) == .orderedSame }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("Show source to MCP")
                }
            }
        }
    }

    private func hideVault(_ vault: VaultDescriptor) {
        let idStr = vault.id.uuidString
        guard !hiddenVaultIDs.contains(where: { $0.caseInsensitiveCompare(idStr) == .orderedSame }) else {
            return
        }
        hiddenVaultIDs.append(idStr)
    }
}

private struct MCPScopeRuleListEditor: View {
    let title: String
    let folderPlaceholder: String
    let filePlaceholder: String
    let folderIcon: String
    let fileIcon: String
    let tintColor: Color
    @Binding var rules: [MCPPathScopeRule]
    let availableFolders: [String]
    let availableFiles: [String]

    @State private var draftPath: String = ""
    @State private var draftKind: MCPScopeTargetKind = .folder

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))

            HStack(spacing: 6) {
                Picker("mcp.targetKind", selection: $draftKind) {
                    Text("mcp.folder").tag(MCPScopeTargetKind.folder)
                    Text("mcp.file").tag(MCPScopeTargetKind.file)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 112)

                TextField(draftKind == .folder ? folderPlaceholder : filePlaceholder, text: $draftPath)
                    .textFieldStyle(.roundedBorder)

                let quickPickOptions = draftKind == .folder ? availableFolders : availableFiles
                if !quickPickOptions.isEmpty {
                    Menu {
                        ForEach(quickPickOptions.prefix(40), id: \.self) { candidate in
                            Button(candidate) {
                                addRule(path: candidate, kind: draftKind)
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.down.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 22)
                    .help(draftKind == .folder ? "Pick existing folder" : "Pick existing file")
                }

                Button("canvas.add") {
                    addRule(path: draftPath, kind: draftKind)
                    draftPath = ""
                }
                .disabled(draftPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ForEach(rules) { rule in
                HStack(spacing: 6) {
                    Image(systemName: rule.kind == .folder ? folderIcon : fileIcon)
                        .font(.caption)
                        .foregroundStyle(tintColor)
                    Text(rule.path)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(rule.kind.displayTitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                    Button {
                        rules.removeAll { $0.id == rule.id }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func addRule(path: String, kind: MCPScopeTargetKind) {
        let candidate = MCPPathScopeRule(path: path, kind: kind)
        guard !candidate.path.isEmpty else { return }
        if !rules.contains(candidate) {
            rules.append(candidate)
        }
    }
}
#endif
