//
//  QuickViewerWindowManager.swift
//  Textra
//
//  AppKit window manager, NSWindowController lifecycle, and NSApplicationDelegate
//  routing for Open With Textra / Finder / Dock drop / File → Open File… (⇧⌘O).
//

#if os(macOS)
import Foundation
import AppKit
import SwiftUI
import Observation
import UniformTypeIdentifiers
#if canImport(CoreSpotlight)
import CoreSpotlight
#endif

/// Manages all open Standalone Quick Viewer windows (one window per canonical file URL).
@MainActor
@Observable
public final class QuickViewerWindowManager {
    private var controllersByCanonicalURL: [URL: QuickViewerWindowController] = [:]
    public private(set) var activeQuickViewerState: QuickViewerDocumentState?

    public var hasOpenWindows: Bool {
        !controllersByCanonicalURL.isEmpty
    }

    public init() {}

    /// Opens `url` in a standalone Quick Viewer window, focusing an existing window if already open.
    public func openFile(
        url: URL,
        workspace: WorkspaceState,
        onOpenMainWorkspace: @escaping () -> Void,
        initialHeadingAnchor: String? = nil
    ) {
        guard QuickViewerSupportedFile.isSupported(url: url) else {
            return
        }

        let canonicalURL = QuickViewerSupportedFile.canonicalURL(for: url)
        if let existing = controllersByCanonicalURL[canonicalURL] {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            setActiveState(existing.docState)
            if let anchor = initialHeadingAnchor, !anchor.isEmpty {
                existing.docState.jumpToHeadingAnchor(anchor)
            }
            return
        }

        let docState = QuickViewerDocumentState(fileURL: url, workspace: workspace)
        let cascadeOffset = controllersByCanonicalURL.count
        let controller = QuickViewerWindowController(
            docState: docState,
            manager: self,
            cascadeIndex: cascadeOffset
        )
        configureCallbacks(
            for: docState,
            controller: controller,
            workspace: workspace,
            onOpenMainWorkspace: onOpenMainWorkspace
        )
        controllersByCanonicalURL[canonicalURL] = controller

        if let anchor = initialHeadingAnchor, !anchor.isEmpty {
            docState.jumpToHeadingAnchor(anchor)
        }

        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        setActiveState(docState)
    }

    /// Replaces the document inside `controller` with `url`, preserving the window frame.
    public func replaceFile(
        in controller: QuickViewerWindowController,
        with url: URL,
        workspace: WorkspaceState,
        onOpenMainWorkspace: @escaping () -> Void,
        initialHeadingAnchor: String? = nil
    ) {
        guard QuickViewerSupportedFile.isSupported(url: url) else {
            return
        }

        let targetCanonical = QuickViewerSupportedFile.canonicalURL(for: url)
        if targetCanonical == controller.docState.canonicalURL {
            if let anchor = initialHeadingAnchor, !anchor.isEmpty {
                controller.docState.jumpToHeadingAnchor(anchor)
            }
            return
        }

        if let existing = controllersByCanonicalURL[targetCanonical], existing !== controller {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            setActiveState(existing.docState)
            if let anchor = initialHeadingAnchor, !anchor.isEmpty {
                existing.docState.jumpToHeadingAnchor(anchor)
            }
            controller.close()
            return
        }

        let oldCanonical = controller.docState.canonicalURL
        controllersByCanonicalURL.removeValue(forKey: oldCanonical)

        let newDocState = controller.replaceDocument(with: url, workspace: workspace)
        configureCallbacks(
            for: newDocState,
            controller: controller,
            workspace: workspace,
            onOpenMainWorkspace: onOpenMainWorkspace
        )
        controllersByCanonicalURL[newDocState.canonicalURL] = controller
        setActiveState(newDocState)

        if let anchor = initialHeadingAnchor, !anchor.isEmpty {
            newDocState.jumpToHeadingAnchor(anchor)
        }
    }

    private func configureCallbacks(
        for docState: QuickViewerDocumentState,
        controller: QuickViewerWindowController,
        workspace: WorkspaceState,
        onOpenMainWorkspace: @escaping () -> Void
    ) {
        docState.onRequestOpenMainWorkspace = onOpenMainWorkspace
        docState.onRequestOpenSiblingFile = { [weak self, weak workspace] siblingURL, headingAnchor in
            guard let self, let workspace else { return }
            self.openFile(
                url: siblingURL,
                workspace: workspace,
                onOpenMainWorkspace: onOpenMainWorkspace,
                initialHeadingAnchor: headingAnchor
            )
        }
        docState.onRequestReplaceCurrentFile = { [weak self, weak controller, weak workspace] siblingURL, headingAnchor in
            guard let self, let controller, let workspace else { return }
            self.replaceFile(
                in: controller,
                with: siblingURL,
                workspace: workspace,
                onOpenMainWorkspace: onOpenMainWorkspace,
                initialHeadingAnchor: headingAnchor
            )
        }
    }

    /// Presents a standard macOS Open panel filtered to `.md`, `.markdown`, `.canvas`, `.textrasketch`.
    public func presentOpenFilePanel(
        workspace: WorkspaceState,
        onOpenMainWorkspace: @escaping () -> Void
    ) {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("menu.openFile")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        let contentTypes = QuickViewerSupportedFile.supportedExtensions
            .sorted()
            .compactMap { UTType(filenameExtension: $0) }
        if !contentTypes.isEmpty {
            panel.allowedContentTypes = contentTypes
        }

        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            openFile(url: url, workspace: workspace, onOpenMainWorkspace: onOpenMainWorkspace)
        }
    }

    /// Saves pending edits and cleans up all open Quick Viewer windows (e.g. on app quit).
    public func flushAndLockAll() {
        let controllers = Array(controllersByCanonicalURL.values)
        for controller in controllers {
            controller.docState.cleanup()
        }
    }

    fileprivate func setActiveState(_ state: QuickViewerDocumentState) {
        activeQuickViewerState = state
    }

    fileprivate func clearActiveStateIfMatching(_ id: UUID) {
        if activeQuickViewerState?.id == id {
            activeQuickViewerState = nil
        }
    }

    fileprivate func unregisterController(for canonicalURL: URL) {
        controllersByCanonicalURL.removeValue(forKey: canonicalURL)
    }

    fileprivate func ownsWindow(_ window: NSWindow) -> Bool {
        controllersByCanonicalURL.values.contains { $0.window === window }
    }
}

/// Hosts a single `QuickViewerWindowView` inside an AppKit `NSWindow` with native `representedURL` & `isDocumentEdited`.
@MainActor
public final class QuickViewerWindowController: NSWindowController, NSWindowDelegate {
    private(set) var docState: QuickViewerDocumentState
    private weak var manager: QuickViewerWindowManager?

    init(
        docState: QuickViewerDocumentState,
        manager: QuickViewerWindowManager,
        cascadeIndex: Int
    ) {
        self.docState = docState
        self.manager = manager

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 680, height: 460)
        window.title = docState.fileURL.lastPathComponent
        window.representedURL = docState.fileURL
        window.isReleasedWhenClosed = false
        window.isDocumentEdited = docState.isDirty
        window.center()

        if cascadeIndex > 0 {
            let offset = CGFloat(cascadeIndex % 8) * 24.0
            let frame = window.frame
            window.setFrameOrigin(NSPoint(x: frame.origin.x + offset, y: frame.origin.y - offset))
        }

        let hostingController = NSHostingController(rootView: QuickViewerWindowView(docState: docState))
        window.contentViewController = hostingController

        super.init(window: window)
        window.delegate = self

        docState.hostWindow = window
        docState.onDirtyStateChanged = { [weak window] dirty in
            window?.isDocumentEdited = dirty
        }
        docState.onRequestCloseWindow = { [weak self] in
            self?.close()
        }
    }

    func replaceDocument(with url: URL, workspace: WorkspaceState) -> QuickViewerDocumentState {
        docState.saveImmediately()
        docState.cleanup()

        let newDocState = QuickViewerDocumentState(fileURL: url, workspace: workspace)
        self.docState = newDocState

        if let window {
            newDocState.hostWindow = window
            window.title = newDocState.fileURL.lastPathComponent
            window.representedURL = newDocState.fileURL
            window.isDocumentEdited = newDocState.isDirty
            window.contentViewController = NSHostingController(rootView: QuickViewerWindowView(docState: newDocState))
        }

        newDocState.onDirtyStateChanged = { [weak window] dirty in
            window?.isDocumentEdited = dirty
        }
        newDocState.onRequestCloseWindow = { [weak self] in
            self?.close()
        }

        return newDocState
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        manager?.setActiveState(docState)
    }

    public func windowDidResignKey(_ notification: Notification) {
        manager?.clearActiveStateIfMatching(docState.id)
    }

    public func windowWillClose(_ notification: Notification) {
        docState.cleanup()
        manager?.clearActiveStateIfMatching(docState.id)
        manager?.unregisterController(for: docState.canonicalURL)
    }
}

/// Hosts the primary Textra Vault workspace window inside AppKit so SwiftUI never opens it on cold Finder launches.
@MainActor
final class MainWorkspaceWindowController: NSWindowController, NSWindowDelegate {
    private let workspace: WorkspaceState

    init(workspace: WorkspaceState) {
        self.workspace = workspace

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 820, height: 540)
        window.title = "Textra"
        window.isReleasedWhenClosed = false
        if !window.setFrameUsingName("TextraMainWorkspaceWindow") {
            window.center()
        }
        window.setFrameAutosaveName("TextraMainWorkspaceWindow")

        let hostingController = NSHostingController(rootView: ContentView(workspace: workspace))
        window.contentViewController = hostingController

        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Hosts the detached Live Preview window inside AppKit.
@MainActor
final class DetachedPreviewWindowController: NSWindowController, NSWindowDelegate {
    private let workspace: WorkspaceState

    init(workspace: WorkspaceState) {
        self.workspace = workspace

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 520, height: 540)
        window.title = L10n.tr("menu.secondaryWindow")
        window.isReleasedWhenClosed = false
        if !window.setFrameUsingName("TextraLivePreviewWindow") {
            window.center()
        }
        window.setFrameAutosaveName("TextraLivePreviewWindow")

        let hostingController = NSHostingController(rootView: DetachedPreviewWindowView(workspace: workspace))
        window.contentViewController = hostingController

        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func windowWillClose(_ notification: Notification) {
        workspace.isDetachedPreviewWindowOpen = false
    }
}

/// Coordinates cold-launch routing between Finder file opens and Textra's main workspace window.
@MainActor
@Observable
public final class TextraAppCoordinator {
    public static let shared = TextraAppCoordinator()

    public let quickViewerManager = QuickViewerWindowManager()
    public private(set) weak var workspace: WorkspaceState?

    private var mainWorkspaceController: MainWorkspaceWindowController?
    private var detachedPreviewController: DetachedPreviewWindowController?
    private var openSettingsAction: (() -> Void)?
    private var didOpenExternalFileAtLaunch = false
    private var pendingIncomingURLs: [URL] = []
    private var launchOpenWorkItem: DispatchWorkItem?

    private init() {}

    public func configure(workspace: WorkspaceState) {
        self.workspace = workspace
        if !pendingIncomingURLs.isEmpty {
            let queued = pendingIncomingURLs
            pendingIncomingURLs.removeAll()
            handleIncomingURLs(queued)
        }
    }

    public func registerOpenSettings(_ action: @escaping () -> Void) {
        openSettingsAction = action
    }

    public func openSettings() {
        if let openSettingsAction {
            openSettingsAction()
        } else {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    public func openMainWorkspace() {
        launchOpenWorkItem?.cancel()
        launchOpenWorkItem = nil

        guard let workspace else { return }
        if mainWorkspaceController == nil {
            mainWorkspaceController = MainWorkspaceWindowController(workspace: workspace)
        }
        mainWorkspaceController?.showWindow(nil)
        mainWorkspaceController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func openDetachedPreviewWindow() {
        guard let workspace else { return }
        if detachedPreviewController == nil {
            detachedPreviewController = DetachedPreviewWindowController(workspace: workspace)
        }
        workspace.isDetachedPreviewWindowOpen = true
        detachedPreviewController?.showWindow(nil)
        detachedPreviewController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func handleSpotlightUserActivity(_ userActivity: NSUserActivity) -> Bool {
        #if canImport(CoreSpotlight)
        if userActivity.activityType == CSSearchableItemActionType {
            launchOpenWorkItem?.cancel()
            launchOpenWorkItem = nil
            openMainWorkspace()
            workspace?.handleSpotlightUserActivity(userActivity)
            return true
        }
        #endif
        return false
    }

    public func handleIncomingURLs(_ urls: [URL]) {
        guard let workspace else {
            pendingIncomingURLs.append(contentsOf: urls)
            return
        }

        for url in urls {
            if url.isFileURL {
                guard QuickViewerSupportedFile.isSupported(url: url) else {
                    continue
                }
                launchOpenWorkItem?.cancel()
                launchOpenWorkItem = nil
                didOpenExternalFileAtLaunch = true

                quickViewerManager.openFile(
                    url: url,
                    workspace: workspace,
                    onOpenMainWorkspace: { [weak self] in
                        self?.openMainWorkspace()
                    }
                )
            } else {
                launchOpenWorkItem?.cancel()
                launchOpenWorkItem = nil
                openMainWorkspace()
                workspace.handleIncomingURL(url)
            }
        }
    }

    public func handleDidFinishLaunching() {
        launchOpenWorkItem?.cancel()

        // Allow Apple Events (e.g. Finder "Open With" / kAEOpenDocuments) delivered shortly after
        // applicationDidFinishLaunching to cancel automatic Workspace window creation.
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.launchOpenWorkItem = nil
            if !self.pendingIncomingURLs.isEmpty {
                let queued = self.pendingIncomingURLs
                self.pendingIncomingURLs.removeAll()
                self.handleIncomingURLs(queued)
            }

            guard !self.didOpenExternalFileAtLaunch,
                  !self.quickViewerManager.hasOpenWindows,
                  self.mainWorkspaceController?.window?.isVisible != true else {
                return
            }
            self.openMainWorkspace()
        }
        launchOpenWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: workItem)
    }

    public func handleShouldReopen(hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            openMainWorkspace()
            return false
        }
        return true
    }

    public func handleWillTerminate() {
        quickViewerManager.flushAndLockAll()
        workspace?.lockAllEncryptedNotes()
        workspace?.stopMCPServer()
    }
}

/// Bridges macOS NSApplicationDelegate open-file and launch events into `TextraAppCoordinator`.
@MainActor
public final class TextraAppDelegate: NSObject, NSApplicationDelegate {
    public func application(_ application: NSApplication, open urls: [URL]) {
        TextraAppCoordinator.shared.handleIncomingURLs(urls)
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        TextraAppCoordinator.shared.handleDidFinishLaunching()
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        TextraAppCoordinator.shared.handleShouldReopen(hasVisibleWindows: flag)
    }

    public func application(
        _ application: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        TextraAppCoordinator.shared.handleSpotlightUserActivity(userActivity)
    }

    public func applicationWillTerminate(_ notification: Notification) {
        TextraAppCoordinator.shared.handleWillTerminate()
    }
}
#endif
