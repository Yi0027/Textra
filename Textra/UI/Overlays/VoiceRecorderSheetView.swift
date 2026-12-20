//
//  VoiceRecorderSheetView.swift
//  Textra
//
//  Compact sheet for capturing Voice Notes (.m4a + live local transcript) or
//  Transcript-Only dictation into the active Markdown note.
//

import SwiftUI

public struct VoiceRecorderSheetView: View {
    private let settings: AppSettings
    public let palette: TextraThemePalette
    private let isEncryptedTarget: Bool
    private let allowAudioFileAttachment: Bool
    private let onInsertResult: (VoiceCaptureMode, URL?, String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var engine: VoiceRecorderEngine
    @State private var captureMode: VoiceCaptureMode = .audioAndTranscript
    @State private var selectedOptionID: String

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.settings = workspace.settings
        self.palette = palette
        self.isEncryptedTarget = workspace.activeDocument?.isEncrypted == true
        self.allowAudioFileAttachment = true
        self.onInsertResult = { mode, stagedAudioURL, transcript in
            workspace.insertVoiceCaptureResult(
                mode: mode,
                stagedAudioURL: stagedAudioURL,
                transcript: transcript
            )
        }
        let recorder = VoiceRecorderEngine()
        _engine = State(initialValue: recorder)
        _captureMode = State(initialValue: workspace.settings.voiceDefaultCaptureMode)
        _selectedOptionID = State(
            initialValue: recorder.defaultOptionID(preferred: workspace.settings.voicePreferredLocaleIdentifier)
        )
    }

    public init(
        settings: AppSettings,
        palette: TextraThemePalette,
        isEncryptedTarget: Bool = false,
        allowAudioFileAttachment: Bool = false,
        onInsertResult: @escaping (VoiceCaptureMode, URL?, String) -> Void
    ) {
        self.settings = settings
        self.palette = palette
        self.isEncryptedTarget = isEncryptedTarget
        self.allowAudioFileAttachment = allowAudioFileAttachment
        self.onInsertResult = onInsertResult
        let recorder = VoiceRecorderEngine()
        _engine = State(initialValue: recorder)
        _captureMode = State(
            initialValue: allowAudioFileAttachment ? settings.voiceDefaultCaptureMode : .transcriptOnly
        )
        _selectedOptionID = State(
            initialValue: recorder.defaultOptionID(preferred: settings.voicePreferredLocaleIdentifier)
        )
    }

    public var body: some View {
        let canInsert = !engine.isRecording && (
            !engine.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (allowAudioFileAttachment && captureMode == .audioAndTranscript && engine.stagedAudioURL != nil)
        )

        #if os(macOS)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("voice.voiceNoteLocalDictation", systemImage: "mic.fill")
                    .font(.headline)
                Spacer()
                Button("common.cancel") {
                    engine.discardAll()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }

            if allowAudioFileAttachment {
                Picker("voice.mode", selection: $captureMode) {
                    Text("voice.voiceNoteAudioText").tag(VoiceCaptureMode.audioAndTranscript)
                    Text("voice.dictateTextOnly").tag(VoiceCaptureMode.transcriptOnly)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .disabled(engine.isRecording)
            } else {
                Label("voice.quickViewerTextOnly", systemImage: "text.quote")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.sidebarBackground, in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 10) {
                Text("wysiwyg.language")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)

                Picker("wysiwyg.language", selection: $selectedOptionID) {
                    if !engine.smartLanguageOptions.isEmpty {
                        Section("voice.engine.smartSection") {
                            ForEach(engine.smartLanguageOptions) { option in
                                Text(verbatim: option.displayName).tag(option.id)
                            }
                        }
                    }
                    if !engine.standardLanguageOptions.isEmpty {
                        Section("voice.engine.standardSection") {
                            ForEach(engine.standardLanguageOptions) { option in
                                Text(verbatim: option.displayName).tag(option.id)
                            }
                        }
                    }
                }
                .labelsHidden()
                .disabled(engine.isRecording)
                .onChange(of: selectedOptionID) { _, newValue in
                    settings.voicePreferredLocaleIdentifier = newValue
                }

                Spacer()

                let activeEngineKind = engine.engineKind(for: selectedOptionID)
                let badgeKey: String = {
                    guard VoiceRecorderEngine.isLiveTranscriptionSupported else {
                        return "voice.audioOnly"
                    }
                    return activeEngineKind == .smart
                        ? "voice.speech.smartOnDevice"
                        : "voice.speech.standardOnDevice"
                }()

                Label(L10n.tr(badgeKey), systemImage: "lock.shield")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(palette.accent.opacity(0.14), in: Capsule())
            }

            if !VoiceRecorderEngine.isLiveTranscriptionSupported {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(palette.accent)
                    Text("voice.requiresMacOS26")
                        .font(.caption2)
                        .foregroundStyle(palette.primaryText)
                }
                .padding(8)
                .background(palette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }

            if isEncryptedTarget && captureMode == .audioAndTranscript {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.orange)
                    Text("voice.theM4aAudioFile")
                        .font(.caption2)
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Button("voice.dictateOnly") {
                        captureMode = .transcriptOnly
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            // Record / Stop control bar + live audio meter
            HStack(spacing: 12) {
                Button {
                    if engine.isRecording {
                        Task {
                            await engine.stopRecording()
                        }
                    } else {
                        Task {
                            await engine.startRecording(
                                mode: captureMode,
                                optionID: selectedOptionID
                            )
                        }
                    }
                } label: {
                    Label(
                        engine.isRecording ? L10n.tr("voice.record.stop") : L10n.tr("voice.record.start"),
                        systemImage: engine.isRecording ? "stop.circle.fill" : "record.circle"
                    )
                    .frame(minWidth: 145)
                }
                .buttonStyle(.borderedProminent)
                .tint(engine.isRecording ? .red : palette.accent)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.cardBackground)
                        Capsule()
                            .fill(engine.isRecording ? palette.accent : palette.secondaryText.opacity(0.35))
                            .frame(width: max(6, geo.size.width * CGFloat(engine.audioLevel)))
                            .animation(.linear(duration: 0.08), value: engine.audioLevel)
                    }
                }
                .frame(height: 10)

                Text(formattedElapsed(engine.elapsedSeconds))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(engine.isRecording ? palette.primaryText : palette.secondaryText)
                    .frame(width: 54, alignment: .trailing)
            }
            .padding(10)
            .background(palette.sidebarBackground, in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text("voice.transcriptPreviewEditable")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)

                TextEditor(text: $engine.liveTranscript)
                    .font(.body)
                    .frame(height: 150)
                    .padding(6)
                    .background(palette.editorBackground, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(palette.border, lineWidth: 1)
                    )
            }

            if let error = engine.errorMessage {
                HStack(spacing: 8) {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Spacer()
                    if engine.permissionDenied {
                        Button("voice.openPrivacySettings") {
                            TextraPlatformActions.openAppPrivacySettings()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            } else if let status = engine.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }

            HStack {
                Spacer()
                Button("voice.insertIntoNote") {
                    let effectiveMode: VoiceCaptureMode = allowAudioFileAttachment ? captureMode : .transcriptOnly
                    let finalURL = effectiveMode == .audioAndTranscript ? engine.stagedAudioURL : nil
                    let transcript = engine.liveTranscript
                    onInsertResult(effectiveMode, finalURL, transcript)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canInsert)
            }
        }
        .padding(20)
        .frame(width: 540)
        .task {
            selectedOptionID = await engine.loadSupportedLocales(preferred: settings.voicePreferredLocaleIdentifier)
        }
        .onDisappear {
            if engine.isRecording {
                Task { @MainActor [engine] in
                    await engine.stopRecording()
                }
            }
        }
        #else
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if allowAudioFileAttachment {
                        Picker("voice.mode", selection: $captureMode) {
                            Text("voice.voiceNoteAudioText").tag(VoiceCaptureMode.audioAndTranscript)
                            Text("voice.dictateTextOnly").tag(VoiceCaptureMode.transcriptOnly)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .disabled(engine.isRecording)
                    } else {
                        Label("voice.quickViewerTextOnly", systemImage: "text.quote")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("wysiwyg.language")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondaryText)
                            Spacer()
                            Picker("wysiwyg.language", selection: $selectedOptionID) {
                                if !engine.smartLanguageOptions.isEmpty {
                                    Section("voice.engine.smartSection") {
                                        ForEach(engine.smartLanguageOptions) { option in
                                            Text(verbatim: option.displayName).tag(option.id)
                                        }
                                    }
                                }
                                if !engine.standardLanguageOptions.isEmpty {
                                    Section("voice.engine.standardSection") {
                                        ForEach(engine.standardLanguageOptions) { option in
                                            Text(verbatim: option.displayName).tag(option.id)
                                        }
                                    }
                                }
                            }
                            .labelsHidden()
                            .disabled(engine.isRecording)
                            .onChange(of: selectedOptionID) { _, newValue in
                                settings.voicePreferredLocaleIdentifier = newValue
                            }
                        }

                        let activeEngineKind = engine.engineKind(for: selectedOptionID)
                        let badgeKey: String = {
                            guard VoiceRecorderEngine.isLiveTranscriptionSupported else {
                                return "voice.audioOnly"
                            }
                            return activeEngineKind == .smart
                                ? "voice.speech.smartOnDevice"
                                : "voice.speech.standardOnDevice"
                        }()

                        Label(L10n.tr(badgeKey), systemImage: "lock.shield")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.accent.opacity(0.14), in: Capsule())
                    }
                    .padding(12)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))

                    if !VoiceRecorderEngine.isLiveTranscriptionSupported {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(palette.accent)
                            Text("voice.requiresIOS26")
                                .font(.caption)
                                .foregroundStyle(palette.primaryText)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    }

                    if isEncryptedTarget && captureMode == .audioAndTranscript {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color.orange)
                            Text("voice.theM4aAudioFile")
                                .font(.caption)
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Button("voice.dictateOnly") {
                                captureMode = .transcriptOnly
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    }

                    HStack(spacing: 10) {
                        Button {
                            if engine.isRecording {
                                Task { await engine.stopRecording() }
                            } else {
                                Task {
                                    await engine.startRecording(
                                        mode: captureMode,
                                        optionID: selectedOptionID
                                    )
                                }
                            }
                        } label: {
                            Label(
                                engine.isRecording ? L10n.tr("voice.record.stop") : L10n.tr("voice.record.start"),
                                systemImage: engine.isRecording ? "stop.circle.fill" : "record.circle"
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(engine.isRecording ? .red : palette.accent)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(palette.sidebarBackground)
                                Capsule()
                                    .fill(engine.isRecording ? palette.accent : palette.secondaryText.opacity(0.35))
                                    .frame(width: max(6, geo.size.width * CGFloat(engine.audioLevel)))
                                    .animation(.linear(duration: 0.08), value: engine.audioLevel)
                            }
                        }
                        .frame(height: 10)

                        Text(formattedElapsed(engine.elapsedSeconds))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(engine.isRecording ? palette.primaryText : palette.secondaryText)
                            .fixedSize()
                    }
                    .padding(12)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 6) {
                        Text("voice.transcriptPreviewEditable")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryText)

                        TextEditor(text: $engine.liveTranscript)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 160)
                            .padding(8)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(palette.border.opacity(0.5), lineWidth: 1)
                            )
                    }

                    if let error = engine.errorMessage {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                            if engine.permissionDenied {
                                Button("voice.openPrivacySettings") {
                                    TextraPlatformActions.openAppPrivacySettings()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    } else if let status = engine.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .padding(16)
            }
            .background(palette.windowBackground.ignoresSafeArea())
            .navigationTitle(L10n.tr("voice.voiceNoteLocalDictation"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") {
                        engine.discardAll()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("voice.insertIntoNote") {
                        let effectiveMode: VoiceCaptureMode = allowAudioFileAttachment ? captureMode : .transcriptOnly
                        let finalURL = effectiveMode == .audioAndTranscript ? engine.stagedAudioURL : nil
                        let transcript = engine.liveTranscript
                        onInsertResult(effectiveMode, finalURL, transcript)
                        dismiss()
                    }
                    .disabled(!canInsert)
                }
            }
        }
        .task {
            selectedOptionID = await engine.loadSupportedLocales(preferred: settings.voicePreferredLocaleIdentifier)
        }
        .onDisappear {
            if engine.isRecording {
                Task { @MainActor [engine] in
                    await engine.stopRecording()
                }
            }
        }
        #endif
    }

    private func formattedElapsed(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
