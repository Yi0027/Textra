//
//  ExportPrintSheetView.swift
//  Textra
//
//  Compact options & live preview sheet for exporting notes to PDF / HTML or printing.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

public struct ExportPrintSheetView: View {
    private let docTitle: String
    @Binding private var options: NoteExportOptions
    public let palette: TextraThemePalette
    #if os(macOS)
    private let preferredHostWindow: NSWindow?
    #endif
    private let renderHTML: (NoteExportOptions) -> String
    private let onStatusBanner: (String) -> Void
    private let onError: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var statusMessage: String?

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.docTitle = workspace.activeDocument?.title ?? "Note"
        self._options = Binding(
            get: { workspace.exportOptions },
            set: { workspace.exportOptions = $0 }
        )
        self.palette = palette
        #if os(macOS)
        self.preferredHostWindow = nil
        #endif
        self.renderHTML = { _ in
            workspace.renderedExportHTML(palette: palette) ?? ""
        }
        self.onStatusBanner = { message in
            workspace.showStatusBanner(message)
        }
        self.onError = { message in
            workspace.lastErrorMessage = message
        }
    }

    #if os(macOS)
    public init(
        docTitle: String,
        options: Binding<NoteExportOptions>,
        palette: TextraThemePalette,
        preferredHostWindow: NSWindow? = nil,
        renderHTML: @escaping (NoteExportOptions) -> String,
        onStatusBanner: @escaping (String) -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.docTitle = docTitle
        self._options = options
        self.palette = palette
        self.preferredHostWindow = preferredHostWindow
        self.renderHTML = renderHTML
        self.onStatusBanner = onStatusBanner
        self.onError = onError
    }
    #else
    public init(
        docTitle: String,
        options: Binding<NoteExportOptions>,
        palette: TextraThemePalette,
        renderHTML: @escaping (NoteExportOptions) -> String,
        onStatusBanner: @escaping (String) -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.docTitle = docTitle
        self._options = options
        self.palette = palette
        self.renderHTML = renderHTML
        self.onStatusBanner = onStatusBanner
        self.onError = onError
    }
    #endif

    public var body: some View {
        let html = renderHTML(options)

        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Label {
                    Text(L10n.fmt("export.sheet.titleWithDoc", docTitle))
                } icon: {
                    Image(systemName: "doc.richtext")
                }
                .font(.headline)
                .lineLimit(1)
                Spacer()
                Button("common.close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            HStack(spacing: 0) {
                controlsColumn(html: html)
                    .padding(18)
                    .frame(width: 280)
                    .background(palette.sidebarBackground)

                Divider()

                ExportHTMLPreviewWebView(html: html)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 820, height: 560)
        #else
        NavigationStack {
            Group {
                if horizontalSizeClass == .compact {
                    VStack(spacing: 0) {
                        ExportHTMLPreviewWebView(html: html)
                            .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                        Divider()
                        ScrollView {
                            controlsColumn(html: html)
                                .padding(16)
                        }
                        .frame(maxHeight: 330)
                        .background(palette.sidebarBackground)
                    }
                } else {
                    HStack(spacing: 0) {
                        ScrollView {
                            controlsColumn(html: html)
                                .padding(18)
                        }
                        .frame(width: 290)
                        .background(palette.sidebarBackground)

                        Divider()

                        ExportHTMLPreviewWebView(html: html)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .background(palette.windowBackground.ignoresSafeArea())
            .navigationTitle(docTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { dismiss() }
                }
            }
        }
        #endif
    }

    @ViewBuilder
    private func controlsColumn(html: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("settings.tab.appearance")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)

                Picker("export.theme", selection: $options.themeMode) {
                    Text("export.lightPrint").tag(ExportThemeMode.lightPrint)
                    Text("export.matchAppTheme").tag(ExportThemeMode.matchAppTheme)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("export.paperSize")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)

                Picker("export.paperSize", selection: $options.pageSize) {
                    Text(verbatim: "A4").tag(ExportPageSize.a4)
                    Text(verbatim: "Letter").tag(ExportPageSize.letter)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("export.includeInOutput")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)

                Toggle("export.documentTitle", isOn: $options.includeTitle)
                Toggle("export.frontmatterProperties", isOn: $options.includeFrontmatter)
                Toggle("export.tableOfContents", isOn: $options.includeTableOfContents)
                Toggle("export.pageNumbers", isOn: $options.includePageNumbers)
                Toggle("export.embedLocalImages", isOn: $options.inlineLocalImages)
            }
            #if os(macOS)
            .toggleStyle(.checkbox)
            #else
            .toggleStyle(.switch)
            #endif

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(palette.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            actionButtons(html: html)
        }
    }

    @ViewBuilder
    private func actionButtons(html: String) -> some View {
        VStack(spacing: 8) {
            #if os(macOS)
            Button {
                WebKitExportPrintController.shared.exportPDFWithSavePanel(
                    html: html,
                    suggestedFilename: docTitle,
                    options: options,
                    onError: { err in
                        statusMessage = "PDF export failed: \(err)"
                    },
                    onSuccess: { url in
                        onStatusBanner("Exported PDF: \(url.lastPathComponent)")
                        dismiss()
                    }
                )
            } label: {
                Label("export.exportPDF", systemImage: "doc.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(html.isEmpty)

            HStack(spacing: 8) {
                Button {
                    WebKitExportPrintController.shared.exportHTMLWithSavePanel(
                        html: html,
                        suggestedFilename: docTitle
                    )
                    onStatusBanner("Exported HTML: \(docTitle).html")
                    dismiss()
                } label: {
                    Label("export.exportHTML", systemImage: "chevron.left.forwardslash.chevron.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(html.isEmpty)

                Button {
                    let printHTML = html
                    let printTitle = docTitle
                    let printOptions = options
                    let targetWindow = preferredHostWindow
                    let errorHandler = onError
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(250))
                        WebKitExportPrintController.shared.presentNativePrintSheet(
                            html: printHTML,
                            jobTitle: printTitle,
                            options: printOptions,
                            preferredHostWindow: targetWindow,
                            onError: errorHandler
                        )
                    }
                } label: {
                    Label("menu.print", systemImage: "printer")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(html.isEmpty)
            }
            #else
            Button {
                let pdfHTML = html
                let pdfTitle = docTitle
                let pdfOptions = options
                let bannerHandler = onStatusBanner
                dismiss()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(260))
                    WebKitExportPrintController.shared.exportPDFWithShareSheet(
                        html: pdfHTML,
                        suggestedFilename: pdfTitle,
                        options: pdfOptions,
                        onError: { err in
                            onError("PDF export failed: \(err)")
                        },
                        onSuccess: { url in
                            bannerHandler("Prepared PDF: \(url.lastPathComponent)")
                        }
                    )
                }
            } label: {
                Label("ios.export.sharePDF", systemImage: "doc.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(html.isEmpty)

            HStack(spacing: 8) {
                Button {
                    let exportHTML = html
                    let exportTitle = docTitle
                    let bannerHandler = onStatusBanner
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(260))
                        WebKitExportPrintController.shared.exportHTMLWithShareSheet(
                            html: exportHTML,
                            suggestedFilename: exportTitle,
                            onError: { err in
                                onError(err)
                            },
                            onSuccess: { url in
                                bannerHandler("Prepared HTML: \(url.lastPathComponent)")
                            }
                        )
                    }
                } label: {
                    Label("ios.export.shareHTML", systemImage: "chevron.left.forwardslash.chevron.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(html.isEmpty)

                Button {
                    let printHTML = html
                    let printTitle = docTitle
                    let printOptions = options
                    let errorHandler = onError
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(260))
                        WebKitExportPrintController.shared.presentNativePrintSheet(
                            html: printHTML,
                            jobTitle: printTitle,
                            options: printOptions,
                            onError: errorHandler
                        )
                    }
                } label: {
                    Label("ios.export.airPrint", systemImage: "printer")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(html.isEmpty)
            }
            #endif
        }
    }
}
