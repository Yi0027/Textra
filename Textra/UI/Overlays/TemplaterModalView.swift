//
//  TemplaterModalView.swift
//  Textra
//
//  Interactive Templater dialog supporting dynamic date/file expansion,
//  tp.system.prompt() inputs, live preview, insert into active note, or create new note.
//

import SwiftUI

public struct TemplaterModalView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette

    @State private var selectedTemplatePath: String?
    @State private var rawTemplateText: String = ""
    @State private var targetNoteTitle: String = "New From Template"
    @State private var promptAnswers: [String: String] = [:]
    @Environment(\.dismiss) private var dismiss

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
    }

    public var body: some View {
        let templates = workspace.vaultManager.listTemplates(inFolder: workspace.settings.templatesFolder)
        let prompts = TemplaterEngine.extractPrompts(from: rawTemplateText)
        let rendered = TemplaterEngine.render(
            rawTemplateText,
            noteTitle: targetNoteTitle,
            folderPath: "",
            promptAnswers: promptAnswers
        ).renderedText

        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Label("plugins.templater.title", systemImage: "doc.badge.gearshape")
                    .font(.headline)
                Spacer()
                Button("common.close") { dismiss() }
                    .buttonStyle(.bordered)
            }
            .padding(14)

            Divider()

            if templates.isEmpty {
                ContentUnavailableView(
                    "No Templates Found",
                    systemImage: "doc.badge.gearshape",
                    description: Text(L10n.fmt("templater.addMdFilesInside", "\(workspace.settings.templatesFolder)"))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    List(templates, id: \.self, selection: $selectedTemplatePath) { path in
                        Text((path as NSString).lastPathComponent.replacingOccurrences(of: ".md", with: ""))
                            .font(.subheadline)
                            .tag(path)
                    }
                    .frame(width: 210)

                    Divider()

                    VStack(alignment: .leading, spacing: 12) {
                        TextField("templater.noteTitleForTp", text: $targetNoteTitle)
                            .textFieldStyle(.roundedBorder)

                        if !prompts.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("templater.templatePrompts")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.secondaryText)
                                ForEach(prompts) { prompt in
                                    HStack {
                                        Text(prompt.promptText)
                                            .font(.caption)
                                            .frame(width: 140, alignment: .leading)
                                        TextField(prompt.defaultValue, text: Binding(
                                            get: { promptAnswers[prompt.rawToken] ?? prompt.defaultValue },
                                            set: { promptAnswers[prompt.rawToken] = $0 }
                                        ))
                                        .textFieldStyle(.roundedBorder)
                                    }
                                }
                            }
                            .padding(10)
                            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                        }

                        Text("templater.preview")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryText)

                        ScrollView {
                            Text(rendered)
                                .font(.system(.caption, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                        }
                        .background(palette.editorBackground, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))

                        HStack {
                            Spacer()
                            Button("templater.insertIntoActiveNote") {
                                workspace.insertTemplateContent(rendered)
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                            .disabled(workspace.activeDocument == nil || selectedTemplatePath == nil)

                            Button("templater.createNewNote") {
                                workspace.createNoteFromTemplate(title: targetNoteTitle, content: rendered)
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(selectedTemplatePath == nil)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(width: 780, height: 520)
        .background(palette.windowBackground)
        .onAppear {
            if selectedTemplatePath == nil {
                selectedTemplatePath = templates.first
            }
            loadSelectedTemplate()
        }
        .onChange(of: selectedTemplatePath) { _, _ in
            loadSelectedTemplate()
        }
        #else
        NavigationStack {
            Group {
                if templates.isEmpty {
                    ContentUnavailableView(
                        "No Templates Found",
                        systemImage: "doc.badge.gearshape",
                        description: Text(L10n.fmt("templater.addMdFilesInside", "\(workspace.settings.templatesFolder)"))
                    )
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Form {
                        Section {
                            Picker("plugins.templater.title", selection: Binding(
                                get: { selectedTemplatePath ?? templates.first ?? "" },
                                set: { selectedTemplatePath = $0 }
                            )) {
                                ForEach(templates, id: \.self) { path in
                                    Text((path as NSString).lastPathComponent.replacingOccurrences(of: ".md", with: ""))
                                        .tag(path)
                                }
                            }
                            TextField("templater.noteTitleForTp", text: $targetNoteTitle)
                        }
                        .listRowBackground(palette.cardBackground)

                        if !prompts.isEmpty {
                            Section("templater.templatePrompts") {
                                ForEach(prompts) { prompt in
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(prompt.promptText)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(palette.secondaryText)
                                        TextField(prompt.defaultValue, text: Binding(
                                            get: { promptAnswers[prompt.rawToken] ?? prompt.defaultValue },
                                            set: { promptAnswers[prompt.rawToken] = $0 }
                                        ))
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                            .listRowBackground(palette.cardBackground)
                        }

                        Section("templater.preview") {
                            ScrollView {
                                Text(rendered)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(palette.primaryText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 4)
                            }
                            .frame(minHeight: 110, maxHeight: 220)
                        }
                        .listRowBackground(palette.cardBackground)

                        Section {
                            Button {
                                workspace.createNoteFromTemplate(title: targetNoteTitle, content: rendered)
                                dismiss()
                            } label: {
                                Text("templater.createNewNote")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(selectedTemplatePath == nil)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                            Button {
                                workspace.insertTemplateContent(rendered)
                                dismiss()
                            } label: {
                                Text("templater.insertIntoActiveNote")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(workspace.activeDocument == nil || selectedTemplatePath == nil)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(palette.windowBackground.ignoresSafeArea())
            .navigationTitle(L10n.tr("plugins.templater.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { dismiss() }
                }
            }
        }
        .onAppear {
            if selectedTemplatePath == nil {
                selectedTemplatePath = templates.first
            }
            loadSelectedTemplate()
        }
        .onChange(of: selectedTemplatePath) { _, _ in
            loadSelectedTemplate()
        }
        #endif
    }

    private func loadSelectedTemplate() {
        guard let path = selectedTemplatePath,
              let doc = try? workspace.vaultManager.readNote(relativePath: path) else {
            rawTemplateText = ""
            return
        }
        rawTemplateText = doc.rawText
        promptAnswers = [:]
        for req in TemplaterEngine.extractPrompts(from: doc.rawText) {
            promptAnswers[req.rawToken] = req.defaultValue
        }
    }
}
