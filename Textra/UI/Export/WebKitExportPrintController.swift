//
//  WebKitExportPrintController.swift
//  Textra
//
//  Offscreen and preview WKWebView controllers for 100% offline HTML export,
//  paginated PDF generation via WebKit print engine, and native macOS/iOS printing.
//

import SwiftUI
import WebKit
import UniformTypeIdentifiers

#if os(macOS)
import AppKit

/// Live WebKit HTML preview embedded inside the Export & Print sheet.
public struct ExportHTMLPreviewWebView: NSViewRepresentable {
    public let html: String

    public init(html: String) {
        self.html = html
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.lastHTML = html
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    public func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    public final class Coordinator {
        var lastHTML: String = ""
    }
}

/// Coordinates offscreen HTML loading, paginated PDF export, HTML save, and native print sheets.
@MainActor
public final class WebKitExportPrintController: NSObject, WKNavigationDelegate {
    private var activeWebView: WKWebView?
    private var offscreenWindow: NSWindow?
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var activePrintOperation: NSPrintOperation?

    public static let shared = WebKitExportPrintController()

    private override init() {
        super.init()
    }

    public static func resolveAppPalette(for settings: AppSettings) -> ExportPaletteColors {
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let palette = TextraThemePalette.palette(
            for: settings.themePreset,
            accentPreference: settings.accentColorPreference,
            colorScheme: isDark ? .dark : .light
        )
        return exportPalette(from: palette)
    }

    public static func exportPalette(from palette: TextraThemePalette) -> ExportPaletteColors {
        ExportPaletteColors(
            background: TextraColorTools.hexString(of: palette.editorBackground, fallback: "#ffffff"),
            cardBackground: TextraColorTools.hexString(of: palette.cardBackground, fallback: "#f7f8fa"),
            text: TextraColorTools.hexString(of: palette.primaryText, fallback: "#18181b"),
            secondaryText: TextraColorTools.hexString(of: palette.secondaryText, fallback: "#52525b"),
            accent: TextraColorTools.hexString(of: palette.accent, fallback: "#4f46e5"),
            border: TextraColorTools.hexString(of: palette.border, fallback: "#e4e4e7"),
            codeBackground: TextraColorTools.hexString(of: palette.sidebarBackground, fallback: "#f4f4f5")
        )
    }

    public func exportHTMLWithSavePanel(html: String, suggestedFilename: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = "\(sanitizedFilename(suggestedFilename)).html"
        panel.title = "Export Note as HTML"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? html.write(to: url, atomically: true, encoding: .utf8)
    }

    public func exportPDFWithSavePanel(
        html: String,
        suggestedFilename: String,
        options: NoteExportOptions,
        onError: @escaping (String) -> Void,
        onSuccess: @escaping (URL) -> Void
    ) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(sanitizedFilename(suggestedFilename)).pdf"
        panel.title = "Export Note as PDF"
        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        Task { @MainActor in
            do {
                let webView = try await prepareLoadedWebView(html: html, options: options)
                let printInfo = makePrintInfo(for: options, destinationURL: destinationURL)
                let op = webView.printOperation(with: printInfo)
                op.showsPrintPanel = false
                op.showsProgressPanel = false
                if !op.run() {
                    let pdfData = try await webView.pdf(configuration: WKPDFConfiguration())
                    try pdfData.write(to: destinationURL, options: [.atomic])
                }
                cleanupOffscreenHost()
                onSuccess(destinationURL)
            } catch {
                cleanupOffscreenHost()
                onError(error.localizedDescription)
            }
        }
    }

    public func presentNativePrintSheet(
        html: String,
        jobTitle: String,
        options: NoteExportOptions,
        preferredHostWindow: NSWindow? = nil,
        onError: @escaping (String) -> Void
    ) {
        Task { @MainActor in
            do {
                let webView = try await prepareLoadedWebView(html: html, options: options)
                let printInfo = makePrintInfo(for: options, destinationURL: nil)
                let op = webView.printOperation(with: printInfo)
                op.jobTitle = sanitizedFilename(jobTitle)
                op.showsPrintPanel = true
                op.showsProgressPanel = true
                self.activePrintOperation = op

                let resolvedPreferred = preferredHostWindow.flatMap { window -> NSWindow? in
                    guard window.isVisible && !window.isSheet && window !== self.offscreenWindow else {
                        return nil
                    }
                    return window
                }
                let resolvedKey = NSApp.keyWindow.flatMap { window -> NSWindow? in
                    guard window.isVisible && !window.isSheet && window.canBecomeMain && window !== self.offscreenWindow else {
                        return nil
                    }
                    return window
                }
                let resolvedMain = NSApp.mainWindow.flatMap { window -> NSWindow? in
                    guard window.isVisible && !window.isSheet && window.canBecomeMain && window !== self.offscreenWindow else {
                        return nil
                    }
                    return window
                }
                let hostWindow = resolvedPreferred
                    ?? resolvedKey
                    ?? resolvedMain
                    ?? NSApp.windows.first(where: {
                        $0.isVisible && !$0.isSheet && $0.canBecomeMain && $0 !== self.offscreenWindow
                    })

                if let hostWindow {
                    NSApp.activate(ignoringOtherApps: true)
                    hostWindow.makeKeyAndOrderFront(nil)
                    op.runModal(
                        for: hostWindow,
                        delegate: self,
                        didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                        contextInfo: nil
                    )
                } else {
                    _ = op.run()
                    cleanupOffscreenHost()
                    self.activePrintOperation = nil
                }
            } catch {
                cleanupOffscreenHost()
                onError(error.localizedDescription)
            }
        }
    }

    @objc
    private func printOperationDidRun(
        _ printOperation: NSPrintOperation,
        success: Bool,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        cleanupOffscreenHost()
        activePrintOperation = nil
    }

    private func prepareLoadedWebView(html: String, options: NoteExportOptions) async throws -> WKWebView {
        cleanupOffscreenHost()

        let size = options.pageSize.pointSize
        let contentFrame = NSRect(x: 0, y: 0, width: size.width, height: size.height)
        let offscreenRect = NSRect(x: -20_000, y: -20_000, width: size.width, height: size.height)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()

        let webView = WKWebView(frame: contentFrame, configuration: config)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]

        let window = NSWindow(
            contentRect: offscreenRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0.0
        window.ignoresMouseEvents = true
        window.isExcludedFromWindowsMenu = true
        window.contentView = webView
        window.orderBack(nil)
        self.offscreenWindow = window
        self.activeWebView = webView

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.loadContinuation = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }
        webView.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        try? await Task.sleep(for: .milliseconds(100))
        return webView
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadContinuation?.resume(returning: ())
        loadContinuation = nil
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }

    private func cleanupOffscreenHost() {
        loadContinuation = nil
        activeWebView?.navigationDelegate = nil
        activeWebView = nil
        offscreenWindow?.orderOut(nil)
        offscreenWindow = nil
    }

    private func makePrintInfo(for options: NoteExportOptions, destinationURL: URL?) -> NSPrintInfo {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        let pts = options.pageSize.pointSize
        info.paperSize = NSSize(width: pts.width, height: pts.height)
        info.orientation = .portrait
        info.topMargin = 36
        info.bottomMargin = 36
        info.leftMargin = 36
        info.rightMargin = 36
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.dictionary()[NSPrintInfo.AttributeKey.headerAndFooter] = options.includePageNumbers
        if let destinationURL {
            info.jobDisposition = .save
            info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destinationURL
        } else {
            info.jobDisposition = .spool
        }
        return info
    }

    private func sanitizedFilename(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = trimmed.components(separatedBy: bad).joined(separator: "-")
        return cleaned.isEmpty ? "Textra Note" : cleaned
    }
}

#elseif os(iOS)
import UIKit

/// Live WebKit HTML preview embedded inside the iOS Export & Print sheet.
public struct ExportHTMLPreviewWebView: UIViewRepresentable {
    public let html: String

    public init(html: String) {
        self.html = html
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        context.coordinator.lastHTML = html
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    public final class Coordinator {
        var lastHTML: String = ""
    }
}

/// Coordinates offscreen HTML loading, paginated PDF generation, Share Sheet export, and AirPrint on iOS/iPadOS.
@MainActor
public final class WebKitExportPrintController: NSObject, WKNavigationDelegate {
    private var activeWebView: WKWebView?
    private var loadContinuation: CheckedContinuation<Void, Error>?

    public static let shared = WebKitExportPrintController()

    private override init() {
        super.init()
    }

    public static func resolveAppPalette(for settings: AppSettings) -> ExportPaletteColors {
        let isDark = UITraitCollection.current.userInterfaceStyle == .dark
        let palette = TextraThemePalette.palette(
            for: settings.themePreset,
            accentPreference: settings.accentColorPreference,
            colorScheme: isDark ? .dark : .light
        )
        return exportPalette(from: palette)
    }

    public static func exportPalette(from palette: TextraThemePalette) -> ExportPaletteColors {
        ExportPaletteColors(
            background: TextraColorTools.hexString(of: palette.editorBackground, fallback: "#ffffff"),
            cardBackground: TextraColorTools.hexString(of: palette.cardBackground, fallback: "#f7f8fa"),
            text: TextraColorTools.hexString(of: palette.primaryText, fallback: "#18181b"),
            secondaryText: TextraColorTools.hexString(of: palette.secondaryText, fallback: "#52525b"),
            accent: TextraColorTools.hexString(of: palette.accent, fallback: "#4f46e5"),
            border: TextraColorTools.hexString(of: palette.border, fallback: "#e4e4e7"),
            codeBackground: TextraColorTools.hexString(of: palette.sidebarBackground, fallback: "#f4f4f5")
        )
    }

    public func exportHTMLToTemporaryURL(html: String, suggestedFilename: String) throws -> URL {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(sanitizedFilename(suggestedFilename)).html")
        try html.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    public func exportHTMLWithShareSheet(
        html: String,
        suggestedFilename: String,
        onError: @escaping (String) -> Void,
        onSuccess: @escaping (URL) -> Void
    ) {
        do {
            let fileURL = try exportHTMLToTemporaryURL(html: html, suggestedFilename: suggestedFilename)
            presentShareSheet(for: fileURL)
            onSuccess(fileURL)
        } catch {
            onError(error.localizedDescription)
        }
    }

    public func exportPDFWithShareSheet(
        html: String,
        suggestedFilename: String,
        options: NoteExportOptions,
        presentShare: Bool = true,
        onError: @escaping (String) -> Void,
        onSuccess: @escaping (URL) -> Void
    ) {
        Task { @MainActor in
            do {
                let webView = try await prepareLoadedWebView(html: html, options: options)
                let pdfData = try await renderPaginatedPDFData(from: webView, options: options)
                let fileURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(sanitizedFilename(suggestedFilename)).pdf")
                try pdfData.write(to: fileURL, options: [.atomic])
                cleanupWebView()
                if presentShare {
                    presentShareSheet(for: fileURL)
                }
                onSuccess(fileURL)
            } catch {
                cleanupWebView()
                onError(error.localizedDescription)
            }
        }
    }

    public func presentNativePrintSheet(
        html: String,
        jobTitle: String,
        options: NoteExportOptions,
        onError: @escaping (String) -> Void
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let webView = try await prepareLoadedWebView(html: html, options: options)
                let printController = UIPrintInteractionController.shared
                let printInfo = UIPrintInfo(dictionary: nil)
                printInfo.jobName = sanitizedFilename(jobTitle)
                printInfo.outputType = .general
                printController.printInfo = printInfo
                printController.printFormatter = webView.viewPrintFormatter()
                printController.present(animated: true) { [weak self] _, _, error in
                    Task { @MainActor [weak self] in
                        self?.cleanupWebView()
                        if let error {
                            onError(error.localizedDescription)
                        }
                    }
                }
            } catch {
                cleanupWebView()
                onError(error.localizedDescription)
            }
        }
    }

    public func presentShareSheet(for url: URL) {
        guard let presenter = topmostViewController() else { return }
        let activityVC = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(activityVC, animated: true)
    }

    private func prepareLoadedWebView(html: String, options: NoteExportOptions) async throws -> WKWebView {
        cleanupWebView()
        let size = options.pageSize.pointSize
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()

        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height), configuration: config)
        webView.navigationDelegate = self
        if let window = activeKeyWindow() {
            webView.alpha = 0.01
            webView.isUserInteractionEnabled = false
            window.addSubview(webView)
        }
        self.activeWebView = webView

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.loadContinuation = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }
        webView.setNeedsLayout()
        webView.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(120))
        return webView
    }

    private func renderPaginatedPDFData(from webView: WKWebView, options: NoteExportOptions) async throws -> Data {
        let pts = options.pageSize.pointSize
        let paperRect = CGRect(x: 0, y: 0, width: pts.width, height: pts.height)
        let printableRect = paperRect.insetBy(dx: 36, dy: 36)

        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(webView.viewPrintFormatter(), startingAtPageAt: 0)
        renderer.setValue(NSValue(cgRect: paperRect), forKey: "paperRect")
        renderer.setValue(NSValue(cgRect: printableRect), forKey: "printableRect")

        if renderer.numberOfPages > 0 {
            let pdfData = NSMutableData()
            UIGraphicsBeginPDFContextToData(pdfData, paperRect, nil)
            for pageIndex in 0..<renderer.numberOfPages {
                UIGraphicsBeginPDFPage()
                let bounds = UIGraphicsGetPDFContextBounds()
                renderer.drawPage(at: pageIndex, in: bounds)
            }
            UIGraphicsEndPDFContext()
            if pdfData.length > 0 {
                return pdfData as Data
            }
        }

        let pdfConfig = WKPDFConfiguration()
        pdfConfig.rect = CGRect(origin: .zero, size: CGSize(width: pts.width, height: pts.height))
        return try await webView.pdf(configuration: pdfConfig)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadContinuation?.resume(returning: ())
        loadContinuation = nil
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }

    private func cleanupWebView() {
        loadContinuation = nil
        activeWebView?.navigationDelegate = nil
        activeWebView?.removeFromSuperview()
        activeWebView = nil
    }

    private func activeKeyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .windows
            .first(where: \.isKeyWindow)
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first?
                .windows
                .first
    }

    private func topmostViewController() -> UIViewController? {
        var controller = activeKeyWindow()?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }

    private func sanitizedFilename(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = trimmed.components(separatedBy: bad).joined(separator: "-")
        return cleaned.isEmpty ? "Textra Note" : cleaned
    }
}
#endif
