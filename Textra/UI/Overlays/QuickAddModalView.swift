import SwiftUI

/// Destination target for the QuickAdd capture modal.
public enum QuickAddDestination: String, CaseIterable, Identifiable {
    case dailyNote = "Today's Daily Note"
    case activeNote = "Active Note"
    case newNote = "Create New Note"

    public var id: String { rawValue }
}

/// Fast global QuickAdd modal (Cmd+Shift+N) for appending thoughts/tasks anywhere in the vault.
struct QuickAddModalView: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var workspace: WorkspaceState
    @Bindable var settings: AppSettings
    let palette: TextraThemePalette

    @State private var destination: QuickAddDestination = .dailyNote
    @State private var newNoteTitle: String = ""
    @State private var captureText: String = ""
    @State private var formatAsTask: Bool = true
    @State private var includeTimestamp: Bool = false

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("menu.quickaddCapture", systemImage: "bolt.circle")
                    .font(.headline)
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("quickadd.cmdShiftN")
                    .font(.caption.monospaced())
                    .foregroundStyle(palette.secondaryText)
            }

            Picker("quickadd.destination", selection: $destination) {
                ForEach(QuickAddDestination.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            if destination == .newNote {
                TextField("quickadd.newNoteTitle", text: $newNoteTitle)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 16) {
                Toggle("quickadd.formatAsTask", isOn: $formatAsTask)
                Toggle("quickadd.prependTimestamp", isOn: $includeTimestamp)
            }
            .font(.subheadline)

            TextEditor(text: $captureText)
                .font(.system(size: 14))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 130)
                .background(palette.sidebarBackground.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(palette.border.opacity(0.35), lineWidth: 1)
                )

            HStack {
                Spacer()
                Button("common.cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button("quickadd.capture") {
                    submitCapture()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSubmitDisabled)
                .keyboardShortcut(.return, modifiers: [.command])
            }
        }
        .padding(20)
        .frame(maxWidth: 520)
        .background(palette.editorBackground)
        #else
        NavigationStack {
            Form {
                Section {
                    Picker("quickadd.destination", selection: $destination) {
                        ForEach(QuickAddDestination.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }

                    if destination == .newNote {
                        TextField("quickadd.newNoteTitle", text: $newNoteTitle)
                    }
                }
                .listRowBackground(palette.cardBackground)

                Section {
                    Toggle("quickadd.formatAsTask", isOn: $formatAsTask)
                    Toggle("quickadd.prependTimestamp", isOn: $includeTimestamp)
                }
                .listRowBackground(palette.cardBackground)

                Section {
                    TextEditor(text: $captureText)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 160)
                }
                .listRowBackground(palette.cardBackground)
            }
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground.ignoresSafeArea())
            .navigationTitle(L10n.tr("menu.quickaddCapture"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("quickadd.capture") {
                        submitCapture()
                    }
                    .disabled(isSubmitDisabled)
                }
            }
        }
        #endif
    }

    private var isSubmitDisabled: Bool {
        let trimmed = captureText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if destination == .newNote && newNoteTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        if destination == .activeNote && workspace.activeTab == nil {
            return true
        }
        return false
    }

    private func submitCapture() {
        workspace.performQuickAdd(
            text: captureText,
            destination: destination,
            newNoteTitle: newNoteTitle,
            asTask: formatAsTask,
            includeTimestamp: includeTimestamp
        )
        dismiss()
    }
}
