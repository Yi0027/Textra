//
//  NoteEncryptionModals.swift
//  Textra
//
//  Native macOS sheets and inline lock screen for password-protected Markdown notes
//  and interactive MCP permission/unlock confirmation prompts.
//

import SwiftUI

/// Helper identifying a relative path cleanly for SwiftUI `.sheet(item:)` bindings.
public nonisolated struct PathModalTarget: Identifiable, Equatable, Sendable {
    public let id: String
    public var relativePath: String { id }

    public nonisolated init(_ relativePath: String) {
        self.id = relativePath
    }
}

/// Inline lock screen rendered instead of the editor when an encrypted `.md` note is locked.
public struct LockedNoteView: View {
    public let relativePath: String
    public let title: String
    public let hint: String?
    public let palette: TextraThemePalette
    public let settings: AppSettings
    public let onUnlock: (String) throws -> Void

    @State private var password = ""
    @State private var errorMessage: String?
    @FocusState private var isPasswordFocused: Bool

    public init(
        relativePath: String,
        title: String,
        hint: String?,
        palette: TextraThemePalette,
        settings: AppSettings,
        onUnlock: @escaping (String) throws -> Void
    ) {
        self.relativePath = relativePath
        self.title = title
        self.hint = hint
        self.palette = palette
        self.settings = settings
        self.onUnlock = onUnlock
    }

    public var body: some View {
        #if os(iOS)
        ZStack {
            palette.editorBackground
                .ignoresSafeArea()

            GeometryReader { geo in
                ScrollView {
                    lockedCardContent
                        .padding(24)
                        .padding(.bottom, 76)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: geo.size.height)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                isPasswordFocused = false
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    isPasswordFocused = false
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                }
                .accessibilityLabel(L10n.tr("ios.keyboard.dismiss"))
            }
        }
        .onAppear {
            password = ""
            errorMessage = nil
        }
        #else
        lockedCardContent
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.editorBackground)
            .onAppear {
                password = ""
                errorMessage = nil
                isPasswordFocused = true
            }
        #endif
    }

    private var lockedCardContent: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(0.14))
                    .frame(width: 68, height: 68)
                Image(systemName: "lock.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.orange)
            }

            VStack(spacing: 6) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Text("encryption.thisNoteIsEncrypted")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
            }

            if let hint, !hint.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "lightbulb")
                        .font(.caption)
                    Text(L10n.fmt("encryption.hint", "\(hint)"))
                        .font(.caption)
                }
                .foregroundStyle(palette.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(palette.cardBackground, in: Capsule())
            }

            VStack(spacing: 10) {
                SecureField("encryption.enterNotePassword", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 280)
                    .focused($isPasswordFocused)
                    #if os(iOS)
                    .submitLabel(.go)
                    #endif
                    .onSubmit { submitUnlock() }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Button("encryption.unlockNote") {
                    submitUnlock()
                }
                .buttonStyle(.borderedProminent)
                .disabled(password.isEmpty)
                .keyboardShortcut(.defaultAction)
            }

            Text("encryption.fastSearchFileRecovery")
                .font(.caption2)
                .foregroundStyle(palette.secondaryText.opacity(0.85))
                .multilineTextAlignment(.center)
        }
    }

    private func submitUnlock() {
        guard !password.isEmpty else { return }
        do {
            try onUnlock(password)
            password = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// First-time notice modal shown before setting a password on a note for the first time.
public struct FirstTimeEncryptionNoticeSheetView: View {
    public let noteTitle: String
    public let palette: TextraThemePalette
    public let onOK: () -> Void
    public let onOKDontShowAgain: () -> Void
    public let onCancel: () -> Void

    public init(
        noteTitle: String,
        palette: TextraThemePalette,
        onOK: @escaping () -> Void,
        onOKDontShowAgain: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.noteTitle = noteTitle
        self.palette = palette
        self.onOK = onOK
        self.onOKDontShowAgain = onOKDontShowAgain
        self.onCancel = onCancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.fmt("encryption.encrypt", "\(noteTitle)"))
                        .font(.headline)
                    Text("encryption.zeroKnowledgeLocalEncryption")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("encryption.forMaximumPrivacyWhen")
                    .font(.subheadline)
                Label("encryption.fastSearchSemanticRelated", systemImage: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label("encryption.fileRecoverySnapshotsWill", systemImage: "clock.arrow.circlepath")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #if os(macOS)
                Label("encryption.mcpBridgeAIAgents", systemImage: "network")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #endif
            }
            .padding(12)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))

            HStack {
                Button("common.cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("encryption.okDonTShow", action: onOKDontShowAgain)
                    .buttonStyle(.bordered)
                Button("encryption.ok", action: onOK)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(maxWidth: 480)
    }
}

/// Modal prompting the user for a new password and optional hint to encrypt a Markdown note.
public struct EncryptNoteSheetView: View {
    public let relativePath: String
    public let palette: TextraThemePalette
    public let onEncrypt: (String, String?, Bool) throws -> Void
    public let onCancel: () -> Void

    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var hint = ""
    @State private var purgePlaintextSnapshots = true
    @State private var errorMessage: String?

    public init(
        relativePath: String,
        palette: TextraThemePalette,
        onEncrypt: @escaping (String, String?, Bool) throws -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.relativePath = relativePath
        self.palette = palette
        self.onEncrypt = onEncrypt
        self.onCancel = onCancel
    }

    private var strength: (label: String, progress: Double, color: Color) {
        let len = password.count
        let hasUpper = password.range(of: "[A-Z]", options: .regularExpression) != nil
        let hasDigitOrSym = password.range(of: "[^A-Za-z]", options: .regularExpression) != nil
        if len >= 12 && hasUpper && hasDigitOrSym {
            return ("Strong", 1.0, .green)
        } else if len >= 8 {
            return ("Fair", 0.6, .orange)
        } else {
            return ("Weak", len > 0 ? 0.25 : 0.0, .red)
        }
    }

    public var body: some View {
        #if os(iOS)
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.fill")
                            .font(.title2)
                            .foregroundStyle(Color.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(relativePath)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("encryption.zeroKnowledgeLocalEncryption")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(palette.editorBackground)
                }

                Section {
                    SecureField("encryption.password", text: $password)
                    SecureField("encryption.confirmPassword", text: $confirmPassword)
                    HStack(spacing: 8) {
                        ProgressView(value: strength.progress)
                            .tint(strength.color)
                        Text(strength.label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(strength.color)
                            .frame(width: 46, alignment: .trailing)
                    }
                    TextField("encryption.optionalHintStoredUnencrypted", text: $hint)
                }
                .listRowBackground(palette.editorBackground)

                Section {
                    Toggle("encryption.deleteExistingUnencryptedFile", isOn: $purgePlaintextSnapshots)
                        .font(.subheadline)
                }
                .listRowBackground(palette.editorBackground)

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .listRowBackground(palette.editorBackground)
                }

                Section {
                    Label(
                        "Zero-knowledge encryption: forgotten passwords cannot be recovered by Textra. Encrypted files use standard AES-256-GCM + PBKDF2-SHA256 and can also be decrypted offline via any compatible decoder.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.orange.opacity(0.10))
            }
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground)
            .navigationTitle(L10n.tr("editor.lockNoteWithPassword"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel", role: .cancel, action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("encryption.encryptNote") {
                        submit()
                    }
                    .fontWeight(.semibold)
                    .disabled(password.isEmpty || password != confirmPassword)
                }
            }
        }
        .tint(palette.accent)
        #else
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .font(.title2)
                    .foregroundStyle(Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("editor.lockNoteWithPassword")
                        .font(.headline)
                    Text(relativePath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SecureField("encryption.password", text: $password)
                    .textFieldStyle(.roundedBorder)
                SecureField("encryption.confirmPassword", text: $confirmPassword)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 8) {
                    ProgressView(value: strength.progress)
                        .tint(strength.color)
                    Text(strength.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(strength.color)
                        .frame(width: 46, alignment: .trailing)
                }

                TextField("encryption.optionalHintStoredUnencrypted", text: $hint)
                    .textFieldStyle(.roundedBorder)
            }

            Toggle("encryption.deleteExistingUnencryptedFile", isOn: $purgePlaintextSnapshots)
                .font(.caption)

            Label(
                "Zero-knowledge encryption: forgotten passwords cannot be recovered by Textra. Encrypted files use standard AES-256-GCM + PBKDF2-SHA256 and can also be decrypted offline via any compatible decoder.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(10)
            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("common.cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("encryption.encryptNote") {
                    submit()
                }
                .buttonStyle(.borderedProminent)
                .disabled(password.isEmpty || password != confirmPassword)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(maxWidth: 450)
        #endif
    }

    private func submit() {
        guard !password.isEmpty else {
            errorMessage = "Password cannot be empty."
            return
        }
        guard password == confirmPassword else {
            errorMessage = "Passwords do not match."
            return
        }
        do {
            try onEncrypt(password, hint.isEmpty ? nil : hint, purgePlaintextSnapshots)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Modal allowing the user to change the password (and hint) of an encrypted note.
public struct ChangeNotePasswordSheetView: View {
    public let relativePath: String
    public let existingHint: String?
    public let palette: TextraThemePalette
    public let onChangePassword: (String, String, String?) throws -> Void
    public let onCancel: () -> Void

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var newHint: String
    @State private var errorMessage: String?

    public init(
        relativePath: String,
        existingHint: String?,
        palette: TextraThemePalette,
        onChangePassword: @escaping (String, String, String?) throws -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.relativePath = relativePath
        self.existingHint = existingHint
        self.palette = palette
        self.onChangePassword = onChangePassword
        self.onCancel = onCancel
        self._newHint = State(initialValue: existingHint ?? "")
    }

    public var body: some View {
        #if os(iOS)
        NavigationStack {
            Form {
                Section(header: Text(relativePath)) {
                    SecureField("encryption.currentPassword", text: $currentPassword)
                    SecureField("encryption.newPassword", text: $newPassword)
                    SecureField("encryption.confirmNewPassword", text: $confirmPassword)
                    TextField("encryption.optionalHint", text: $newHint)
                }
                .listRowBackground(palette.editorBackground)

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .listRowBackground(palette.editorBackground)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground)
            .navigationTitle(L10n.tr("encryption.changeNotePassword"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel", role: .cancel, action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("encryption.updatePassword") {
                        submit()
                    }
                    .fontWeight(.semibold)
                    .disabled(currentPassword.isEmpty || newPassword.isEmpty || newPassword != confirmPassword)
                }
            }
        }
        .tint(palette.accent)
        #else
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "key.fill")
                    .font(.title2)
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("encryption.changeNotePassword")
                        .font(.headline)
                    Text(relativePath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SecureField("encryption.currentPassword", text: $currentPassword)
                    .textFieldStyle(.roundedBorder)
                SecureField("encryption.newPassword", text: $newPassword)
                    .textFieldStyle(.roundedBorder)
                SecureField("encryption.confirmNewPassword", text: $confirmPassword)
                    .textFieldStyle(.roundedBorder)
                TextField("encryption.optionalHint", text: $newHint)
                    .textFieldStyle(.roundedBorder)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("common.cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("encryption.updatePassword") {
                    submit()
                }
                .buttonStyle(.borderedProminent)
                .disabled(currentPassword.isEmpty || newPassword.isEmpty || newPassword != confirmPassword)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(maxWidth: 430)
        #endif
    }

    private func submit() {
        guard newPassword == confirmPassword else {
            errorMessage = "New passwords do not match."
            return
        }
        do {
            try onChangePassword(currentPassword, newPassword, newHint.isEmpty ? nil : newHint)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Modal permanently decrypting an encrypted `.md` note back to normal Markdown on disk.
public struct DecryptNoteSheetView: View {
    public let relativePath: String
    public let palette: TextraThemePalette
    public let onDecrypt: (String) throws -> Void
    public let onCancel: () -> Void

    @State private var password = ""
    @State private var errorMessage: String?

    public init(
        relativePath: String,
        palette: TextraThemePalette,
        onDecrypt: @escaping (String) throws -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.relativePath = relativePath
        self.palette = palette
        self.onDecrypt = onDecrypt
        self.onCancel = onCancel
    }

    public var body: some View {
        #if os(iOS)
        NavigationStack {
            Form {
                Section(header: Text(relativePath)) {
                    Text("encryption.thisWillWriteThe")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("encryption.enterCurrentPasswordTo", text: $password)
                }
                .listRowBackground(palette.editorBackground)

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .listRowBackground(palette.editorBackground)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground)
            .navigationTitle(L10n.tr("encryption.removeNoteEncryption"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel", role: .cancel, action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("encryption.removeEncryption", role: .destructive) {
                        do {
                            try onDecrypt(password)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(password.isEmpty)
                }
            }
        }
        .tint(.red)
        #else
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "lock.open.fill")
                    .font(.title2)
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("encryption.removeNoteEncryption")
                        .font(.headline)
                    Text(relativePath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Text("encryption.thisWillWriteThe")
                .font(.caption)
                .foregroundStyle(.secondary)

            SecureField("encryption.enterCurrentPasswordTo", text: $password)
                .textFieldStyle(.roundedBorder)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("common.cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("encryption.removeEncryption", role: .destructive) {
                    do {
                        try onDecrypt(password)
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(password.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(maxWidth: 430)
        #endif
    }
}

/// Interactive confirmation dialog shown when an AI MCP client touches a guarded path or encrypted note.
public struct MCPApprovalSheetView: View {
    public let request: MCPApprovalRequest
    public let palette: TextraThemePalette
    public let verifyPassword: (String) -> String?
    public let onAllow: (String?) -> Void
    public let onDeny: () -> Void

    @State private var password = ""
    @State private var errorMessage: String?
    @FocusState private var isPasswordFocused: Bool

    public init(
        request: MCPApprovalRequest,
        palette: TextraThemePalette,
        verifyPassword: @escaping (String) -> String?,
        onAllow: @escaping (String?) -> Void,
        onDeny: @escaping () -> Void
    ) {
        self.request = request
        self.palette = palette
        self.verifyPassword = verifyPassword
        self.onAllow = onAllow
        self.onDeny = onDeny
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: request.reason == .encryptedNoteAccess ? "lock.shield.fill" : "exclamationmark.shield.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.reason == .encryptedNoteAccess ? L10n.tr("encryption.aiRequestsEncryptedNote") : L10n.tr("encryption.confirmAIModification"))
                        .font(.headline)
                    Text(request.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(request.toolName)
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.accent.opacity(0.16), in: Capsule())
                        .foregroundStyle(palette.accent)

                    Text(request.isWrite ? L10n.tr("encryption.writeMODIFY") : L10n.tr("encryption.read"))
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background((request.isWrite ? Color.orange : Color.blue).opacity(0.16), in: Capsule())
                        .foregroundStyle(request.isWrite ? Color.orange : Color.blue)
                }

                Text(request.targetPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(palette.primaryText)
                    .textSelection(.enabled)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))

            if request.needsPasswordToUnlock {
                VStack(alignment: .leading, spacing: 6) {
                    Text("encryption.thisNoteIsCurrently")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let hint = request.noteHint, !hint.isEmpty {
                        Text(L10n.fmt("encryption.hint", "\(hint)"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    SecureField("encryption.notePassword", text: $password)
                        .textFieldStyle(.roundedBorder)
                        .focused($isPasswordFocused)
                        .onSubmit { submitAllow() }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("encryption.deny", role: .cancel, action: onDeny)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("encryption.allowOnce") {
                    submitAllow()
                }
                .buttonStyle(.borderedProminent)
                .disabled(request.needsPasswordToUnlock && password.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(maxWidth: 460)
        .onAppear {
            if request.needsPasswordToUnlock {
                isPasswordFocused = true
            }
        }
    }

    private func submitAllow() {
        if request.needsPasswordToUnlock {
            if let validationError = verifyPassword(password) {
                errorMessage = validationError
                return
            }
            onAllow(password)
        } else {
            onAllow(nil)
        }
    }
}
