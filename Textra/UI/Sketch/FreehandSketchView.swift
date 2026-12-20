//
//  FreehandSketchView.swift
//  Textra
//
//  Interactive vector & freehand drawing sketchpad (.textrasketch) plus a compact
//  read-only preview component for inline ![[Drawing.textrasketch]] note embeds.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

private enum SketchDragMode: Equatable {
    case none
    case panning
    case movingElement
    case drawing
    case erasing
}

public struct FreehandSketchView: View {
    @Binding public var rawJSON: String
    public let fileTitle: String
    public let settings: AppSettings
    public let palette: TextraThemePalette
    public let vaultRootURL: URL?
    public let allVaultImagePaths: [String]
    public let initialTool: SketchTool?
    public let onOpenFlashcards: (() -> Void)?

    @State private var document = SketchDocument()
    @State private var activeTool: SketchTool = .pen
    @State private var strokeColorName: String = "accent"
    @State private var fillEnabled: Bool = false
    @State private var strokeWidth: Double = 2.5

    @State private var undoStack: [SketchDocument] = []
    @State private var redoStack: [SketchDocument] = []

    @State private var draftElement: SketchElement?
    @State private var selectedElementID: UUID?
    @State private var activeDragElementID: UUID?
    @State private var dragStartOrigin: CGPoint = .zero
    @State private var dragMode: SketchDragMode = .none
    @State private var dragStartWorldPoint: CGPoint? = nil
    @State private var copiedEmbed = false

    @State private var zoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero
    #if os(iOS)
    @State private var pinchBaseScale: CGFloat? = nil
    @State private var pinchBasePan: CGSize? = nil
    @State private var pinchBaseCentroid: CGPoint? = nil
    @State private var isPinching: Bool = false
    @State private var isTwoFingerPanning: Bool = false
    @State private var twoFingerPanLastCentroid: CGPoint? = nil
    @State private var isSingleFingerDragActive: Bool = false
    @State private var cancelCurrentSingleFingerDrag: Bool = false
    @State private var isToolbarCollapsed: Bool = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isTwoFingerGestureActive: Bool {
        isPinching || isTwoFingerPanning
    }
    #endif

    @State private var isTextPromptPresented = false
    @State private var pendingTextLocation: CGPoint = .zero
    @State private var textInput = ""

    @State private var isOcclusionHintPromptPresented = false
    @State private var occlusionHintInput = ""

    private let colorChoices = ["accent", "primary", "blue", "green", "orange", "red", "purple"]

    public init(
        rawJSON: Binding<String>,
        fileTitle: String,
        settings: AppSettings,
        palette: TextraThemePalette,
        vaultRootURL: URL? = nil,
        allVaultImagePaths: [String] = [],
        initialTool: SketchTool? = nil,
        onOpenFlashcards: (() -> Void)? = nil
    ) {
        self._rawJSON = rawJSON
        self.fileTitle = fileTitle
        self.settings = settings
        self.palette = palette
        self.vaultRootURL = vaultRootURL
        self.allVaultImagePaths = allVaultImagePaths
        self.initialTool = initialTool
        self.onOpenFlashcards = onOpenFlashcards
        if let initialTool {
            _activeTool = State(initialValue: initialTool)
        }
    }

    public var body: some View {
        let backgroundNSImage = loadBackgroundNSImage()

        VStack(spacing: 0) {
            #if os(iOS)
            iosTopUtilityBar
            Divider()
            #endif

            ZStack(alignment: .top) {
                GeometryReader { _ in
                    Canvas { context, canvasSize in
                        // Subtle infinite grid matching CanvasEditorView
                        let spacing = max(12, 24 * zoomScale)
                        let offsetX = panOffset.width.truncatingRemainder(dividingBy: spacing)
                        let offsetY = panOffset.height.truncatingRemainder(dividingBy: spacing)
                        var gx = offsetX
                        while gx < canvasSize.width {
                            var gy = offsetY
                            while gy < canvasSize.height {
                                let dot = CGRect(x: gx - 1, y: gy - 1, width: 2, height: 2)
                                context.fill(Path(ellipseIn: dot), with: .color(palette.secondaryText.opacity(0.16)))
                                gy += spacing
                            }
                            gx += spacing
                        }

                        context.translateBy(x: panOffset.width, y: panOffset.height)
                        context.scaleBy(x: zoomScale, y: zoomScale)

                        if let backgroundNSImage {
                            let rect = backgroundRect(for: backgroundNSImage)
                            let resolved = context.resolve(Image(textraPlatformImage: backgroundNSImage))
                            context.draw(resolved, in: rect)
                            context.stroke(
                                Path(rect),
                                with: .color(palette.border.opacity(0.6)),
                                lineWidth: 1
                            )
                        }

                        for element in document.elements {
                            SketchCanvasRenderer.draw(
                                element: element,
                                palette: palette,
                                isSelected: selectedElementID == element.id,
                                context: &context
                            )
                        }
                        if let draftElement {
                            SketchCanvasRenderer.draw(
                                element: draftElement,
                                palette: palette,
                                isSelected: false,
                                context: &context
                            )
                        }
                    }
                    .background(palette.editorBackground)
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                #if os(iOS)
                                guard !isTwoFingerGestureActive, !cancelCurrentSingleFingerDrag else { return }
                                #endif
                                handleTap(at: screenToWorld(value.location))
                            }
                    )
                    #if os(macOS)
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                handleDragChanged(value)
                            }
                            .onEnded { _ in
                                handleDragEnded()
                            }
                    )
                    .background(
                        SketchTrackpadAndKeyMonitor(
                            onScrollPan: { dx, dy in
                                panOffset = CGSize(width: panOffset.width + dx, height: panOffset.height + dy)
                                lastPanOffset = panOffset
                            },
                            onScrollZoom: { delta in
                                zoomScale = min(3.0, max(0.25, zoomScale + delta))
                            },
                            onMagnify: { factor in
                                zoomScale = min(3.0, max(0.25, zoomScale * factor))
                            },
                            onDeleteKey: {
                                deleteSelectedElement()
                            },
                            onUndo: {
                                undo()
                            },
                            onRedo: {
                                redo()
                            }
                        )
                    )
                    #elseif os(iOS)
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { value in
                                if isTwoFingerGestureActive {
                                    isSingleFingerDragActive = true
                                    cancelCurrentSingleFingerDrag = true
                                    return
                                }
                                guard !cancelCurrentSingleFingerDrag else { return }
                                isSingleFingerDragActive = true
                                handleDragChanged(value)
                            }
                            .onEnded { _ in
                                let wasCancelled = cancelCurrentSingleFingerDrag || isTwoFingerGestureActive
                                isSingleFingerDragActive = false
                                if !isTwoFingerGestureActive {
                                    cancelCurrentSingleFingerDrag = false
                                }
                                guard !wasCancelled else {
                                    dragMode = .none
                                    dragStartWorldPoint = nil
                                    draftElement = nil
                                    activeDragElementID = nil
                                    lastPanOffset = panOffset
                                    return
                                }
                                handleDragEnded()
                            }
                    )
                    .gesture(
                        TextraFocalPinchGesture(
                            onBegan: { centroid in
                                cancelInProgressSingleFingerGestureIfNeeded()
                                isPinching = true
                                pinchBaseScale = zoomScale
                                pinchBasePan = panOffset
                                pinchBaseCentroid = centroid
                            },
                            onChanged: { scale, centroid in
                                let baseScale = pinchBaseScale ?? zoomScale
                                let basePan = pinchBasePan ?? panOffset
                                let baseCentroid = pinchBaseCentroid ?? centroid
                                let newScale = min(3.0, max(0.25, baseScale * scale))
                                let ratio = newScale / max(baseScale, 0.001)
                                let newPan = CGSize(
                                    width: centroid.x - (baseCentroid.x - basePan.width) * ratio,
                                    height: centroid.y - (baseCentroid.y - basePan.height) * ratio
                                )
                                zoomScale = newScale
                                panOffset = newPan
                                lastPanOffset = newPan
                            },
                            onEnded: {
                                isPinching = false
                                pinchBaseScale = nil
                                pinchBasePan = nil
                                pinchBaseCentroid = nil
                                lastPanOffset = panOffset
                                if !isTwoFingerGestureActive && !isSingleFingerDragActive {
                                    cancelCurrentSingleFingerDrag = false
                                }
                            }
                        )
                    )
                    .gesture(
                        TextraTwoFingerPanGesture(
                            onBegan: { centroid in
                                cancelInProgressSingleFingerGestureIfNeeded()
                                isTwoFingerPanning = true
                                twoFingerPanLastCentroid = centroid
                            },
                            onChanged: { centroid in
                                let prev = twoFingerPanLastCentroid ?? centroid
                                twoFingerPanLastCentroid = centroid
                                guard !isPinching else { return }
                                let dx = centroid.x - prev.x
                                let dy = centroid.y - prev.y
                                panOffset = CGSize(width: panOffset.width + dx, height: panOffset.height + dy)
                                lastPanOffset = panOffset
                            },
                            onEnded: {
                                isTwoFingerPanning = false
                                twoFingerPanLastCentroid = nil
                                lastPanOffset = panOffset
                                if !isTwoFingerGestureActive && !isSingleFingerDragActive {
                                    cancelCurrentSingleFingerDrag = false
                                }
                            }
                        )
                    )
                    #endif
                }

                #if os(iOS)
                if !(horizontalSizeClass == .compact && isToolbarCollapsed) {
                    toolPaletteBar
                        .padding(.top, 10)
                        .padding(.horizontal, 12)
                }
                #else
                toolPaletteBar
                    .padding(.top, 12)
                    .padding(.horizontal, 16)
                #endif
            }
        }
        .onAppear {
            reloadFromRaw()
            if let initialTool {
                activeTool = initialTool
            }
        }
        .onChange(of: rawJSON) { _, newValue in
            let current = SketchCodec.encode(document)
            if newValue != current {
                document = SketchCodec.decode(newValue)
            }
        }
        .onChange(of: initialTool) { _, newTool in
            if let newTool {
                activeTool = newTool
            }
        }
        .alert("sketch.addTextLabel", isPresented: $isTextPromptPresented) {
            TextField("sketch.label", text: $textInput)
            Button("common.cancel", role: .cancel) { textInput = "" }
            Button("canvas.add") {
                let cleaned = textInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    pushUndo()
                    document.elements.append(SketchElement(
                        kind: .text,
                        x: Double(pendingTextLocation.x),
                        y: Double(pendingTextLocation.y),
                        text: cleaned,
                        strokeColor: strokeColorName,
                        strokeWidth: strokeWidth
                    ))
                    syncToJSON()
                }
                textInput = ""
            }
        }
        .alert("sketch.occlusionHint", isPresented: $isOcclusionHintPromptPresented) {
            TextField("sketch.optionalHintOrLabel", text: $occlusionHintInput)
            Button("common.cancel", role: .cancel) { occlusionHintInput = "" }
            Button("common.save") {
                if let selectedElementID,
                   let idx = document.elements.firstIndex(where: { $0.id == selectedElementID && $0.kind == .occlusion }) {
                    pushUndo()
                    let cleaned = occlusionHintInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    document.elements[idx].occlusionHint = cleaned.isEmpty ? nil : cleaned
                    syncToJSON()
                }
                occlusionHintInput = ""
            }
        }
    }

    // MARK: - Tool Bar

    #if os(iOS)
    private var iosTopUtilityBar: some View {
        HStack(spacing: 6) {
            Button { undo() } label: {
                TextraToolbarIconLabel(systemName: "arrow.uturn.backward", isActive: false, palette: palette)
                    .opacity(undoStack.isEmpty ? 0.45 : 1.0)
            }
            .buttonStyle(.plain)
            .disabled(undoStack.isEmpty)

            Button { redo() } label: {
                TextraToolbarIconLabel(systemName: "arrow.uturn.forward", isActive: false, palette: palette)
                    .opacity(redoStack.isEmpty ? 0.45 : 1.0)
            }
            .buttonStyle(.plain)
            .disabled(redoStack.isEmpty)

            if selectedElementID != nil {
                Button(role: .destructive) {
                    deleteSelectedElement()
                } label: {
                    TextraToolbarIconLabel(systemName: "delete.left", semanticTint: .red, palette: palette)
                }
                .buttonStyle(.plain)
            }

            Button(role: .destructive) {
                pushUndo()
                document.elements.removeAll()
                selectedElementID = nil
                syncToJSON()
            } label: {
                TextraToolbarIconLabel(systemName: "trash", semanticTint: .red, palette: palette)
            }
            .buttonStyle(.plain)

            Button {
                TextraPasteboard.copyString("![[\(fileTitle).textrasketch]]")
                copiedEmbed = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedEmbed = false }
            } label: {
                TextraToolbarIconLabel(systemName: "doc.on.doc", isActive: copiedEmbed, palette: palette)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 6)

            Button { zoomScale = max(0.25, zoomScale - 0.15) } label: {
                TextraToolbarIconLabel(systemName: "minus.magnifyingglass", isActive: false, palette: palette)
            }
            .buttonStyle(.plain)

            Text(verbatim: "\(Int((zoomScale * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.primaryText)
                .frame(minWidth: 36)

            Button { zoomScale = min(3.0, zoomScale + 0.15) } label: {
                TextraToolbarIconLabel(systemName: "plus.magnifyingglass", isActive: false, palette: palette)
            }
            .buttonStyle(.plain)

            Button {
                zoomScale = 1.0
                panOffset = .zero
                lastPanOffset = .zero
            } label: {
                TextraToolbarIconLabel(systemName: "arrow.counterclockwise", isActive: false, palette: palette)
            }
            .buttonStyle(.plain)

            if horizontalSizeClass == .compact {
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        isToolbarCollapsed.toggle()
                    }
                } label: {
                    TextraToolbarIconLabel(
                        systemName: isToolbarCollapsed ? "chevron.down" : "chevron.up",
                        isActive: !isToolbarCollapsed,
                        palette: palette
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(palette.sidebarBackground.opacity(0.85))
    }
    #endif

    private var toolPaletteBar: some View {
        let occlusionCount = document.elements.filter { $0.kind == .occlusion }.count
        let selectedOcclusion = document.elements.first(where: { $0.id == selectedElementID && $0.kind == .occlusion })

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(SketchTool.allCases) { tool in
                    Button {
                        activeTool = tool
                    } label: {
                        Image(systemName: iconForTool(tool))
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 26, height: 24)
                            .background(activeTool == tool ? palette.accent.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                            .foregroundStyle(activeTool == tool ? palette.accent : palette.primaryText)
                    }
                    .buttonStyle(.plain)
                    .help(toolHelpTitle(tool))
                }

                Divider().frame(height: 18)

                Menu {
                    ForEach(colorChoices, id: \.self) { name in
                        Button(name.capitalized) { strokeColorName = name }
                    }
                } label: {
                    Circle()
                        .fill(SketchCanvasRenderer.resolveColor(strokeColorName, palette: palette))
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(palette.border, lineWidth: 1))
                }
                .textraBorderlessMenuStyle()
                .frame(width: 28)

                Toggle("sketch.fill", isOn: $fillEnabled)
                    .textraCheckboxToggleStyle()
                    .font(.caption)

                Slider(value: $strokeWidth, in: 1...8, step: 0.5)
                    .frame(width: 68)

                Divider().frame(height: 18)

                Menu {
                    if allVaultImagePaths.isEmpty {
                        Text("sketch.noImagesFoundIn")
                    } else {
                        ForEach(allVaultImagePaths, id: \.self) { imgPath in
                            Button((imgPath as NSString).lastPathComponent) {
                                setBackgroundImage(relativePath: imgPath)
                            }
                        }
                    }
                    if document.backgroundImagePath != nil {
                        Divider()
                        Button("sketch.clearBackgroundImage", role: .destructive) {
                            pushUndo()
                            document.backgroundImagePath = nil
                            document.backgroundImageWidth = nil
                            document.backgroundImageHeight = nil
                            syncToJSON()
                        }
                    }
                } label: {
                    Label(document.backgroundImagePath == nil ? L10n.tr("sketch.bgImage") : L10n.tr("sketch.bgSet"), systemImage: "photo.badge.plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(document.backgroundImagePath != nil ? palette.accent : nil)
                .help("sketch.setOrChangeBackground")

                if occlusionCount > 0 {
                    Toggle("reading.hideAll", isOn: Binding(
                        get: { document.occlusionHideAll ?? true },
                        set: { newValue in
                            pushUndo()
                            document.occlusionHideAll = newValue
                            syncToJSON()
                        }
                    ))
                    .textraCheckboxToggleStyle()
                    .font(.caption)
                    .help("sketch.hideAllAnkiHide")

                    if let onOpenFlashcards {
                        Button {
                            onOpenFlashcards()
                        } label: {
                            Label("Review (\(occlusionCount))", systemImage: "rectangle.stack.badge.play")
                                .font(.caption)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }

                if let selectedOcclusion {
                    Button {
                        occlusionHintInput = selectedOcclusion.occlusionHint ?? ""
                        isOcclusionHintPromptPresented = true
                    } label: {
                        Label("sketch.hint", systemImage: "tag")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("sketch.editHintForSelected")
                }

                #if os(macOS)
                Divider().frame(height: 18)

                Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(undoStack.isEmpty)

                Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(redoStack.isEmpty)

                if selectedElementID != nil {
                    Button(role: .destructive) {
                        deleteSelectedElement()
                    } label: {
                        Image(systemName: "delete.left")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("sketch.deleteSelectedElementBackspace")
                }

                Button(role: .destructive) {
                    pushUndo()
                    document.elements.removeAll()
                    selectedElementID = nil
                    syncToJSON()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("sketch.clearAll")

                Button { zoomScale = max(0.25, zoomScale - 0.15) } label: { Image(systemName: "minus.magnifyingglass") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Text(verbatim: "\(Int((zoomScale * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 42)

                Button { zoomScale = min(3.0, zoomScale + 0.15) } label: { Image(systemName: "plus.magnifyingglass") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Button("canvas.reset") {
                    zoomScale = 1.0
                    panOffset = .zero
                    lastPanOffset = .zero
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    TextraPasteboard.copyString("![[\(fileTitle).textrasketch]]")
                    copiedEmbed = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedEmbed = false }
                } label: {
                    Label(copiedEmbed ? L10n.tr("sketch.copied") : L10n.tr("sketch.copyEmbed"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                #endif
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        #if os(iOS)
        .textraHorizontalEdgeFade()
        #endif
        .textraSurface(settings: settings, cornerRadius: 12)
    }

    private func loadBackgroundNSImage() -> TextraPlatformImage? {
        guard let path = document.backgroundImagePath,
              let vaultRootURL else {
            return nil
        }
        let fullURL = vaultRootURL.appendingPathComponent(path)
        return TextraImageLoader.decodeImage(at: fullURL)
    }

    private func backgroundRect(for image: TextraPlatformImage) -> CGRect {
        let natural = TextraImageLoader.pixelSize(of: image)
        let w = document.backgroundImageWidth ?? max(200, Double(natural.width))
        let h = document.backgroundImageHeight ?? max(150, Double(natural.height))
        let fitted = SketchCanvasRenderer.fittedBackgroundSize(rawWidth: w, rawHeight: h)
        return CGRect(x: 40, y: 76, width: fitted.width, height: fitted.height)
    }

    private func setBackgroundImage(relativePath: String) {
        pushUndo()
        document.backgroundImagePath = relativePath
        if let vaultRootURL,
           let img = TextraImageLoader.decodeImage(at: vaultRootURL.appendingPathComponent(relativePath)) {
            let natural = TextraImageLoader.pixelSize(of: img)
            if natural.width > 0, natural.height > 0 {
                let fitted = SketchCanvasRenderer.fittedBackgroundSize(
                    rawWidth: Double(natural.width),
                    rawHeight: Double(natural.height)
                )
                document.backgroundImageWidth = Double(fitted.width)
                document.backgroundImageHeight = Double(fitted.height)
            }
        }
        syncToJSON()
    }

    private func nextOcclusionIndex() -> Int {
        let maxExisting = document.elements
            .filter { $0.kind == .occlusion }
            .compactMap(\.occlusionIndex)
            .max() ?? 0
        return max(maxExisting + 1, document.elements.filter { $0.kind == .occlusion }.count + 1)
    }

    private func toolHelpTitle(_ tool: SketchTool) -> String {
        switch tool {
        case .occlusion: return "Occlusion Mask (Anki Image Occlusion)"
        default: return tool.rawValue.capitalized
        }
    }

    // MARK: - Coordinate Conversion & Gestures

    private func screenToWorld(_ pt: CGPoint) -> CGPoint {
        let scale = max(zoomScale, 0.2)
        return CGPoint(
            x: (pt.x - panOffset.width) / scale,
            y: (pt.y - panOffset.height) / scale
        )
    }

    private func handleTap(at point: CGPoint) {
        if activeTool == .text {
            pendingTextLocation = point
            textInput = ""
            isTextPromptPresented = true
            return
        }
        if activeTool == .eraser {
            if let hit = hitTestElement(at: point) {
                pushUndo()
                document.elements.removeAll { $0.id == hit.id }
                if selectedElementID == hit.id { selectedElementID = nil }
                syncToJSON()
            }
            return
        }
        if activeTool == .select {
            selectedElementID = hitTestElement(at: point)?.id
        }
    }

    private func handleDragChanged(_ value: DragGesture.Value) {
        let scale = max(zoomScale, 0.2)
        if dragStartWorldPoint == nil {
            dragStartWorldPoint = screenToWorld(value.startLocation)
        }
        let worldStart = dragStartWorldPoint ?? screenToWorld(value.startLocation)
        let worldLocation = screenToWorld(value.location)
        let worldDx = Double(value.translation.width / scale)
        let worldDy = Double(value.translation.height / scale)

        if dragMode == .none {
            switch activeTool {
            case .select:
                if let hit = hitTestElement(at: worldStart) {
                    #if os(iOS)
                    if hit.id == selectedElementID {
                        pushUndo()
                        activeDragElementID = hit.id
                        dragStartOrigin = CGPoint(x: hit.x, y: hit.y)
                        dragMode = .movingElement
                    } else {
                        // Swiping across an unselected element pans the board instead of grabbing it.
                        dragMode = .panning
                    }
                    #else
                    pushUndo()
                    activeDragElementID = hit.id
                    selectedElementID = hit.id
                    dragStartOrigin = CGPoint(x: hit.x, y: hit.y)
                    dragMode = .movingElement
                    #endif
                } else {
                    dragMode = .panning
                }
            case .eraser:
                dragMode = .erasing
            case .text:
                dragMode = .panning
            case .pen, .rectangle, .ellipse, .diamond, .line, .arrow, .occlusion:
                dragMode = .drawing
            }
        }

        switch dragMode {
        case .none:
            break

        case .panning:
            panOffset = CGSize(
                width: lastPanOffset.width + value.translation.width,
                height: lastPanOffset.height + value.translation.height
            )

        case .movingElement:
            if let activeDragElementID,
               let idx = document.elements.firstIndex(where: { $0.id == activeDragElementID }) {
                document.elements[idx].x = Double(dragStartOrigin.x) + worldDx
                document.elements[idx].y = Double(dragStartOrigin.y) + worldDy
            }

        case .erasing:
            if let hit = hitTestElement(at: worldLocation) {
                if draftElement == nil {
                    pushUndo()
                    draftElement = hit
                }
                document.elements.removeAll { $0.id == hit.id }
                if selectedElementID == hit.id { selectedElementID = nil }
            }

        case .drawing:
            if activeTool == .pen {
                let pt = SketchPoint(x: Double(worldLocation.x), y: Double(worldLocation.y))
                if draftElement == nil {
                    let start = SketchPoint(x: Double(worldStart.x), y: Double(worldStart.y))
                    draftElement = SketchElement(
                        kind: .freehand,
                        points: [start, pt],
                        strokeColor: strokeColorName,
                        strokeWidth: strokeWidth
                    )
                } else {
                    draftElement?.points.append(pt)
                }
            } else {
                let kind: SketchElementKind
                switch activeTool {
                case .rectangle: kind = .rectangle
                case .ellipse: kind = .ellipse
                case .diamond: kind = .diamond
                case .line: kind = .line
                case .arrow: kind = .arrow
                case .occlusion: kind = .occlusion
                default: kind = .rectangle
                }

                let rawW = Double(worldLocation.x - worldStart.x)
                let rawH = Double(worldLocation.y - worldStart.y)
                var finalW = rawW
                var finalH = rawH

                #if os(macOS)
                if NSEvent.modifierFlags.contains(.shift) {
                    if kind == .line || kind == .arrow {
                        // Snap line/arrow direction to clean 45-degree increments.
                        let len = hypot(rawW, rawH)
                        let angle = atan2(rawH, rawW)
                        let snapped = (angle / (.pi / 4)).rounded() * (.pi / 4)
                        finalW = len * cos(snapped)
                        finalH = len * sin(snapped)
                    } else {
                        // Constrain shapes to equal width and height (squares, circles, regular diamonds).
                        let side = max(abs(rawW), abs(rawH))
                        finalW = rawW < 0 ? -side : side
                        finalH = rawH < 0 ? -side : side
                    }
                }
                #endif

                draftElement = SketchElement(
                    kind: kind,
                    x: Double(worldStart.x),
                    y: Double(worldStart.y),
                    width: finalW,
                    height: finalH,
                    strokeColor: strokeColorName,
                    fillColor: kind == .occlusion ? strokeColorName : (fillEnabled ? strokeColorName : nil),
                    strokeWidth: strokeWidth,
                    occlusionIndex: kind == .occlusion ? nextOcclusionIndex() : nil
                )
            }
        }
    }

    private func handleDragEnded() {
        let finishedMode = dragMode
        dragMode = .none
        dragStartWorldPoint = nil
        lastPanOffset = panOffset

        switch finishedMode {
        case .erasing:
            draftElement = nil
            syncToJSON()
        case .movingElement:
            if let dragID = activeDragElementID,
               let idx = document.elements.firstIndex(where: { $0.id == dragID }) {
                if document.elements[idx].kind == .freehand {
                    let dx = document.elements[idx].x
                    let dy = document.elements[idx].y
                    document.elements[idx].points = document.elements[idx].points.map {
                        SketchPoint(x: $0.x + dx, y: $0.y + dy)
                    }
                    document.elements[idx].x = 0
                    document.elements[idx].y = 0
                }
                syncToJSON()
            }
            activeDragElementID = nil
        case .drawing:
            if let draft = draftElement {
                pushUndo()
                document.elements.append(draft)
                draftElement = nil
                syncToJSON()
            }
        case .panning, .none:
            draftElement = nil
            activeDragElementID = nil
        }
    }

    #if os(iOS)
    private func cancelInProgressSingleFingerGestureIfNeeded() {
        if isSingleFingerDragActive {
            cancelCurrentSingleFingerDrag = true
        }
        switch dragMode {
        case .movingElement:
            if let dragID = activeDragElementID,
               let idx = document.elements.firstIndex(where: { $0.id == dragID }) {
                document.elements[idx].x = Double(dragStartOrigin.x)
                document.elements[idx].y = Double(dragStartOrigin.y)
            }
            if !undoStack.isEmpty {
                undoStack.removeLast()
            }
        case .erasing:
            if draftElement != nil, let prev = undoStack.popLast() {
                document = prev
            }
        case .drawing, .panning, .none:
            break
        }
        draftElement = nil
        activeDragElementID = nil
        dragMode = .none
        dragStartWorldPoint = nil
        lastPanOffset = panOffset
    }
    #endif

    private func deleteSelectedElement() {
        guard let selectedElementID,
              document.elements.contains(where: { $0.id == selectedElementID }) else { return }
        pushUndo()
        document.elements.removeAll { $0.id == selectedElementID }
        self.selectedElementID = nil
        syncToJSON()
    }

    private func hitTestElement(at point: CGPoint) -> SketchElement? {
        for element in document.elements.reversed() {
            let bounds = elementBounds(element).insetBy(dx: -10, dy: -10)
            if bounds.contains(point) {
                return element
            }
        }
        return nil
    }

    private func elementBounds(_ el: SketchElement) -> CGRect {
        switch el.kind {
        case .freehand:
            guard !el.points.isEmpty else { return .zero }
            let xs = el.points.map { $0.x + el.x }
            let ys = el.points.map { $0.y + el.y }
            let minX = xs.min() ?? 0
            let maxX = xs.max() ?? 0
            let minY = ys.min() ?? 0
            let maxY = ys.max() ?? 0
            return CGRect(x: minX, y: minY, width: max(12, maxX - minX), height: max(12, maxY - minY))
        case .text:
            return CGRect(x: el.x - 10, y: el.y - 12, width: 120, height: 28)
        default:
            let minX = min(el.x, el.x + el.width)
            let minY = min(el.y, el.y + el.height)
            return CGRect(x: minX, y: minY, width: abs(el.width), height: abs(el.height))
        }
    }

    // MARK: - History & Sync

    private func pushUndo() {
        undoStack.append(document)
        if undoStack.count > 40 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func undo() {
        guard let prev = undoStack.popLast() else { return }
        draftElement = nil
        activeDragElementID = nil
        redoStack.append(document)
        document = prev
        if let selected = selectedElementID, !document.elements.contains(where: { $0.id == selected }) {
            selectedElementID = nil
        }
        syncToJSON()
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        draftElement = nil
        activeDragElementID = nil
        undoStack.append(document)
        document = next
        if let selected = selectedElementID, !document.elements.contains(where: { $0.id == selected }) {
            selectedElementID = nil
        }
        syncToJSON()
    }

    private func reloadFromRaw() {
        document = SketchCodec.decode(rawJSON)
    }

    private func syncToJSON() {
        rawJSON = SketchCodec.encode(document)
    }

    private func iconForTool(_ tool: SketchTool) -> String {
        switch tool {
        case .select: return "cursorarrow"
        case .pen: return "scribble.variable"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .diamond: return "diamond"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .text: return "textformat"
        case .occlusion: return "rectangle.dashed.badge.record"
        case .eraser: return "eraser"
        }
    }
}

/// Compact read-only sketch renderer used when embedding `![[Drawing.textrasketch]]` in ReadingView
/// and when previewing `.textrasketch` snapshots in File Recovery.
public struct FreehandSketchPreviewView: View {
    public let document: SketchDocument
    public let palette: TextraThemePalette
    public let vaultRootURL: URL?
    public let fixedHeight: CGFloat?

    public init(
        document: SketchDocument,
        palette: TextraThemePalette,
        vaultRootURL: URL? = nil,
        fixedHeight: CGFloat? = 280
    ) {
        self.document = document
        self.palette = palette
        self.vaultRootURL = vaultRootURL
        self.fixedHeight = fixedHeight
    }

    public var body: some View {
        let bgImage: TextraPlatformImage? = {
            guard let path = document.backgroundImagePath, let vaultRootURL else { return nil }
            return TextraImageLoader.decodeImage(at: vaultRootURL.appendingPathComponent(path))
        }()

        let content = ZStack {
            if document.elements.isEmpty && bgImage == nil {
                palette.editorBackground
                Text(verbatim: "Empty Sketch")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Canvas { context, size in
                    let worldBounds = SketchCanvasRenderer.contentBoundingRect(document: document, backgroundImage: bgImage)
                    if !worldBounds.isEmpty && worldBounds.width > 1 && worldBounds.height > 1 {
                        let scale = min((size.width - 20) / worldBounds.width, (size.height - 20) / worldBounds.height, 1.4)
                        let tx = (size.width - worldBounds.width * scale) / 2 - worldBounds.minX * scale
                        let ty = (size.height - worldBounds.height * scale) / 2 - worldBounds.minY * scale
                        context.translateBy(x: tx, y: ty)
                        context.scaleBy(x: scale, y: scale)
                    }

                    if let bgImage {
                        let bgRect = SketchCanvasRenderer.backgroundRect(document: document, image: bgImage)
                        context.draw(context.resolve(Image(textraPlatformImage: bgImage)), in: bgRect)
                    }

                    for element in document.elements {
                        SketchCanvasRenderer.draw(
                            element: element,
                            palette: palette,
                            isSelected: false,
                            context: &context
                        )
                    }
                }
            }
        }

        if let fixedHeight {
            content
                .frame(height: fixedHeight)
                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(palette.border, lineWidth: 1)
                )
                .clipped()
        } else {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.editorBackground)
                .clipped()
        }
    }
}

/// Interactive Image Occlusion review canvas rendered inside SM-2 Flashcards Review.
public struct FreehandOcclusionCardView: View {
    public let document: SketchDocument
    public let vaultRootURL: URL?
    public let targetElementID: UUID
    public let hideAll: Bool
    public let isAnswerRevealed: Bool
    public let palette: TextraThemePalette

    public init(
        document: SketchDocument,
        vaultRootURL: URL?,
        targetElementID: UUID,
        hideAll: Bool,
        isAnswerRevealed: Bool,
        palette: TextraThemePalette
    ) {
        self.document = document
        self.vaultRootURL = vaultRootURL
        self.targetElementID = targetElementID
        self.hideAll = hideAll
        self.isAnswerRevealed = isAnswerRevealed
        self.palette = palette
    }

    public var body: some View {
        let bgImage: TextraPlatformImage? = {
            guard let path = document.backgroundImagePath, let vaultRootURL else { return nil }
            return TextraImageLoader.decodeImage(at: vaultRootURL.appendingPathComponent(path))
        }()

        Canvas { context, size in
            let worldBounds = SketchCanvasRenderer.contentBoundingRect(document: document, backgroundImage: bgImage)
            if !worldBounds.isEmpty && worldBounds.width > 1 && worldBounds.height > 1 {
                let scale = min((size.width - 24) / worldBounds.width, (size.height - 24) / worldBounds.height, 2.0)
                let tx = (size.width - worldBounds.width * scale) / 2 - worldBounds.minX * scale
                let ty = (size.height - worldBounds.height * scale) / 2 - worldBounds.minY * scale
                context.translateBy(x: tx, y: ty)
                context.scaleBy(x: scale, y: scale)
            }

            if let bgImage {
                let bgRect = SketchCanvasRenderer.backgroundRect(document: document, image: bgImage)
                context.draw(context.resolve(Image(textraPlatformImage: bgImage)), in: bgRect)
            }

            for element in document.elements where element.kind != .occlusion {
                SketchCanvasRenderer.draw(
                    element: element,
                    palette: palette,
                    isSelected: false,
                    context: &context
                )
            }

            for element in document.elements where element.kind == .occlusion {
                let rect = SketchCanvasRenderer.normalizedRect(element)
                let path = Path(roundedRect: rect, cornerRadius: 5)
                let isTarget = element.id == targetElementID

                if isTarget {
                    if isAnswerRevealed {
                        context.fill(path, with: .color(Color.green.opacity(0.10)))
                        context.stroke(
                            path,
                            with: .color(.green),
                            style: StrokeStyle(lineWidth: 2.5, dash: [6, 4])
                        )
                    } else {
                        context.fill(path, with: .color(palette.accent))
                        context.stroke(path, with: .color(Color.white.opacity(0.85)), lineWidth: 2)
                        let label = element.occlusionHint?.isEmpty == false
                            ? "? \(element.occlusionHint!)"
                            : "?"
                        context.draw(
                            Text(label)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Color.white),
                            at: CGPoint(x: rect.midX, y: rect.midY),
                            anchor: .center
                        )
                    }
                } else if hideAll {
                    context.fill(path, with: .color(palette.secondaryText.opacity(0.88)))
                    context.stroke(path, with: .color(palette.border), lineWidth: 1.5)
                    let idxText = element.occlusionIndex.map { "#\($0)" } ?? "•••"
                    context.draw(
                        Text(idxText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.9)),
                        at: CGPoint(x: rect.midX, y: rect.midY),
                        anchor: .center
                    )
                } else {
                    context.stroke(
                        path,
                        with: .color(palette.secondaryText.opacity(0.45)),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
                }
            }
        }
        .frame(minHeight: 300, maxHeight: 420)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(palette.border.opacity(0.55), lineWidth: 1)
        )
        .clipped()
    }
}

private enum SketchCanvasRenderer {
    static func fittedBackgroundSize(rawWidth: Double, rawHeight: Double) -> CGSize {
        let maxW = 920.0
        let scale = rawWidth > maxW ? (maxW / rawWidth) : 1.0
        return CGSize(width: rawWidth * scale, height: rawHeight * scale)
    }

    static func backgroundRect(document: SketchDocument, image: TextraPlatformImage) -> CGRect {
        let natural = TextraImageLoader.pixelSize(of: image)
        let w = document.backgroundImageWidth ?? max(200, Double(natural.width))
        let h = document.backgroundImageHeight ?? max(150, Double(natural.height))
        let fitted = fittedBackgroundSize(rawWidth: w, rawHeight: h)
        return CGRect(x: 40, y: 76, width: fitted.width, height: fitted.height)
    }

    static func contentBoundingRect(document: SketchDocument, backgroundImage: TextraPlatformImage?) -> CGRect {
        var unionRect: CGRect?
        if let backgroundImage {
            unionRect = backgroundRect(document: document, image: backgroundImage)
        }
        for el in document.elements {
            let b = selectionBounds(el)
            if !b.isEmpty {
                unionRect = unionRect?.union(b) ?? b
            }
        }
        return unionRect ?? .zero
    }
    static func resolveColor(_ name: String, palette: TextraThemePalette) -> Color {
        switch name.lowercased() {
        case "accent": return palette.accent
        case "primary": return palette.primaryText
        case "blue": return .blue
        case "green": return .green
        case "orange": return .orange
        case "red": return .red
        case "purple": return .purple
        default: return palette.accent
        }
    }

    static func draw(
        element: SketchElement,
        palette: TextraThemePalette,
        isSelected: Bool,
        context: inout GraphicsContext
    ) {
        let strokeColor = resolveColor(element.strokeColor, palette: palette)
        let style = StrokeStyle(lineWidth: CGFloat(element.strokeWidth), lineCap: .round, lineJoin: .round)

        switch element.kind {
        case .freehand:
            guard element.points.count >= 2 else { return }
            var path = Path()
            path.move(to: CGPoint(x: element.points[0].x + element.x, y: element.points[0].y + element.y))
            for pt in element.points.dropFirst() {
                path.addLine(to: CGPoint(x: pt.x + element.x, y: pt.y + element.y))
            }
            context.stroke(path, with: .color(strokeColor), style: style)

        case .rectangle:
            let rect = normalizedRect(element)
            let path = Path(roundedRect: rect, cornerRadius: 4)
            if let fill = element.fillColor {
                context.fill(path, with: .color(resolveColor(fill, palette: palette).opacity(0.18)))
            }
            context.stroke(path, with: .color(strokeColor), style: style)

        case .ellipse:
            let rect = normalizedRect(element)
            let path = Path(ellipseIn: rect)
            if let fill = element.fillColor {
                context.fill(path, with: .color(resolveColor(fill, palette: palette).opacity(0.18)))
            }
            context.stroke(path, with: .color(strokeColor), style: style)

        case .diamond:
            let rect = normalizedRect(element)
            var path = Path()
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            path.closeSubpath()
            if let fill = element.fillColor {
                context.fill(path, with: .color(resolveColor(fill, palette: palette).opacity(0.18)))
            }
            context.stroke(path, with: .color(strokeColor), style: style)

        case .line, .arrow:
            let p1 = CGPoint(x: element.x, y: element.y)
            let p2 = CGPoint(x: element.x + element.width, y: element.y + element.height)
            let sw = CGFloat(element.strokeWidth)
            let dist = hypot(p2.x - p1.x, p2.y - p1.y)
            let angle = atan2(p2.y - p1.y, p2.x - p1.x)

            var shaftEnd = p2
            if element.kind == .arrow && dist > sw * 2.5 {
                let pullback = sw * 0.45
                shaftEnd = CGPoint(x: p2.x - pullback * cos(angle), y: p2.y - pullback * sin(angle))
            }

            var path = Path()
            path.move(to: p1)
            path.addLine(to: shaftEnd)
            context.stroke(path, with: .color(strokeColor), style: style)
            if element.kind == .arrow && dist > 1 {
                let headLen = max(12, 8 + sw * 3.0)
                let a1 = CGPoint(x: p2.x - headLen * cos(angle - .pi / 6), y: p2.y - headLen * sin(angle - .pi / 6))
                let a2 = CGPoint(x: p2.x - headLen * cos(angle + .pi / 6), y: p2.y - headLen * sin(angle + .pi / 6))
                var filledHead = Path()
                filledHead.move(to: p2)
                filledHead.addLine(to: a1)
                filledHead.addLine(to: a2)
                filledHead.closeSubpath()
                context.fill(filledHead, with: .color(strokeColor))

                var wingStroke = Path()
                wingStroke.move(to: a1)
                wingStroke.addLine(to: p2)
                wingStroke.addLine(to: a2)
                context.stroke(wingStroke, with: .color(strokeColor), style: style)
            }

        case .text:
            context.draw(
                Text(element.text ?? "")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(strokeColor),
                at: CGPoint(x: element.x, y: element.y),
                anchor: .leading
            )

        case .occlusion:
            let rect = normalizedRect(element)
            let path = Path(roundedRect: rect, cornerRadius: 5)
            let baseColor = strokeColor
            context.fill(path, with: .color(baseColor.opacity(0.68)))
            context.stroke(path, with: .color(baseColor), lineWidth: 2)
            let badgeText: String = {
                let num = element.occlusionIndex.map { "#\($0)" } ?? "Mask"
                if let hint = element.occlusionHint, !hint.isEmpty {
                    return "\(num) • \(hint)"
                }
                return num
            }()
            context.draw(
                Text(badgeText)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.white),
                at: CGPoint(x: rect.midX, y: rect.midY),
                anchor: .center
            )
        }

        if isSelected {
            let rect = selectionBounds(element)
            if rect.width > 0 || rect.height > 0 {
                context.stroke(
                    Path(rect.insetBy(dx: -6, dy: -6)),
                    with: .color(palette.accent),
                    style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])
                )
            }
        }
    }

    private static func selectionBounds(_ el: SketchElement) -> CGRect {
        switch el.kind {
        case .freehand:
            guard !el.points.isEmpty else { return .zero }
            let xs = el.points.map { $0.x + el.x }
            let ys = el.points.map { $0.y + el.y }
            let minX = xs.min() ?? 0
            let maxX = xs.max() ?? 0
            let minY = ys.min() ?? 0
            let maxY = ys.max() ?? 0
            return CGRect(x: minX, y: minY, width: max(8, maxX - minX), height: max(8, maxY - minY))
        case .text:
            return CGRect(x: el.x - 4, y: el.y - 10, width: max(60, Double((el.text?.count ?? 4) * 9)), height: 22)
        default:
            return normalizedRect(el)
        }
    }

    static func normalizedRect(_ el: SketchElement) -> CGRect {
        let minX = min(el.x, el.x + el.width)
        let minY = min(el.y, el.y + el.height)
        return CGRect(x: minX, y: minY, width: abs(el.width), height: abs(el.height))
    }
}

#if os(macOS)
/// Captures two-finger trackpad scroll pan, pinch-to-zoom, and Backspace deletion for the sketchpad.
private struct SketchTrackpadAndKeyMonitor: NSViewRepresentable {
    let onScrollPan: (CGFloat, CGFloat) -> Void
    let onScrollZoom: (CGFloat) -> Void
    let onMagnify: (CGFloat) -> Void
    let onDeleteKey: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void

    func makeNSView(context: Context) -> MonitorNSView {
        let view = MonitorNSView()
        view.onScrollPan = onScrollPan
        view.onScrollZoom = onScrollZoom
        view.onMagnify = onMagnify
        view.onDeleteKey = onDeleteKey
        view.onUndo = onUndo
        view.onRedo = onRedo
        return view
    }

    func updateNSView(_ nsView: MonitorNSView, context: Context) {
        nsView.onScrollPan = onScrollPan
        nsView.onScrollZoom = onScrollZoom
        nsView.onMagnify = onMagnify
        nsView.onDeleteKey = onDeleteKey
        nsView.onUndo = onUndo
        nsView.onRedo = onRedo
    }

    final class MonitorNSView: NSView {
        var onScrollPan: ((CGFloat, CGFloat) -> Void)?
        var onScrollZoom: ((CGFloat) -> Void)?
        var onMagnify: ((CGFloat) -> Void)?
        var onDeleteKey: (() -> Void)?
        var onUndo: (() -> Void)?
        var onRedo: (() -> Void)?
        private nonisolated(unsafe) var eventMonitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }

            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify, .keyDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window else {
                    return event
                }

                if event.type == .keyDown {
                    let editingText = (window.firstResponder is NSTextView) || (window.firstResponder is NSTextField)
                    if !editingText && window.attachedSheet == nil {
                        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                        let isZKey = event.keyCode == 6 || event.charactersIgnoringModifiers?.lowercased() == "z"
                        if isZKey && mods == .command {
                            DispatchQueue.main.async {
                                self.onUndo?()
                            }
                            return nil
                        }
                        if isZKey && mods == [.command, .shift] {
                            DispatchQueue.main.async {
                                self.onRedo?()
                            }
                            return nil
                        }
                        let isDelete = event.keyCode == 51 || event.keyCode == 117
                        if isDelete {
                            DispatchQueue.main.async {
                                self.onDeleteKey?()
                            }
                            return nil
                        }
                    }
                    return event
                }

                let localPoint = self.convert(event.locationInWindow, from: nil)
                guard self.bounds.contains(localPoint) else {
                    return event
                }

                if event.type == .magnify {
                    let factor = max(0.5, 1.0 + event.magnification)
                    DispatchQueue.main.async {
                        self.onMagnify?(factor)
                    }
                    return nil
                }

                if event.type == .scrollWheel {
                    let isZoomModifier = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option)
                    if isZoomModifier {
                        let delta = event.hasPreciseScrollingDeltas
                            ? event.scrollingDeltaY * 0.005
                            : event.scrollingDeltaY * 0.05
                        DispatchQueue.main.async {
                            self.onScrollZoom?(delta)
                        }
                    } else {
                        let dx = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaX * 12
                        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12
                        DispatchQueue.main.async {
                            self.onScrollPan?(dx, dy)
                        }
                    }
                    return nil
                }
                return event
            }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil {
                removeMonitor()
            }
            super.viewWillMove(toWindow: newWindow)
        }

        deinit {
            if let monitor = eventMonitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        private func removeMonitor() {
            if let monitor = eventMonitor {
                NSEvent.removeMonitor(monitor)
                eventMonitor = nil
            }
        }
    }
}
#endif
