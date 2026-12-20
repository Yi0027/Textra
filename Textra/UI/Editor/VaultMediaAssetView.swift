//
//  VaultMediaAssetView.swift
//  Textra
//
//  Native SwiftUI + PDFKit viewers for embedded and tab-opened vault images and PDFs,
//  including animated search-navigation highlight frames and relative-page jumping.
//

import SwiftUI
import PDFKit
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Full-tab viewer for `.image` and `.pdf` vault files.
public struct VaultMediaAssetTabView: View {
    public let document: NoteDocument
    public let palette: TextraThemePalette
    public let initialPageNumber: Int?
    public let navigationHighlightToken: UUID?
    public let onCreateImageOcclusion: ((String) -> Void)?

    @State private var zoomScale: CGFloat = 1.0
    @State private var isHighlightFlashing = false
    @State private var lastHandledHighlightToken: UUID?

    public init(
        document: NoteDocument,
        palette: TextraThemePalette,
        initialPageNumber: Int? = nil,
        navigationHighlightToken: UUID? = nil,
        onCreateImageOcclusion: ((String) -> Void)? = nil
    ) {
        self.document = document
        self.palette = palette
        self.initialPageNumber = initialPageNumber
        self.navigationHighlightToken = navigationHighlightToken
        self.onCreateImageOcclusion = onCreateImageOcclusion
    }

    public var body: some View {
        VStack(spacing: 0) {
            assetToolbar
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.sidebarBackground)

            Divider()

            Group {
                if document.fileKind == .pdf {
                    PDFKitDocumentView(url: document.url, targetPageNumber: initialPageNumber)
                        .padding(10)
                } else if document.fileKind == .audio {
                    VaultAudioPlayerView(
                        fileURL: document.url,
                        displayTitle: document.title,
                        palette: palette,
                        compact: false
                    )
                    .padding(24)
                } else {
                    imageViewerBody
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.editorBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isHighlightFlashing ? palette.accent : Color.clear, lineWidth: 3)
                    .padding(6)
            )
            .background(
                isHighlightFlashing ? palette.accent.opacity(0.08) : Color.clear
            )
            .animation(.easeInOut(duration: 0.22), value: isHighlightFlashing)
        }
        .onAppear { triggerHighlightIfNeeded() }
        .onChange(of: navigationHighlightToken) { _, _ in
            triggerHighlightIfNeeded()
        }
    }

    private var assetToolbar: some View {
        HStack(spacing: 10) {
            Image(systemName: document.fileKind == .pdf ? "doc.richtext" : (document.fileKind == .audio ? "waveform" : "photo"))
                .foregroundStyle(palette.accent)
            Text(document.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)

            if document.fileKind == .pdf, let page = initialPageNumber {
                Text(L10n.fmt("media.page", "\(page)"))
                    .font(.caption.monospacedDigit().weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(palette.accent.opacity(0.16), in: Capsule())
                    .foregroundStyle(palette.accent)
            }

            Spacer()

            if document.fileKind == .image {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.snappy(duration: 0.16)) {
                            zoomScale = max(0.25, zoomScale - 0.25)
                        }
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Text(verbatim: "\(Int((zoomScale * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 44)

                    Button {
                        withAnimation(.snappy(duration: 0.16)) {
                            zoomScale = min(4.0, zoomScale + 0.25)
                        }
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("media.fit") {
                        withAnimation(.snappy(duration: 0.16)) {
                            zoomScale = 1.0
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if let onCreateImageOcclusion {
                        Button {
                            onCreateImageOcclusion(document.relativePath)
                        } label: {
                            Label("media.createImageOcclusion", systemImage: "rectangle.dashed.badge.record")
                                .font(.caption)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("media.openThisImageInside")
                    }
                }
            }

            #if os(macOS)
            Button {
                TextraPlatformActions.revealInFileBrowser(document.url)
            } label: {
                Label("audio.revealInFinder", systemImage: "folder")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            #else
            ShareLink(item: document.url) {
                Label("reading.share", systemImage: "square.and.arrow.up")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            #endif
        }
    }

    @ViewBuilder
    private var imageViewerBody: some View {
        if let platformImage = TextraImageLoader.decodeImage(at: document.url) {
            let naturalSize = TextraImageLoader.pixelSize(of: platformImage)
            let _ = VaultImageDimensionsStore.shared.record(
                size: naturalSize,
                url: document.url,
                relativePath: document.relativePath
            )
            GeometryReader { geo in
                ScrollView([.horizontal, .vertical]) {
                    let fittedWidth = max(120, min(geo.size.width - 48, naturalSize.width > 0 ? naturalSize.width : geo.size.width))
                    let targetWidth = fittedWidth * zoomScale
                    Image(textraPlatformImage: platformImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: targetWidth)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isHighlightFlashing ? palette.accent : palette.border, lineWidth: isHighlightFlashing ? 3 : 1)
                        )
                        .shadow(color: isHighlightFlashing ? palette.accent.opacity(0.35) : .clear, radius: 10)
                        .padding(24)
                        .frame(
                            minWidth: geo.size.width,
                            minHeight: geo.size.height,
                            alignment: .center
                        )
                }
            }
        } else {
            GeometryReader { geo in
                let remembered = VaultImageDimensionsStore.shared.size(
                    forURL: document.url,
                    relativePath: document.relativePath
                )
                MissingImagePlaceholderView(
                    filename: (document.relativePath as NSString).lastPathComponent,
                    rememberedSize: remembered,
                    maxHeight: max(180, geo.size.height - 64),
                    palette: palette
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .padding(24)
            }
        }
    }

    private func triggerHighlightIfNeeded() {
        guard let token = navigationHighlightToken, token != lastHandledHighlightToken else { return }
        lastHandledHighlightToken = token
        withAnimation(.easeInOut(duration: 0.2)) {
            isHighlightFlashing = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if lastHandledHighlightToken == token {
                withAnimation(.easeOut(duration: 0.35)) {
                    isHighlightFlashing = false
                }
            }
        }
    }
}

#if os(macOS)
/// Interactive PDFKit viewer wrapper with automatic page jumping.
private struct PDFKitDocumentView: NSViewRepresentable {
    let url: URL
    let targetPageNumber: Int?

    func makeNSView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.document = PDFDocument(url: url)
        jumpToTargetPage(in: pdfView)
        return pdfView
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        if pdfView.document?.documentURL != url {
            pdfView.document = PDFDocument(url: url)
        }
        if context.coordinator.lastJumpedKey != "\(url.path)#\(targetPageNumber ?? 0)" {
            context.coordinator.lastJumpedKey = "\(url.path)#\(targetPageNumber ?? 0)"
            jumpToTargetPage(in: pdfView)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var lastJumpedKey: String = ""
    }

    private func jumpToTargetPage(in pdfView: PDFView) {
        guard let doc = pdfView.document,
              let targetPageNumber,
              targetPageNumber >= 1,
              targetPageNumber <= doc.pageCount,
              let page = doc.page(at: targetPageNumber - 1) else {
            return
        }
        DispatchQueue.main.async {
            pdfView.go(to: page)
        }
    }
}
#elseif os(iOS)
/// Interactive PDFKit viewer wrapper with automatic page jumping for iOS/iPadOS.
private struct PDFKitDocumentView: UIViewRepresentable {
    let url: URL
    let targetPageNumber: Int?

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.document = PDFDocument(url: url)
        jumpToTargetPage(in: pdfView)
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        if pdfView.document?.documentURL != url {
            pdfView.document = PDFDocument(url: url)
        }
        if context.coordinator.lastJumpedKey != "\(url.path)#\(targetPageNumber ?? 0)" {
            context.coordinator.lastJumpedKey = "\(url.path)#\(targetPageNumber ?? 0)"
            jumpToTargetPage(in: pdfView)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var lastJumpedKey: String = ""
    }

    private func jumpToTargetPage(in pdfView: PDFView) {
        guard let doc = pdfView.document,
              let targetPageNumber,
              targetPageNumber >= 1,
              targetPageNumber <= doc.pageCount,
              let page = doc.page(at: targetPageNumber - 1) else {
            return
        }
        DispatchQueue.main.async {
            pdfView.go(to: page)
        }
    }
}
#endif

/// Compact inline PDF card showing a rendered page thumbnail for `![[file.pdf]]` / `![[file.pdf#page=N]]` embeds.
public struct PDFPageThumbnailView: View {
    public let fileURL: URL
    public let displayTitle: String
    public let targetPage: Int?
    public let palette: TextraThemePalette

    @State private var renderedImage: TextraPlatformImage?
    @State private var totalPages: Int = 0

    public init(
        fileURL: URL,
        displayTitle: String,
        targetPage: Int?,
        palette: TextraThemePalette
    ) {
        self.fileURL = fileURL
        self.displayTitle = displayTitle
        self.targetPage = targetPage
        self.palette = palette
    }

    public var body: some View {
        let shownPage = max(1, targetPage ?? 1)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "doc.richtext")
                    .foregroundStyle(palette.accent)
                Text(displayTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                Spacer()
                if totalPages > 0 {
                    Text(L10n.fmt("media.p", "\(min(shownPage, totalPages))", "\(totalPages)"))
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.accent.opacity(0.14), in: Capsule())
                        .foregroundStyle(palette.accent)
                }
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }

            if let renderedImage {
                Image(textraPlatformImage: renderedImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(palette.border.opacity(0.6), lineWidth: 1)
                    )
            }
        }
        .padding(10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.border, lineWidth: 1)
        )
        .task(id: "\(fileURL.path)#\(targetPage ?? 1)") {
            guard let doc = PDFDocument(url: fileURL) else { return }
            totalPages = doc.pageCount
            let pageIdx = min(max(0, (targetPage ?? 1) - 1), max(0, doc.pageCount - 1))
            if let page = doc.page(at: pageIdx) {
                renderedImage = page.thumbnail(of: CGSize(width: 1000, height: 760), for: .mediaBox)
            }
        }
    }
}

/// Persists rendered image dimensions so missing-image placeholders keep the exact prior image size.
@MainActor
public final class VaultImageDimensionsStore {
    public static let shared = VaultImageDimensionsStore()

    private struct StoredSize: Codable, Sendable {
        let width: Double
        let height: Double
    }

    private let storageURL: URL
    private var entries: [String: StoredSize]
    private var pendingSaveTask: Task<Void, Never>?

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let cacheDir = base.appendingPathComponent("Textra", isDirectory: true)
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let fileURL = cacheDir.appendingPathComponent("image_dimensions.json")
        self.storageURL = fileURL

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: StoredSize].self, from: data) {
            entries = decoded
        } else {
            entries = [:]
        }
    }

    public func record(size: CGSize, url: URL?, relativePath: String? = nil) {
        guard size.width > 0, size.height > 0 else { return }
        let stored = StoredSize(width: size.width, height: size.height)
        var changed = false

        if let url {
            let absKey = "abs:" + url.standardizedFileURL.path
            if entries[absKey]?.width != stored.width || entries[absKey]?.height != stored.height {
                entries[absKey] = stored
                changed = true
            }
            let fileKey = "name:" + url.lastPathComponent.lowercased()
            if entries[fileKey]?.width != stored.width || entries[fileKey]?.height != stored.height {
                entries[fileKey] = stored
                changed = true
            }
        }

        if let relativePath, !relativePath.isEmpty {
            let relKey = "rel:" + relativePath.lowercased()
            if entries[relKey]?.width != stored.width || entries[relKey]?.height != stored.height {
                entries[relKey] = stored
                changed = true
            }
            let fileKey = "name:" + (relativePath as NSString).lastPathComponent.lowercased()
            if entries[fileKey]?.width != stored.width || entries[fileKey]?.height != stored.height {
                entries[fileKey] = stored
                changed = true
            }
        }

        guard changed else { return }
        scheduleDiskPersist()
    }

    private func scheduleDiskPersist() {
        pendingSaveTask?.cancel()
        let snapshot = entries
        let targetURL = storageURL
        pendingSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await Task.detached(priority: .utility) {
                guard let data = try? JSONEncoder().encode(snapshot) else { return }
                try? data.write(to: targetURL, options: [.atomic])
            }.value
        }
    }

    public func size(forURL url: URL?, relativePath: String? = nil) -> CGSize? {
        if let url {
            let absKey = "abs:" + url.standardizedFileURL.path
            if let hit = entries[absKey] {
                return CGSize(width: hit.width, height: hit.height)
            }
        }
        if let relativePath, !relativePath.isEmpty {
            let relKey = "rel:" + relativePath.lowercased()
            if let hit = entries[relKey] {
                return CGSize(width: hit.width, height: hit.height)
            }
            let fileKey = "name:" + (relativePath as NSString).lastPathComponent.lowercased()
            if let hit = entries[fileKey] {
                return CGSize(width: hit.width, height: hit.height)
            }
        }
        if let url {
            let fileKey = "name:" + url.lastPathComponent.lowercased()
            if let hit = entries[fileKey] {
                return CGSize(width: hit.width, height: hit.height)
            }
        }
        return nil
    }
}

/// Dashed placeholder displayed for missing embedded or opened images while preserving their previous size.
public struct MissingImagePlaceholderView: View {
    public let filename: String
    public let rememberedSize: CGSize?
    public let explicitWidth: Double?
    public let explicitHeight: Double?
    public let maxHeight: CGFloat
    public let palette: TextraThemePalette

    public init(
        filename: String,
        rememberedSize: CGSize?,
        explicitWidth: Double? = nil,
        explicitHeight: Double? = nil,
        maxHeight: CGFloat = 420,
        palette: TextraThemePalette
    ) {
        self.filename = filename
        self.rememberedSize = rememberedSize
        self.explicitWidth = explicitWidth
        self.explicitHeight = explicitHeight
        self.maxHeight = maxHeight
        self.palette = palette
    }

    public var body: some View {
        placeholderSurface
    }

    @ViewBuilder
    private var placeholderSurface: some View {
        if let explicitWidth, let explicitHeight {
            placeholderBox
                .frame(width: explicitWidth, height: min(CGFloat(explicitHeight), maxHeight))
        } else if let explicitWidth {
            let aspect = validAspectRatio ?? (16.0 / 10.0)
            let targetHeight = min(maxHeight, max(64, CGFloat(explicitWidth) / aspect))
            placeholderBox
                .frame(width: explicitWidth, height: targetHeight)
        } else if let size = rememberedSize, size.width > 0, size.height > 0 {
            let aspect = size.width / size.height
            placeholderBox
                .aspectRatio(aspect, contentMode: .fit)
                .frame(maxWidth: size.width, maxHeight: min(size.height, maxHeight))
        } else {
            placeholderBox
                .frame(width: 280, height: 180)
        }
    }

    private var validAspectRatio: CGFloat? {
        guard let rememberedSize, rememberedSize.width > 0, rememberedSize.height > 0 else {
            return nil
        }
        return rememberedSize.width / rememberedSize.height
    }

    private var placeholderBox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(palette.cardBackground.opacity(0.75))
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(palette.border, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))

            VStack(spacing: 6) {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(palette.secondaryText)

                Text(filename.isEmpty ? "Image" : filename)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.75)

                Text("media.missingImage")
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(12)
        }
    }
}
