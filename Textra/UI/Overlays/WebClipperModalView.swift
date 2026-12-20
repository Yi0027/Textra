//
//  WebClipperModalView.swift
//  Textra
//
//  Modal sheet for clipping a web URL or manually pasted HTML into clean Pure Markdown
//  or Textra-enhanced Markdown, with optional WKWebView JS rendering and local image caching.
//

import SwiftUI
import WebKit
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

private enum WebClipInputSource: String, CaseIterable, Identifiable {
    case fromURL = "From URL"
    case pasteHTML = "Paste HTML / Source"

    var id: String { rawValue }
}

/// Interactive Web Clipper sheet triggered from the left ribbon, Command Palette, or Option+Cmd+U.
struct WebClipperModalView: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var workspace: WorkspaceState
    let palette: TextraThemePalette

    @State private var inputSource: WebClipInputSource = .fromURL
    @State private var urlInput: String = ""
    @State private var useRenderedBrowserMode: Bool = false

    @State private var pastedHTML: String = ""
    @State private var loadedHTML: String = ""
    @State private var resolvedSourceURL: URL?

    @State private var selectedMode: WebClipperMode
    @State private var includeFrontmatter: Bool
    @State private var downloadImagesLocally: Bool
    @State private var targetFolder: String

    @State private var noteTitle: String = ""
    @State private var clipResult: WebClipResult?

    @State private var isLoading: Bool = false
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?
    @State private var statusHint: String?

    init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
        let defaults = workspace.settings.webClipperSettings
        _selectedMode = State(initialValue: defaults.defaultMode)
        _includeFrontmatter = State(initialValue: defaults.includeFrontmatter)
        _downloadImagesLocally = State(initialValue: defaults.downloadImagesLocally)
        _targetFolder = State(initialValue: defaults.targetFolder)
    }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 12) {
            headerBar

            Picker("clipper.source", selection: $inputSource) {
                ForEach(WebClipInputSource.allCases) { source in
                    Text(source.rawValue).tag(source)
                }
            }
            .pickerStyle(.segmented)

            if inputSource == .fromURL {
                urlInputSection
            } else {
                pasteHTMLSection
            }

            if let errorMessage {
                errorBanner(errorMessage)
            } else if let statusHint {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(statusHint)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
            }

            conversionOptionsBar

            previewSection

            footerBar
        }
        .padding(18)
        .frame(width: 720, height: 630)
        .background(palette.editorBackground)
        .onAppear {
            if let pasteString = TextraPasteboard.readString()?.trimmingCharacters(in: .whitespacesAndNewlines),
               urlInput.isEmpty,
               (pasteString.hasPrefix("https://") || pasteString.hasPrefix("http://")) {
                urlInput = pasteString
            }
        }
        .onChange(of: selectedMode) { _, _ in reconvertLoadedHTML() }
        .onChange(of: includeFrontmatter) { _, _ in reconvertLoadedHTML() }
        #else
        iosBody
            .onAppear {
                if let pasteString = TextraPasteboard.readString()?.trimmingCharacters(in: .whitespacesAndNewlines),
                   urlInput.isEmpty,
                   (pasteString.hasPrefix("https://") || pasteString.hasPrefix("http://")) {
                    urlInput = pasteString
                }
            }
            .onChange(of: selectedMode) { _, _ in reconvertLoadedHTML() }
            .onChange(of: includeFrontmatter) { _, _ in reconvertLoadedHTML() }
        #endif
    }

    #if os(iOS)
    private var iosBody: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("clipper.source", selection: $inputSource) {
                        ForEach(WebClipInputSource.allCases) { source in
                            Text(source.rawValue).tag(source)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }

                Section {
                    if inputSource == .fromURL {
                        TextField(text: $urlInput, prompt: Text(verbatim: "https://example.com/article")) {
                            EmptyView()
                        }
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit {
                            Task { await fetchFromURL() }
                        }

                        HStack {
                            Spacer()
                            Button {
                                Task { await fetchFromURL() }
                            } label: {
                                if isLoading {
                                    ProgressView()
                                        .tint(.white)
                                        .frame(minWidth: 150)
                                } else {
                                    Text("clipper.fetchClip")
                                        .fontWeight(.semibold)
                                        .frame(minWidth: 150)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isLoading || urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Spacer()
                        }
                        .listRowSeparator(.hidden)

                        Toggle("clipper.renderJavaScriptWKWebViewFor", isOn: $useRenderedBrowserMode)
                    } else {
                        Text("ios.clipper.pasteHint")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)

                        TextField("clipper.optionalSourceURLFor", text: $urlInput)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        TextEditor(text: $pastedHTML)
                            .font(.system(size: 12, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 110)

                        HStack(spacing: 12) {
                            Button {
                                pasteHTMLFromClipboard()
                            } label: {
                                Text("clipper.pasteClipboard")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                convertPastedHTML()
                            } label: {
                                Text("clipper.convertHTML")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(pastedHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }

                    if let errorMessage {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            if inputSource == .fromURL {
                                Button("clipper.pasteHTMLManually") {
                                    inputSource = .pasteHTML
                                    self.errorMessage = nil
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    } else if let statusHint {
                        Label(statusHint, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                .listRowBackground(palette.cardBackground)

                Section("clipper.syntaxMode") {
                    Picker("clipper.syntax", selection: $selectedMode) {
                        ForEach(WebClipperMode.allCases) { mode in
                            Text(mode.displayTitle).tag(mode)
                        }
                    }

                    HStack {
                        Text("clipper.folder")
                        TextField("settings.clippings", text: $targetFolder)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    Toggle("clipper.frontmatter", isOn: $includeFrontmatter)

                    Toggle("clipper.saveImagesLocally", isOn: $downloadImagesLocally)
                        .disabled(clipResult?.images.isEmpty ?? true)
                }
                .listRowBackground(palette.cardBackground)

                Section("clipper.noteTitle") {
                    TextField("clipper.clippedNoteTitle", text: $noteTitle)

                    if let result = clipResult {
                        Text(L10n.fmt("clipper.charsImg", "\(result.markdown.count)", "\(result.images.count)"))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.secondaryText)

                        ScrollView {
                            Text(result.markdown)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(palette.primaryText)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                        }
                        .frame(minHeight: 140, maxHeight: 240)
                    } else {
                        Text("clipper.enterAURLAbove")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    }

                    if workspace.vaultManager.activeVaultURL == nil {
                        Text("clipper.openAVaultFirst")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .listRowBackground(palette.cardBackground)
            }
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground.ignoresSafeArea())
            .navigationTitle(Text(verbatim: "Web Clipper"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("common.save") {
                            Task { await saveClippedNote() }
                        }
                        .disabled(isSaving || clipResult == nil || workspace.vaultManager.activeVaultURL == nil)
                    }
                }
            }
        }
    }
    #endif

    // MARK: - Subviews

    private var headerBar: some View {
        HStack {
            Label("clipper.webClipperURLTo", systemImage: "globe.badge.chevron.backward")
                .font(.headline)
                .foregroundStyle(palette.primaryText)
            Spacer()
            #if os(macOS)
            Text("clipper.u")
                .font(.caption.monospaced())
                .foregroundStyle(palette.secondaryText)
            #endif
        }
    }

    private var urlInputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(text: $urlInput, prompt: Text(verbatim: "https://example.com/article")) { EmptyView() }
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        Task { await fetchFromURL() }
                    }

                Button {
                    Task { await fetchFromURL() }
                } label: {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 68)
                    } else {
                        Text("clipper.fetchClip")
                            .frame(minWidth: 68)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLoading || urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack(spacing: 12) {
                Toggle("clipper.renderJavaScriptWKWebViewFor", isOn: $useRenderedBrowserMode)
                    .font(.caption)
                Spacer()
                Button("clipper.orPasteHTMLManually") {
                    inputSource = .pasteHTML
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(palette.accent)
            }
        }
    }

    private var pasteHTMLSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Label("clipper.forLoginWalledPaywalled", systemImage: "info.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accent)
                #if os(iOS)
                Text("ios.clipper.pasteHint")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                #else
                Text("clipper.item1OpenThePage")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                #endif
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 8) {
                TextField("clipper.optionalSourceURLFor", text: $urlInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)

                Button("clipper.pasteClipboard") {
                    pasteHTMLFromClipboard()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("clipper.convertHTML") {
                    convertPastedHTML()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(pastedHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            TextEditor(text: $pastedHTML)
                .font(.system(size: 11, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 110)
                .background(palette.sidebarBackground.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(palette.border.opacity(0.45), lineWidth: 1)
                )
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .foregroundStyle(palette.primaryText)
                .lineLimit(2)
            Spacer()
            if inputSource == .fromURL {
                Button("clipper.pasteHTMLManually") {
                    inputSource = .pasteHTML
                    errorMessage = nil
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(8)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var conversionOptionsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("clipper.syntax")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Picker("clipper.syntaxMode", selection: $selectedMode) {
                    ForEach(WebClipperMode.allCases) { mode in
                        Text(mode.displayTitle).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            HStack(spacing: 14) {
                HStack(spacing: 6) {
                    Text("clipper.folder")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                    TextField("settings.clippings", text: $targetFolder)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 140)
                        .font(.caption)
                }

                Toggle("clipper.frontmatter", isOn: $includeFrontmatter)
                    .font(.caption)

                Toggle("clipper.saveImagesLocally", isOn: $downloadImagesLocally)
                    .font(.caption)
                    .disabled((clipResult?.images.isEmpty ?? true))

                Spacer()

                if let result = clipResult {
                    Text(L10n.fmt("clipper.charsImg", "\(result.markdown.count)", "\(result.images.count)"))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
        .padding(10)
        .background(palette.sidebarBackground.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("clipper.noteTitle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                TextField("clipper.clippedNoteTitle", text: $noteTitle)
                    .textFieldStyle(.roundedBorder)
            }

            if let result = clipResult {
                ScrollView {
                    Text(result.markdown)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.sidebarBackground.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(palette.border.opacity(0.4), lineWidth: 1)
                )
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.richtext")
                        .font(.title2)
                        .foregroundStyle(palette.secondaryText)
                    Text("clipper.enterAURLAbove")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.sidebarBackground.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var footerBar: some View {
        HStack {
            if workspace.vaultManager.activeVaultURL == nil {
                Text("clipper.openAVaultFirst")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Spacer()
            Button("common.cancel") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)

            Button {
                Task { await saveClippedNote() }
            } label: {
                if isSaving {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 110)
                } else {
                    Text("clipper.saveOpenNote")
                        .frame(minWidth: 110)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isSaving || clipResult == nil || workspace.vaultManager.activeVaultURL == nil)
        }
    }

    // MARK: - Actions

    private func normalizedInputURL() -> URL? {
        var raw = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if !raw.lowercased().hasPrefix("http://") && !raw.lowercased().hasPrefix("https://") {
            raw = "https://" + raw
        }
        return URL(string: raw)
    }

    @MainActor
    private func fetchFromURL() async {
        guard let url = normalizedInputURL() else {
            errorMessage = "Please enter a valid http(s) URL."
            return
        }
        urlInput = url.absoluteString
        resolvedSourceURL = url
        isLoading = true
        errorMessage = nil
        statusHint = nil
        defer { isLoading = false }

        do {
            var html: String
            if useRenderedBrowserMode {
                html = try await WebPageFetcher.fetchRenderedHTML(from: url)
                statusHint = "Fetched with rendered JS mode."
            } else {
                html = try await WebPageFetcher.fetchStaticHTML(from: url)
                if WebClipperEngine.looksLikeEmptySPA(html: html) {
                    statusHint = "Detected JS-rendered SPA; retrying with browser engine..."
                    html = try await WebPageFetcher.fetchRenderedHTML(from: url)
                    statusHint = "Fetched with automatic JS rendering fallback."
                } else {
                    statusHint = "Page fetched cleanly."
                }
            }

            loadedHTML = html
            pastedHTML = html
            reconvertLoadedHTML()
        } catch {
            errorMessage = "Could not load page (\(error.localizedDescription)). For protected pages, use Paste HTML Manually."
        }
    }

    private func pasteHTMLFromClipboard() {
        #if os(macOS)
        let pb = NSPasteboard.general
        if let rawHTML = pb.string(forType: .html), !rawHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pastedHTML = rawHTML
        } else if let text = pb.string(forType: .string) {
            pastedHTML = text
        }
        #else
        if let text = TextraPasteboard.readString() {
            pastedHTML = text
        }
        #endif
        convertPastedHTML()
    }

    private func convertPastedHTML() {
        let trimmed = pastedHTML.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "Paste HTML source first."
            return
        }
        errorMessage = nil
        statusHint = "Converted pasted HTML locally."
        resolvedSourceURL = normalizedInputURL()
        loadedHTML = trimmed
        reconvertLoadedHTML()
    }

    private func reconvertLoadedHTML() {
        guard !loadedHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let result = WebClipperEngine.convert(
            html: loadedHTML,
            sourceURL: resolvedSourceURL ?? normalizedInputURL(),
            mode: selectedMode,
            includeFrontmatter: includeFrontmatter
        )
        clipResult = result
        noteTitle = WebClipperEngine.sanitizeFilename(result.title)
    }

    @MainActor
    private func saveClippedNote() async {
        guard let result = clipResult else { return }
        isSaving = true
        defer { isSaving = false }

        let cleanedFolder = targetFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/ ").union(.whitespacesAndNewlines))
        let folderParam = cleanedFolder.isEmpty ? nil : cleanedFolder
        let safeTitle = WebClipperEngine.sanitizeFilename(noteTitle.isEmpty ? result.title : noteTitle)

        var finalMarkdown = result.markdown
        if downloadImagesLocally,
           !result.images.isEmpty,
           let rootURL = workspace.vaultManager.activeVaultURL {
            let replacements = await downloadImagesToVault(
                result.images,
                vaultRoot: rootURL,
                folder: folderParam,
                slug: safeTitle
            )
            if !replacements.isEmpty {
                finalMarkdown = WebClipperEngine.rewriteImageURLs(in: finalMarkdown, replacements: replacements)
            }
        }

        if workspace.createClippedNote(title: safeTitle, markdown: finalMarkdown, inFolder: folderParam) != nil {
            dismiss()
        } else {
            errorMessage = workspace.lastErrorMessage ?? "Failed to save clipped note."
        }
    }

    private func downloadImagesToVault(
        _ images: [ClippedImageReference],
        vaultRoot: URL,
        folder: String?,
        slug: String
    ) async -> [String: String] {
        let assetsSubfolder: String = {
            if let folder, !folder.isEmpty {
                return "\(folder)/Assets/\(slug)"
            }
            return "Assets/\(slug)"
        }()
        let assetsDir = vaultRoot.appendingPathComponent(assetsSubfolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

        var replacements: [String: String] = [:]
        for (idx, image) in images.prefix(25).enumerated() {
            guard let url = URL(string: image.originalURLString),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                continue
            }
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  !data.isEmpty else {
                continue
            }
            let ext = resolvedImageExtension(url: url, mimeType: response.mimeType)
            let filename = String(format: "image-%02d.%@", idx + 1, ext)
            let destURL = assetsDir.appendingPathComponent(filename)
            if (try? data.write(to: destURL, options: .atomic)) != nil {
                let relativeFromNote = "Assets/\(slug)/\(filename)"
                replacements[image.originalURLString] = relativeFromNote.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? relativeFromNote
            }
        }
        return replacements
    }

    private func resolvedImageExtension(url: URL, mimeType: String?) -> String {
        let pathExt = url.pathExtension.lowercased()
        let allowed = ["png", "jpg", "jpeg", "gif", "webp", "svg", "heic"]
        if allowed.contains(pathExt) {
            return pathExt
        }
        switch mimeType?.lowercased() {
        case "image/png": return "png"
        case "image/webp": return "webp"
        case "image/gif": return "gif"
        case "image/svg+xml": return "svg"
        default: return "jpg"
        }
    }
}

// MARK: - Fetchers (URLSession + Offscreen WKWebView)

@MainActor
private final class WebPageFetcher: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<String, any Error>?
    private var webView: WKWebView?
    private var timeoutTask: Task<Void, Never>?

    static func fetchStaticHTML(from url: URL) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw NSError(
                domain: "Textra.WebClipper",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]
            )
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let cp1251 = String(data: data, encoding: .windowsCP1251) {
            return cp1251
        }
        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return latin1
        }
        throw NSError(
            domain: "Textra.WebClipper",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "Unable to decode response text"]
        )
    }

    static func fetchRenderedHTML(from url: URL) async throws -> String {
        let fetcher = WebPageFetcher()
        return try await fetcher.load(url: url)
    }

    private func load(url: URL) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let config = WKWebViewConfiguration()
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 900), configuration: config)
            view.navigationDelegate = self
            self.webView = view
            view.load(URLRequest(url: url))

            self.timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(14))
                guard let self, self.continuation != nil else { return }
                self.finish(with: .failure(NSError(
                    domain: "Textra.WebClipper",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for page scripts"]
                )))
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor [weak self] in
            // Allow single-page apps a brief settle window after DOM load.
            try? await Task.sleep(for: .milliseconds(550))
            guard let self, self.continuation != nil, let activeWebView = self.webView else { return }
            do {
                let rawValue = try await activeWebView.evaluateJavaScript("document.documentElement.outerHTML")
                if let html = rawValue as? String, !html.isEmpty {
                    self.finish(with: .success(html))
                } else {
                    self.finish(with: .failure(NSError(
                        domain: "Textra.WebClipper",
                        code: -3,
                        userInfo: [NSLocalizedDescriptionKey: "Empty DOM HTML"]
                    )))
                }
            } catch {
                self.finish(with: .failure(error))
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        Task { @MainActor [weak self] in
            self?.finish(with: .failure(error))
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        Task { @MainActor [weak self] in
            self?.finish(with: .failure(error))
        }
    }

    private func finish(with result: Result<String, any Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(with: result)
    }
}
