//
//  CanvasEditorView.swift
//  Textra
//
//  Interactive infinite 2D board conforming to JSON Canvas 1.0 (.canvas).
//  Supports Text, Note (File), Link, and Group nodes, bezier edges, zoom/pan,
//  snap-to-grid, resizing, color presets (1–6), and undo/redo.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

public struct CanvasEditorView: View {
    @Binding public var rawJSON: String
    public let settings: AppSettings
    public let palette: TextraThemePalette
    public let availableNotes: [String]
    public let readNoteExcerpt: (String) -> String
    public let onOpenNote: (String) -> Void

    @State private var document = JSONCanvasDocument()
    @State private var undoStack: [JSONCanvasDocument] = []
    @State private var redoStack: [JSONCanvasDocument] = []

    @State private var selectedNodeID: String?
    @State private var selectedEdgeID: String?
    @State private var pendingEdgeSourceID: String?
    @State private var isConnectMode = false
    @State private var snapToGrid = true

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

    private var isTwoFingerGestureActive: Bool {
        isPinching || isTwoFingerPanning
    }
    #endif

    @State private var activeDragNodeID: String?
    @State private var activeDragStartOrigin: CGPoint = .zero
    @State private var activeResizeNodeID: String?
    @State private var activeResizeStartSize: CGSize = .zero

    @State private var isNotePickerPresented = false
    @State private var isLinkPromptPresented = false
    @State private var newLinkURL = "https://"

    public init(
        rawJSON: Binding<String>,
        settings: AppSettings,
        palette: TextraThemePalette,
        availableNotes: [String],
        readNoteExcerpt: @escaping (String) -> String,
        onOpenNote: @escaping (String) -> Void
    ) {
        self._rawJSON = rawJSON
        self.settings = settings
        self.palette = palette
        self.availableNotes = availableNotes
        self.readNoteExcerpt = readNoteExcerpt
        self.onOpenNote = onOpenNote
    }

    public var body: some View {
        VStack(spacing: 0) {
            #if os(iOS)
            iosTopUtilityBar
            Divider()
            #endif

            ZStack(alignment: .top) {
                GeometryReader { geo in
                    let viewportCenter = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)

                    ZStack {
                        canvasGridBackdrop(size: geo.size)

                        // Edges layer
                        Canvas { context, _ in
                            for edge in document.edges {
                                guard let fromNode = document.nodes.first(where: { $0.id == edge.fromNode }),
                                      let toNode = document.nodes.first(where: { $0.id == edge.toNode }) else {
                                    continue
                                }
                                drawCanvasEdge(
                                    edge: edge,
                                    fromNode: fromNode,
                                    toNode: toNode,
                                    viewportCenter: viewportCenter,
                                    isSelected: selectedEdgeID == edge.id,
                                    context: &context
                                )
                            }
                        }
                        .allowsHitTesting(false)

                        // Edge label pills & hit selection targets
                        ForEach(document.edges) { edge in
                            if let fromNode = document.nodes.first(where: { $0.id == edge.fromNode }),
                               let toNode = document.nodes.first(where: { $0.id == edge.toNode }) {
                                let mid = edgeMidpoint(from: fromNode, to: toNode, edge: edge, center: viewportCenter)
                                Button {
                                    selectedEdgeID = edge.id
                                    selectedNodeID = nil
                                } label: {
                                    Text(edge.label?.isEmpty == false ? edge.label! : "•")
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(palette.editorBackground, in: Capsule())
                                        .overlay(
                                            Capsule().stroke(
                                                selectedEdgeID == edge.id ? palette.accent : palette.border,
                                                lineWidth: selectedEdgeID == edge.id ? 1.5 : 1
                                            )
                                        )
                                }
                                .buttonStyle(.plain)
                                .position(mid)
                            }
                        }

                        // Nodes layer: groups behind regular cards
                        let sortedNodes = document.nodes.sorted { ($0.type == .group ? 0 : 1) < ($1.type == .group ? 0 : 1) }
                        ForEach(sortedNodes) { node in
                            canvasNodeView(node: node, viewportCenter: viewportCenter)
                        }
                    }
                    .coordinateSpace(name: "textraCanvasBoard")
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedNodeID = nil
                        selectedEdgeID = nil
                        pendingEdgeSourceID = nil
                        #if os(iOS)
                        TextraKeyboardHelper.dismiss()
                        #endif
                    }
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { value in
                                #if os(iOS)
                                if isTwoFingerGestureActive {
                                    isSingleFingerDragActive = true
                                    cancelCurrentSingleFingerDrag = true
                                    return
                                }
                                guard !cancelCurrentSingleFingerDrag else { return }
                                if !isSingleFingerDragActive {
                                    isSingleFingerDragActive = true
                                    TextraKeyboardHelper.dismiss()
                                }
                                #endif
                                panOffset = CGSize(
                                    width: lastPanOffset.width + value.translation.width,
                                    height: lastPanOffset.height + value.translation.height
                                )
                            }
                            .onEnded { _ in
                                #if os(iOS)
                                let wasCancelled = cancelCurrentSingleFingerDrag || isTwoFingerGestureActive
                                isSingleFingerDragActive = false
                                if !isTwoFingerGestureActive {
                                    cancelCurrentSingleFingerDrag = false
                                }
                                guard !wasCancelled else {
                                    lastPanOffset = panOffset
                                    return
                                }
                                #endif
                                lastPanOffset = panOffset
                            }
                    )
                    #if os(macOS)
                    .background(
                        CanvasTrackpadInputOverlay(
                            onScrollPan: { dx, dy in
                                panOffset = CGSize(width: panOffset.width + dx, height: panOffset.height + dy)
                                lastPanOffset = panOffset
                            },
                            onScrollZoom: { delta in
                                zoomScale = min(2.5, max(0.25, zoomScale + delta))
                            },
                            onMagnify: { factor in
                                zoomScale = min(2.5, max(0.25, zoomScale * factor))
                            },
                            onDeleteKey: {
                                if selectedNodeID != nil || selectedEdgeID != nil {
                                    deleteSelection()
                                }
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
                        TextraFocalPinchGesture(
                            onBegan: { centroid in
                                TextraKeyboardHelper.dismiss()
                                cancelInProgressSingleFingerEditIfNeeded()
                                isPinching = true
                                pinchBaseScale = zoomScale
                                pinchBasePan = panOffset
                                pinchBaseCentroid = centroid
                            },
                            onChanged: { scale, centroid in
                                let baseScale = pinchBaseScale ?? zoomScale
                                let basePan = pinchBasePan ?? panOffset
                                let baseCentroid = pinchBaseCentroid ?? centroid
                                let newScale = min(2.5, max(0.25, baseScale * scale))
                                let ratio = newScale / max(baseScale, 0.001)
                                let newPan = CGSize(
                                    width: (centroid.x - viewportCenter.x) - (baseCentroid.x - viewportCenter.x - basePan.width) * ratio,
                                    height: (centroid.y - viewportCenter.y) - (baseCentroid.y - viewportCenter.y - basePan.height) * ratio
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
                                TextraKeyboardHelper.dismiss()
                                cancelInProgressSingleFingerEditIfNeeded()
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
                .background(palette.editorBackground)
                .clipped()

                floatingToolbar
                    .padding(.top, 12)
                    .padding(.horizontal, 16)
            }
        }
        .onAppear { reloadFromRaw() }
        .onChange(of: rawJSON) { _, newValue in
            let current = JSONCanvasCodec.encode(document)
            if newValue != current {
                document = JSONCanvasCodec.decode(newValue)
            }
        }
        #if os(macOS)
        .popover(isPresented: $isNotePickerPresented) {
            notePickerPopover
        }
        #else
        .sheet(isPresented: $isNotePickerPresented) {
            IOSCanvasNotePickerSheet(
                availableNotes: availableNotes,
                palette: palette,
                onSelect: { notePath in
                    addNode(type: .file, file: notePath)
                    isNotePickerPresented = false
                }
            )
            .presentationDetents([.medium, .large])
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("common.done") {
                    TextraKeyboardHelper.dismiss()
                }
            }
        }
        #endif
        .alert("canvas.addLinkCard", isPresented: $isLinkPromptPresented) {
            TextField(text: $newLinkURL, prompt: Text(verbatim: "https://example.com")) { EmptyView() }
            Button("common.cancel", role: .cancel) {}
            Button("canvas.add") {
                addNode(type: .link, url: newLinkURL.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }

    #if os(iOS)
    private var iosTopUtilityBar: some View {
        HStack(spacing: 6) {
            Button {
                TextraKeyboardHelper.dismiss()
                undo()
            } label: {
                TextraToolbarIconLabel(systemName: "arrow.uturn.backward", isActive: false, palette: palette)
                    .opacity(undoStack.isEmpty ? 0.45 : 1.0)
            }
            .buttonStyle(.plain)
            .disabled(undoStack.isEmpty)

            Button {
                TextraKeyboardHelper.dismiss()
                redo()
            } label: {
                TextraToolbarIconLabel(systemName: "arrow.uturn.forward", isActive: false, palette: palette)
                    .opacity(redoStack.isEmpty ? 0.45 : 1.0)
            }
            .buttonStyle(.plain)
            .disabled(redoStack.isEmpty)

            Button {
                snapToGrid.toggle()
            } label: {
                TextraToolbarIconLabel(systemName: "grid", isActive: snapToGrid, palette: palette)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 6)

            Button {
                zoomScale = max(0.35, zoomScale - 0.15)
            } label: {
                TextraToolbarIconLabel(systemName: "minus.magnifyingglass", isActive: false, palette: palette)
            }
            .buttonStyle(.plain)

            Text(verbatim: "\(Int((zoomScale * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.primaryText)
                .frame(minWidth: 36)

            Button {
                zoomScale = min(2.0, zoomScale + 0.15)
            } label: {
                TextraToolbarIconLabel(systemName: "plus.magnifyingglass", isActive: false, palette: palette)
            }
            .buttonStyle(.plain)

            Button {
                TextraKeyboardHelper.dismiss()
                zoomScale = 1.0
                panOffset = .zero
                lastPanOffset = .zero
            } label: {
                TextraToolbarIconLabel(systemName: "arrow.counterclockwise", isActive: false, palette: palette)
            }
            .buttonStyle(.plain)

            Button {
                TextraKeyboardHelper.dismiss()
            } label: {
                TextraToolbarIconLabel(systemName: "keyboard.chevron.compact.down", isActive: false, palette: palette)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(palette.sidebarBackground.opacity(0.85))
    }
    #endif

    // MARK: - Floating Toolbar

    private var floatingToolbar: some View {
        #if os(iOS)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    TextraKeyboardHelper.dismiss()
                    addNode(type: .text, text: "New Card")
                } label: {
                    Label("canvas.addText", systemImage: "text.bubble")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    TextraKeyboardHelper.dismiss()
                    isNotePickerPresented = true
                } label: {
                    Label("canvas.addNote", systemImage: "doc.text")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    TextraKeyboardHelper.dismiss()
                    isLinkPromptPresented = true
                } label: {
                    Label("canvas.link", systemImage: "link")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    TextraKeyboardHelper.dismiss()
                    addNode(type: .group, label: "Group", width: 420, height: 280)
                } label: {
                    Label("canvas.addGroup", systemImage: "rectangle.dashed")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Divider().frame(height: 18)

                Toggle(isOn: $isConnectMode) {
                    Label("canvas.connect", systemImage: "arrow.up.right.and.arrow.down.left.rectangle")
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .onChange(of: isConnectMode) { _, active in
                    if active {
                        TextraKeyboardHelper.dismiss()
                    } else {
                        pendingEdgeSourceID = nil
                    }
                }

                if selectedNodeID != nil || selectedEdgeID != nil {
                    Menu {
                        ForEach(["1", "2", "3", "4", "5", "6"], id: \.self) { code in
                            Button("Color \(code)") { applyColorToSelection(code) }
                        }
                        Divider()
                        Button("canvas.default") { applyColorToSelection(nil) }
                    } label: {
                        Image(systemName: "paintpalette")
                    }
                    .textraBorderlessMenuStyle()
                    .frame(width: 28)

                    Button(role: .destructive) {
                        TextraKeyboardHelper.dismiss()
                        deleteSelection()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .textraHorizontalEdgeFade()
        .textraSurface(settings: settings, cornerRadius: 12)
        #else
        ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
            Button { addNode(type: .text, text: "New Card") } label: {
                Label("canvas.addText", systemImage: "text.bubble")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button { isNotePickerPresented = true } label: {
                Label("canvas.addNote", systemImage: "doc.text")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button { isLinkPromptPresented = true } label: {
                Label("canvas.link", systemImage: "link")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button { addNode(type: .group, label: "Group", width: 420, height: 280) } label: {
                Label("canvas.addGroup", systemImage: "rectangle.dashed")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Divider().frame(height: 18)

            Toggle(isOn: $isConnectMode) {
                Label("canvas.connect", systemImage: "arrow.up.right.and.arrow.down.left.rectangle")
            }
            .toggleStyle(.button)
            .controlSize(.small)
            .onChange(of: isConnectMode) { _, active in
                if active {
                    #if os(macOS)
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    #endif
                } else {
                    pendingEdgeSourceID = nil
                }
            }

            if selectedNodeID != nil || selectedEdgeID != nil {
                Menu {
                    ForEach(["1", "2", "3", "4", "5", "6"], id: \.self) { code in
                        Button("Color \(code)") { applyColorToSelection(code) }
                    }
                    Divider()
                    Button("canvas.default") { applyColorToSelection(nil) }
                } label: {
                    Image(systemName: "paintpalette")
                }
                .textraBorderlessMenuStyle()
                .frame(width: 28)

                Button(role: .destructive) {
                    deleteSelection()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Spacer(minLength: 8)

            Toggle("canvas.snap", isOn: $snapToGrid)
                .textraCheckboxToggleStyle()
                .font(.caption)

            Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(undoStack.isEmpty)

            Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(redoStack.isEmpty)

            Button { zoomScale = max(0.35, zoomScale - 0.15) } label: { Image(systemName: "minus.magnifyingglass") }
                .buttonStyle(.bordered)
                .controlSize(.small)

            Text(verbatim: "\(Int((zoomScale * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .frame(width: 42)

            Button { zoomScale = min(2.0, zoomScale + 0.15) } label: { Image(systemName: "plus.magnifyingglass") }
                .buttonStyle(.bordered)
                .controlSize(.small)

            Button("canvas.reset") {
                zoomScale = 1.0
                panOffset = .zero
                lastPanOffset = .zero
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        }
        .textraSurface(settings: settings, cornerRadius: 12)
        #endif
    }

    // MARK: - Canvas Grid & Nodes

    private func canvasGridBackdrop(size: CGSize) -> some View {
        Canvas { context, canvasSize in
            let spacing = max(12, 24 * zoomScale)
            let offsetX = panOffset.width.truncatingRemainder(dividingBy: spacing)
            let offsetY = panOffset.height.truncatingRemainder(dividingBy: spacing)

            var x = offsetX
            while x < canvasSize.width {
                var y = offsetY
                while y < canvasSize.height {
                    let dot = CGRect(x: x - 1, y: y - 1, width: 2, height: 2)
                    context.fill(Path(ellipseIn: dot), with: .color(palette.secondaryText.opacity(0.18)))
                    y += spacing
                }
                x += spacing
            }
        }
    }

    @ViewBuilder
    private func canvasNodeView(node: JSONCanvasNode, viewportCenter: CGPoint) -> some View {
        let isSelected = selectedNodeID == node.id
        let isPendingSource = pendingEdgeSourceID == node.id
        let tint = canvasColor(node.color) ?? palette.accent
        #if os(iOS)
        let canMoveOrEdit = isSelected && !isConnectMode
        #else
        let canMoveOrEdit = !isConnectMode
        #endif

        let screenW = max(80, CGFloat(node.width) * zoomScale)
        let screenH = max(50, CGFloat(node.height) * zoomScale)
        let centerX = viewportCenter.x + panOffset.width + CGFloat(node.x + node.width / 2) * zoomScale
        let centerY = viewportCenter.y + panOffset.height + CGFloat(node.y + node.height / 2) * zoomScale

        let nodeBody = ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 6) {
                // Card header / drag handle
                HStack(spacing: 6) {
                    Image(systemName: iconForNodeType(node.type))
                        .font(.caption2)
                        .foregroundStyle(tint)

                    if node.type == .group {
                        TextField("canvas.addGroup", text: bindingForGroupLabel(node.id))
                            .textFieldStyle(.plain)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(tint)
                    } else if node.type == .file {
                        Text(node.file ?? "Note")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                    } else if node.type == .link {
                        Text("canvas.webLink")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(tint)
                    } else {
                        Text("canvas.card")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.secondaryText)
                    }

                    Spacer()

                    #if os(iOS)
                    if isSelected && !isConnectMode {
                        Image(systemName: "line.3.horizontal")
                            .font(.caption2)
                            .foregroundStyle(tint.opacity(0.8))
                    }
                    #endif

                    if node.type == .file, let file = node.file {
                        Button {
                            onOpenNote(file)
                        } label: {
                            Image(systemName: "arrow.up.right.square")
                                .font(.caption)
                                .foregroundStyle(tint)
                        }
                        .buttonStyle(.plain)
                        .help("canvas.openNote")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)

                if node.type == .text {
                    TextEditor(text: bindingForNodeText(node.id))
                        .font(.system(size: max(10, 13 * zoomScale)))
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                } else if node.type == .file, let file = node.file {
                    ScrollView {
                        Text(readNoteExcerpt(file))
                            .font(.system(size: max(10, 12 * zoomScale)))
                            .foregroundStyle(palette.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 8)
                    }
                } else if node.type == .link {
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("canvas.url", text: bindingForLinkURL(node.id))
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        if let rawURL = node.url, let url = URL(string: rawURL) {
                            Link("Open in Browser", destination: url)
                                .font(.caption)
                        }
                    }
                    .padding(.horizontal, 10)
                }

                Spacer(minLength: 0)
            }
            .allowsHitTesting(canMoveOrEdit)
            .frame(width: screenW, height: screenH)
            .background(
                node.type == .group ? tint.opacity(0.08) : palette.editorBackground.opacity(0.95),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(
                        isPendingSource ? Color.orange : (isSelected ? tint : tint.opacity(0.45)),
                        style: node.type == .group
                            ? StrokeStyle(lineWidth: isSelected ? 2 : 1.3, dash: [6, 4])
                            : StrokeStyle(lineWidth: isSelected ? 2.2 : 1.2)
                    )
            )
            .shadow(color: Color.black.opacity(node.type == .group ? 0 : 0.10), radius: 5, y: 2)

            if !canMoveOrEdit {
                Color.clear
                    .frame(width: screenW, height: screenH)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        handleNodeTap(node)
                    }
            }

            // Bottom-right resize handle
            if isSelected && !isConnectMode {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10, weight: .bold))
                    .padding(5)
                    .foregroundStyle(tint)
                    .background(palette.editorBackground, in: Circle())
                    .padding(4)
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .named("textraCanvasBoard"))
                            .onChanged { value in
                                #if os(iOS)
                                if isTwoFingerGestureActive {
                                    isSingleFingerDragActive = true
                                    cancelCurrentSingleFingerDrag = true
                                    return
                                }
                                guard !cancelCurrentSingleFingerDrag else { return }
                                isSingleFingerDragActive = true
                                #endif
                                if activeResizeNodeID != node.id {
                                    pushUndoSnapshot()
                                    activeResizeNodeID = node.id
                                    activeResizeStartSize = CGSize(width: node.width, height: node.height)
                                }
                                if let idx = document.nodes.firstIndex(where: { $0.id == node.id }) {
                                    let dw = Double(value.translation.width / max(zoomScale, 0.2))
                                    let dh = Double(value.translation.height / max(zoomScale, 0.2))
                                    document.nodes[idx].width = snapValue(max(140, activeResizeStartSize.width + dw))
                                    document.nodes[idx].height = snapValue(max(80, activeResizeStartSize.height + dh))
                                }
                            }
                            .onEnded { _ in
                                #if os(iOS)
                                let wasCancelled = cancelCurrentSingleFingerDrag || isTwoFingerGestureActive
                                isSingleFingerDragActive = false
                                if !isTwoFingerGestureActive {
                                    cancelCurrentSingleFingerDrag = false
                                }
                                guard !wasCancelled else {
                                    activeResizeNodeID = nil
                                    return
                                }
                                #endif
                                activeResizeNodeID = nil
                                syncToJSON()
                            }
                    )
            }
        }
        .position(x: centerX, y: centerY)

        interactiveCanvasNode(nodeBody, node: node, canMove: canMoveOrEdit)
    }

    @ViewBuilder
    private func interactiveCanvasNode(
        _ content: some View,
        node: JSONCanvasNode,
        canMove: Bool
    ) -> some View {
        #if os(iOS)
        if canMove {
            content
                .onTapGesture {
                    handleNodeTap(node)
                }
                .gesture(nodeMoveGesture(for: node, minimumDistance: 6))
        } else {
            content
                .onTapGesture {
                    handleNodeTap(node)
                }
        }
        #else
        if canMove {
            content
                .onTapGesture {
                    handleNodeTap(node)
                }
                .gesture(nodeMoveGesture(for: node, minimumDistance: 4))
        } else {
            content
                .onTapGesture {
                    handleNodeTap(node)
                }
        }
        #endif
    }

    private func nodeMoveGesture(for node: JSONCanvasNode, minimumDistance: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: minimumDistance, coordinateSpace: .named("textraCanvasBoard"))
            .onChanged { value in
                #if os(iOS)
                if isTwoFingerGestureActive {
                    isSingleFingerDragActive = true
                    cancelCurrentSingleFingerDrag = true
                    return
                }
                guard !cancelCurrentSingleFingerDrag else { return }
                isSingleFingerDragActive = true
                #endif
                guard !isConnectMode else { return }
                if activeDragNodeID != node.id {
                    pushUndoSnapshot()
                    activeDragNodeID = node.id
                    activeDragStartOrigin = CGPoint(x: node.x, y: node.y)
                    selectedNodeID = node.id
                    selectedEdgeID = nil
                }
                if let idx = document.nodes.firstIndex(where: { $0.id == node.id }) {
                    let dx = Double(value.translation.width / max(zoomScale, 0.2))
                    let dy = Double(value.translation.height / max(zoomScale, 0.2))
                    document.nodes[idx].x = snapValue(activeDragStartOrigin.x + dx)
                    document.nodes[idx].y = snapValue(activeDragStartOrigin.y + dy)
                }
            }
            .onEnded { _ in
                #if os(iOS)
                let wasCancelled = cancelCurrentSingleFingerDrag || isTwoFingerGestureActive
                isSingleFingerDragActive = false
                if !isTwoFingerGestureActive {
                    cancelCurrentSingleFingerDrag = false
                }
                guard !wasCancelled else {
                    if activeDragNodeID == node.id {
                        activeDragNodeID = nil
                    }
                    return
                }
                #endif
                guard activeDragNodeID == node.id else { return }
                activeDragNodeID = nil
                syncToJSON()
            }
    }

    #if os(iOS)
    private func cancelInProgressSingleFingerEditIfNeeded() {
        if isSingleFingerDragActive {
            cancelCurrentSingleFingerDrag = true
        }
        var rolledBack = false
        if let dragID = activeDragNodeID,
           let idx = document.nodes.firstIndex(where: { $0.id == dragID }) {
            document.nodes[idx].x = activeDragStartOrigin.x
            document.nodes[idx].y = activeDragStartOrigin.y
            activeDragNodeID = nil
            rolledBack = true
        }
        if let resizeID = activeResizeNodeID,
           let idx = document.nodes.firstIndex(where: { $0.id == resizeID }) {
            document.nodes[idx].width = activeResizeStartSize.width
            document.nodes[idx].height = activeResizeStartSize.height
            activeResizeNodeID = nil
            rolledBack = true
        }
        if rolledBack && !undoStack.isEmpty {
            undoStack.removeLast()
        }
    }
    #endif

    // MARK: - Edge Drawing

    private func drawCanvasEdge(
        edge: JSONCanvasEdge,
        fromNode: JSONCanvasNode,
        toNode: JSONCanvasNode,
        viewportCenter: CGPoint,
        isSelected: Bool,
        context: inout GraphicsContext
    ) {
        let (p1, p2, c1, c2) = edgeBezierPoints(from: fromNode, to: toNode, edge: edge, center: viewportCenter)
        var path = Path()
        path.move(to: p1)
        path.addCurve(to: p2, control1: c1, control2: c2)

        let strokeColor = isSelected ? palette.accent : (canvasColor(edge.color) ?? palette.secondaryText)
        context.stroke(path, with: .color(strokeColor), lineWidth: isSelected ? 2.5 : 1.7)

        if (edge.toEnd ?? .arrow) == .arrow {
            let angle = atan2(p2.y - c2.y, p2.x - c2.x)
            let len: CGFloat = 10
            let a1 = CGPoint(x: p2.x - len * cos(angle - .pi / 6), y: p2.y - len * sin(angle - .pi / 6))
            let a2 = CGPoint(x: p2.x - len * cos(angle + .pi / 6), y: p2.y - len * sin(angle + .pi / 6))
            var arrow = Path()
            arrow.move(to: p2)
            arrow.addLine(to: a1)
            arrow.addLine(to: a2)
            arrow.closeSubpath()
            context.fill(arrow, with: .color(strokeColor))
        }
    }

    private func edgeBezierPoints(
        from: JSONCanvasNode,
        to: JSONCanvasNode,
        edge: JSONCanvasEdge,
        center: CGPoint
    ) -> (CGPoint, CGPoint, CGPoint, CGPoint) {
        let fromSide = edge.fromSide ?? inferredSide(from: from, to: to)
        let toSide = edge.toSide ?? inferredSide(from: to, to: from)

        let p1 = anchorPoint(for: from, side: fromSide, center: center)
        let p2 = anchorPoint(for: to, side: toSide, center: center)
        let offset: CGFloat = max(45, hypot(p2.x - p1.x, p2.y - p1.y) * 0.35)
        let c1 = controlOffset(from: p1, side: fromSide, distance: offset)
        let c2 = controlOffset(from: p2, side: toSide, distance: offset)
        return (p1, p2, c1, c2)
    }

    private func edgeMidpoint(
        from: JSONCanvasNode,
        to: JSONCanvasNode,
        edge: JSONCanvasEdge,
        center: CGPoint
    ) -> CGPoint {
        let (p1, p2, _, _) = edgeBezierPoints(from: from, to: to, edge: edge, center: center)
        return CGPoint(x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2)
    }

    private func anchorPoint(for node: JSONCanvasNode, side: JSONCanvasSide, center: CGPoint) -> CGPoint {
        let left = center.x + panOffset.width + CGFloat(node.x) * zoomScale
        let top = center.y + panOffset.height + CGFloat(node.y) * zoomScale
        let w = CGFloat(node.width) * zoomScale
        let h = CGFloat(node.height) * zoomScale

        switch side {
        case .top: return CGPoint(x: left + w / 2, y: top)
        case .right: return CGPoint(x: left + w, y: top + h / 2)
        case .bottom: return CGPoint(x: left + w / 2, y: top + h)
        case .left: return CGPoint(x: left, y: top + h / 2)
        }
    }

    private func controlOffset(from pt: CGPoint, side: JSONCanvasSide, distance: CGFloat) -> CGPoint {
        switch side {
        case .top: return CGPoint(x: pt.x, y: pt.y - distance)
        case .right: return CGPoint(x: pt.x + distance, y: pt.y)
        case .bottom: return CGPoint(x: pt.x, y: pt.y + distance)
        case .left: return CGPoint(x: pt.x - distance, y: pt.y)
        }
    }

    private func inferredSide(from a: JSONCanvasNode, to b: JSONCanvasNode) -> JSONCanvasSide {
        let dx = (b.x + b.width / 2) - (a.x + a.width / 2)
        let dy = (b.y + b.height / 2) - (a.y + a.height / 2)
        if abs(dx) >= abs(dy) {
            return dx >= 0 ? .right : .left
        } else {
            return dy >= 0 ? .bottom : .top
        }
    }

    // MARK: - Popover & Mutations

    private var notePickerPopover: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("canvas.addNoteCard")
                .font(.headline)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(availableNotes, id: \.self) { notePath in
                        Button {
                            addNode(type: .file, file: notePath)
                            isNotePickerPresented = false
                        } label: {
                            Label(notePath, systemImage: "doc.text")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 240)
        }
        .padding(12)
        .frame(width: 280)
    }

    private func handleNodeTap(_ node: JSONCanvasNode) {
        if isConnectMode {
            if let sourceID = pendingEdgeSourceID, sourceID != node.id {
                pushUndoSnapshot()
                let edge = JSONCanvasEdge(fromNode: sourceID, toNode: node.id, toEnd: .arrow)
                document.edges.append(edge)
                pendingEdgeSourceID = nil
                isConnectMode = false
                selectedEdgeID = edge.id
                syncToJSON()
            } else {
                pendingEdgeSourceID = node.id
            }
        } else {
            #if os(iOS)
            if selectedNodeID != node.id {
                TextraKeyboardHelper.dismiss()
            }
            #endif
            selectedNodeID = node.id
            selectedEdgeID = nil
        }
    }

    private func addNode(
        type: JSONCanvasNodeType,
        text: String? = nil,
        file: String? = nil,
        url: String? = nil,
        label: String? = nil,
        width: Double = 260,
        height: Double = 140
    ) {
        pushUndoSnapshot()
        let offset = Double(document.nodes.count % 6) * 28.0
        let worldX = snapValue(-Double(panOffset.width / max(zoomScale, 0.2)) - width / 2 + offset)
        let worldY = snapValue(-Double(panOffset.height / max(zoomScale, 0.2)) - height / 2 + offset)
        let node = JSONCanvasNode(
            type: type,
            x: worldX,
            y: worldY,
            width: width,
            height: height,
            text: text,
            file: file,
            url: url,
            label: label
        )
        document.nodes.append(node)
        selectedNodeID = node.id
        selectedEdgeID = nil
        syncToJSON()
    }

    private func applyColorToSelection(_ code: String?) {
        pushUndoSnapshot()
        if let nodeID = selectedNodeID,
           let idx = document.nodes.firstIndex(where: { $0.id == nodeID }) {
            document.nodes[idx].color = code
            syncToJSON()
        } else if let edgeID = selectedEdgeID,
                  let idx = document.edges.firstIndex(where: { $0.id == edgeID }) {
            document.edges[idx].color = code
            syncToJSON()
        }
    }

    private func deleteSelection() {
        pushUndoSnapshot()
        if let nodeID = selectedNodeID {
            document.nodes.removeAll { $0.id == nodeID }
            document.edges.removeAll { $0.fromNode == nodeID || $0.toNode == nodeID }
            selectedNodeID = nil
            syncToJSON()
        } else if let edgeID = selectedEdgeID {
            document.edges.removeAll { $0.id == edgeID }
            selectedEdgeID = nil
            syncToJSON()
        }
    }

    private func pushUndoSnapshot() {
        undoStack.append(document)
        if undoStack.count > 40 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func undo() {
        guard let prev = undoStack.popLast() else { return }
        activeDragNodeID = nil
        activeResizeNodeID = nil
        pendingEdgeSourceID = nil
        redoStack.append(document)
        document = prev
        if let sid = selectedNodeID, !document.nodes.contains(where: { $0.id == sid }) {
            selectedNodeID = nil
        }
        if let eid = selectedEdgeID, !document.edges.contains(where: { $0.id == eid }) {
            selectedEdgeID = nil
        }
        syncToJSON()
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        activeDragNodeID = nil
        activeResizeNodeID = nil
        pendingEdgeSourceID = nil
        undoStack.append(document)
        document = next
        if let sid = selectedNodeID, !document.nodes.contains(where: { $0.id == sid }) {
            selectedNodeID = nil
        }
        if let eid = selectedEdgeID, !document.edges.contains(where: { $0.id == eid }) {
            selectedEdgeID = nil
        }
        syncToJSON()
    }

    private func reloadFromRaw() {
        document = JSONCanvasCodec.decode(rawJSON)
    }

    private func syncToJSON() {
        rawJSON = JSONCanvasCodec.encode(document)
    }

    private func snapValue(_ v: Double) -> Double {
        guard snapToGrid else { return v.rounded() }
        return (v / 20.0).rounded() * 20.0
    }

    private func bindingForNodeText(_ id: String) -> Binding<String> {
        Binding(
            get: { document.nodes.first(where: { $0.id == id })?.text ?? "" },
            set: { newValue in
                if let idx = document.nodes.firstIndex(where: { $0.id == id }) {
                    document.nodes[idx].text = newValue
                    syncToJSON()
                }
            }
        )
    }

    private func bindingForGroupLabel(_ id: String) -> Binding<String> {
        Binding(
            get: { document.nodes.first(where: { $0.id == id })?.label ?? "" },
            set: { newValue in
                if let idx = document.nodes.firstIndex(where: { $0.id == id }) {
                    document.nodes[idx].label = newValue
                    syncToJSON()
                }
            }
        )
    }

    private func bindingForLinkURL(_ id: String) -> Binding<String> {
        Binding(
            get: { document.nodes.first(where: { $0.id == id })?.url ?? "" },
            set: { newValue in
                if let idx = document.nodes.firstIndex(where: { $0.id == id }) {
                    document.nodes[idx].url = newValue
                    syncToJSON()
                }
            }
        )
    }

    private func iconForNodeType(_ type: JSONCanvasNodeType) -> String {
        switch type {
        case .text: return "text.bubble"
        case .file: return "doc.text"
        case .link: return "link"
        case .group: return "rectangle.dashed"
        }
    }

    private func canvasColor(_ raw: String?) -> Color? {
        guard let raw, !raw.isEmpty else { return nil }
        switch raw {
        case "1": return .red
        case "2": return .orange
        case "3": return .yellow
        case "4": return .green
        case "5": return .cyan
        case "6": return .purple
        default: return nil
        }
    }
}

#if os(iOS)
private struct IOSCanvasNotePickerSheet: View {
    let availableNotes: [String]
    let palette: TextraThemePalette
    let onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery = ""

    private var filteredNotes: [String] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return availableNotes }
        return availableNotes.filter { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredNotes, id: \.self) { notePath in
                    Button {
                        onSelect(notePath)
                    } label: {
                        Label {
                            Text(notePath)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } icon: {
                            Image(systemName: "doc.text")
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .listRowBackground(palette.cardBackground)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.windowBackground.ignoresSafeArea())
            .searchable(text: $searchQuery, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(L10n.tr("canvas.addNoteCard"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
            }
        }
    }
}
#endif

#if os(macOS)
/// Non-intrusive AppKit monitor capturing trackpad two-finger scroll pan, pinch-to-zoom, and Backspace/Delete key on the infinite canvas.
private struct CanvasTrackpadInputOverlay: NSViewRepresentable {
    let onScrollPan: (CGFloat, CGFloat) -> Void
    let onScrollZoom: (CGFloat) -> Void
    let onMagnify: (CGFloat) -> Void
    let onDeleteKey: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void

    func makeNSView(context: Context) -> TrackpadMonitorNSView {
        let view = TrackpadMonitorNSView()
        view.onScrollPan = onScrollPan
        view.onScrollZoom = onScrollZoom
        view.onMagnify = onMagnify
        view.onDeleteKey = onDeleteKey
        view.onUndo = onUndo
        view.onRedo = onRedo
        return view
    }

    func updateNSView(_ nsView: TrackpadMonitorNSView, context: Context) {
        nsView.onScrollPan = onScrollPan
        nsView.onScrollZoom = onScrollZoom
        nsView.onMagnify = onMagnify
        nsView.onDeleteKey = onDeleteKey
        nsView.onUndo = onUndo
        nsView.onRedo = onRedo
    }

    final class TrackpadMonitorNSView: NSView {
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
                        // Delete selected canvas card/edge only when not actively editing text.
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
                    // Preserve scrolling inside card text editors/excerpts unless Cmd/Option zoom is held.
                    let isZoomModifier = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option)
                    if !isZoomModifier,
                       let hitView = window.contentView?.hitTest(event.locationInWindow),
                       hitView is NSTextView
                    {
                        return event
                    }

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

/// Interactive read-only JSON Canvas renderer used for visual snapshot previews in File Recovery.
public struct JSONCanvasPreviewView: View {
    public let document: JSONCanvasDocument
    public let palette: TextraThemePalette
    public let readNoteExcerpt: ((String) -> String)?

    @State private var userZoom: CGFloat = 1.0
    @State private var userPan: CGSize = .zero
    @State private var dragStartPan: CGSize? = nil
    @State private var pinchStartZoom: CGFloat? = nil

    public init(
        document: JSONCanvasDocument,
        palette: TextraThemePalette,
        readNoteExcerpt: ((String) -> String)? = nil
    ) {
        self.document = document
        self.palette = palette
        self.readNoteExcerpt = readNoteExcerpt
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if document.nodes.isEmpty {
                palette.editorBackground
                Text(verbatim: "Empty Canvas")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Canvas { context, size in
                    drawPreview(in: &context, size: size)
                }
                .background(palette.editorBackground)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            let base = dragStartPan ?? userPan
                            if dragStartPan == nil { dragStartPan = base }
                            userPan = CGSize(
                                width: base.width + value.translation.width,
                                height: base.height + value.translation.height
                            )
                        }
                        .onEnded { _ in
                            dragStartPan = nil
                        }
                )
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let base = pinchStartZoom ?? userZoom
                            if pinchStartZoom == nil { pinchStartZoom = base }
                            userZoom = min(4.0, max(0.4, base * value.magnification))
                        }
                        .onEnded { _ in
                            pinchStartZoom = nil
                        }
                )

                HStack(spacing: 4) {
                    Button {
                        userZoom = max(0.4, userZoom * 0.8)
                    } label: {
                        Image(systemName: "minus")
                            .font(.caption2.weight(.semibold))
                            .frame(width: 24, height: 22)
                    }
                    .buttonStyle(.plain)

                    Button {
                        userZoom = 1.0
                        userPan = .zero
                    } label: {
                        Text(verbatim: "Fit")
                    }
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.plain)
                    .padding(.horizontal, 6)

                    Button {
                        userZoom = min(4.0, userZoom * 1.25)
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption2.weight(.semibold))
                            .frame(width: 24, height: 22)
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(palette.primaryText)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(palette.cardBackground.opacity(0.92), in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(palette.border, lineWidth: 1)
                )
                .padding(10)
            }
        }
        .clipped()
        .onChange(of: document) { _, _ in
            userZoom = 1.0
            userPan = .zero
            dragStartPan = nil
            pinchStartZoom = nil
        }
    }

    private func worldBounds() -> CGRect {
        guard let first = document.nodes.first else {
            return CGRect(x: 0, y: 0, width: 400, height: 300)
        }
        var minX = first.x
        var minY = first.y
        var maxX = first.x + max(40, first.width)
        var maxY = first.y + max(30, first.height)

        for node in document.nodes.dropFirst() {
            minX = min(minX, node.x)
            minY = min(minY, node.y)
            maxX = max(maxX, node.x + max(40, node.width))
            maxY = max(maxY, node.y + max(30, node.height))
        }
        return CGRect(x: minX, y: minY, width: max(40, maxX - minX), height: max(30, maxY - minY))
            .insetBy(dx: -32, dy: -32)
    }

    private func drawPreview(in context: inout GraphicsContext, size: CGSize) {
        let bounds = worldBounds()
        let fitScale = min((size.width - 24) / bounds.width, (size.height - 24) / bounds.height, 1.25)
        let effectiveScale = max(0.05, fitScale * userZoom)

        func mapPoint(_ wx: Double, _ wy: Double) -> CGPoint {
            CGPoint(
                x: size.width / 2 + userPan.width + (CGFloat(wx) - bounds.midX) * effectiveScale,
                y: size.height / 2 + userPan.height + (CGFloat(wy) - bounds.midY) * effectiveScale
            )
        }

        func mapRect(for node: JSONCanvasNode) -> CGRect {
            let origin = mapPoint(node.x, node.y)
            return CGRect(
                x: origin.x,
                y: origin.y,
                width: max(8, CGFloat(node.width) * effectiveScale),
                height: max(8, CGFloat(node.height) * effectiveScale)
            )
        }

        // Subtle dot grid matching CanvasEditorView
        let dotSpacing = max(16, 26 * effectiveScale)
        if dotSpacing <= 120 {
            let ox = (size.width / 2 + userPan.width).truncatingRemainder(dividingBy: dotSpacing)
            let oy = (size.height / 2 + userPan.height).truncatingRemainder(dividingBy: dotSpacing)
            var gx = ox < 0 ? ox + dotSpacing : ox
            while gx < size.width {
                var gy = oy < 0 ? oy + dotSpacing : oy
                while gy < size.height {
                    context.fill(
                        Path(ellipseIn: CGRect(x: gx - 0.8, y: gy - 0.8, width: 1.6, height: 1.6)),
                        with: .color(palette.secondaryText.opacity(0.15))
                    )
                    gy += dotSpacing
                }
                gx += dotSpacing
            }
        }

        // 1. Groups first (behind edges and cards)
        for node in document.nodes where node.type == .group {
            let rect = mapRect(for: node)
            let corner = max(4, 10 * effectiveScale)
            let color = resolveColor(node.color) ?? palette.accent
            let path = Path(roundedRect: rect, cornerRadius: corner)
            context.fill(path, with: .color(color.opacity(0.08)))
            context.stroke(
                path,
                with: .color(color.opacity(0.55)),
                style: StrokeStyle(lineWidth: max(1, 1.5 * effectiveScale), dash: [6, 4])
            )
            if let label = node.label, !label.isEmpty, rect.width > 28, rect.height > 18 {
                let fontSize = min(14, max(8, 12 * effectiveScale))
                let text = Text(label).font(.system(size: fontSize, weight: .bold)).foregroundStyle(color)
                context.drawLayer { layer in
                    layer.clip(to: path)
                    layer.draw(
                        text,
                        at: CGPoint(x: rect.minX + 8 * effectiveScale, y: rect.minY + 6 * effectiveScale),
                        anchor: .topLeading
                    )
                }
            }
        }

        // 2. Edges
        let nodesByID = Dictionary(uniqueKeysWithValues: document.nodes.map { ($0.id, $0) })
        for edge in document.edges {
            guard let fromNode = nodesByID[edge.fromNode],
                  let toNode = nodesByID[edge.toNode] else { continue }
            let fromSide = edge.fromSide ?? inferredSide(from: fromNode, to: toNode)
            let toSide = edge.toSide ?? inferredSide(from: toNode, to: fromNode)
            let p1 = anchorPoint(for: mapRect(for: fromNode), side: fromSide)
            let p2 = anchorPoint(for: mapRect(for: toNode), side: toSide)
            let dist = max(18, hypot(p2.x - p1.x, p2.y - p1.y) * 0.35)
            let c1 = controlPoint(from: p1, side: fromSide, distance: dist)
            let c2 = controlPoint(from: p2, side: toSide, distance: dist)

            var path = Path()
            path.move(to: p1)
            path.addCurve(to: p2, control1: c1, control2: c2)

            let strokeColor = resolveColor(edge.color) ?? palette.secondaryText.opacity(0.75)
            context.stroke(path, with: .color(strokeColor), lineWidth: max(1, 1.7 * effectiveScale))

            let arrowLength = min(12, max(5, 9 * effectiveScale))
            if (edge.toEnd ?? .arrow) == .arrow {
                drawArrowhead(at: p2, fromControl: c2, length: arrowLength, color: strokeColor, context: &context)
            }
            if edge.fromEnd == .arrow {
                drawArrowhead(at: p1, fromControl: c1, length: arrowLength, color: strokeColor, context: &context)
            }

            if let label = edge.label, !label.isEmpty {
                let mid = CGPoint(
                    x: 0.125 * p1.x + 0.375 * c1.x + 0.375 * c2.x + 0.125 * p2.x,
                    y: 0.125 * p1.y + 0.375 * c1.y + 0.375 * c2.y + 0.125 * p2.y
                )
                let fontSize = min(12, max(7, 10 * effectiveScale))
                let resolved = context.resolve(
                    Text(label).font(.system(size: fontSize, weight: .medium)).foregroundStyle(palette.primaryText)
                )
                let textSize = resolved.measure(in: CGSize(width: 220, height: 40))
                let pillRect = CGRect(
                    x: mid.x - textSize.width / 2 - 6,
                    y: mid.y - textSize.height / 2 - 2,
                    width: textSize.width + 12,
                    height: textSize.height + 4
                )
                let pillPath = Path(roundedRect: pillRect, cornerRadius: pillRect.height / 2)
                context.fill(pillPath, with: .color(palette.cardBackground))
                context.stroke(pillPath, with: .color(strokeColor.opacity(0.6)), lineWidth: 0.75)
                context.draw(resolved, at: mid, anchor: .center)
            }
        }

        // 3. Content cards on top
        for node in document.nodes where node.type != .group {
            let rect = mapRect(for: node)
            let corner = max(3, 8 * effectiveScale)
            let cardPath = Path(roundedRect: rect, cornerRadius: corner)
            let nodeColor = resolveColor(node.color)
            let borderColor = nodeColor ?? palette.border

            context.fill(cardPath, with: .color(palette.cardBackground))
            context.stroke(cardPath, with: .color(borderColor), lineWidth: nodeColor != nil ? 1.5 : 1.0)

            let pad = max(4, 8 * effectiveScale)
            context.drawLayer { layer in
                layer.clip(to: cardPath)

                if let nodeColor {
                    let barRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(2, 3 * effectiveScale))
                    layer.fill(Path(barRect), with: .color(nodeColor))
                }

                guard rect.width > 24, rect.height > 16 else { return }

                let contentWidth = max(10, rect.width - pad * 2)
                var textY = rect.minY + pad + (nodeColor != nil ? 2 : 0)

                switch node.type {
                case .text:
                    let body = (node.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !body.isEmpty else { return }
                    let fontSize = min(14, max(6.5, 11.5 * effectiveScale))
                    let resolved = layer.resolve(
                        Text(body)
                            .font(.system(size: fontSize))
                            .foregroundStyle(palette.primaryText)
                    )
                    let maxHeight = max(8, rect.maxY - textY - pad)
                    layer.draw(
                        resolved,
                        in: CGRect(x: rect.minX + pad, y: textY, width: contentWidth, height: maxHeight)
                    )

                case .file:
                    let fileName = ((node.file ?? "Note") as NSString).lastPathComponent
                    let headerSize = min(13, max(6.5, 11 * effectiveScale))
                    let headerResolved = layer.resolve(
                        Text(fileName)
                            .font(.system(size: headerSize, weight: .semibold))
                            .foregroundStyle(nodeColor ?? palette.accent)
                    )
                    let headerBounds = headerResolved.measure(in: CGSize(width: contentWidth, height: 40))
                    layer.draw(
                        headerResolved,
                        in: CGRect(x: rect.minX + pad, y: textY, width: contentWidth, height: headerBounds.height)
                    )
                    textY += headerBounds.height + 3 * effectiveScale

                    if let filePath = node.file,
                       let excerpt = readNoteExcerpt?(filePath).trimmingCharacters(in: .whitespacesAndNewlines),
                       !excerpt.isEmpty,
                       rect.maxY - textY > 12 {
                        let bodySize = min(12, max(6, 10 * effectiveScale))
                        let bodyResolved = layer.resolve(
                            Text(excerpt)
                                .font(.system(size: bodySize))
                                .foregroundStyle(palette.secondaryText)
                        )
                        layer.draw(
                            bodyResolved,
                            in: CGRect(
                                x: rect.minX + pad,
                                y: textY,
                                width: contentWidth,
                                height: max(8, rect.maxY - textY - pad)
                            )
                        )
                    }

                case .link:
                    let urlText = (node.url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let fontSize = min(12, max(6.5, 10.5 * effectiveScale))
                    let resolved = layer.resolve(
                        Text(urlText.isEmpty ? "Link" : urlText)
                            .font(.system(size: fontSize, weight: .medium))
                            .foregroundStyle(nodeColor ?? palette.accent)
                    )
                    layer.draw(
                        resolved,
                        in: CGRect(x: rect.minX + pad, y: textY, width: contentWidth, height: max(8, rect.maxY - textY - pad))
                    )

                case .group:
                    break
                }
            }
        }
    }

    private func drawArrowhead(
        at tip: CGPoint,
        fromControl control: CGPoint,
        length: CGFloat,
        color: Color,
        context: inout GraphicsContext
    ) {
        let angle = atan2(tip.y - control.y, tip.x - control.x)
        let a1 = CGPoint(x: tip.x - length * cos(angle - .pi / 6), y: tip.y - length * sin(angle - .pi / 6))
        let a2 = CGPoint(x: tip.x - length * cos(angle + .pi / 6), y: tip.y - length * sin(angle + .pi / 6))
        var arrow = Path()
        arrow.move(to: tip)
        arrow.addLine(to: a1)
        arrow.addLine(to: a2)
        arrow.closeSubpath()
        context.fill(arrow, with: .color(color))
    }

    private func anchorPoint(for rect: CGRect, side: JSONCanvasSide) -> CGPoint {
        switch side {
        case .top: return CGPoint(x: rect.midX, y: rect.minY)
        case .right: return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottom: return CGPoint(x: rect.midX, y: rect.maxY)
        case .left: return CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    private func controlPoint(from point: CGPoint, side: JSONCanvasSide, distance: CGFloat) -> CGPoint {
        switch side {
        case .top: return CGPoint(x: point.x, y: point.y - distance)
        case .right: return CGPoint(x: point.x + distance, y: point.y)
        case .bottom: return CGPoint(x: point.x, y: point.y + distance)
        case .left: return CGPoint(x: point.x - distance, y: point.y)
        }
    }

    private func inferredSide(from a: JSONCanvasNode, to b: JSONCanvasNode) -> JSONCanvasSide {
        let dx = (b.x + b.width / 2) - (a.x + a.width / 2)
        let dy = (b.y + b.height / 2) - (a.y + a.height / 2)
        if abs(dx) >= abs(dy) {
            return dx >= 0 ? .right : .left
        } else {
            return dy >= 0 ? .bottom : .top
        }
    }

    private func resolveColor(_ raw: String?) -> Color? {
        guard let raw, !raw.isEmpty else { return nil }
        switch raw {
        case "1": return .red
        case "2": return .orange
        case "3": return .yellow
        case "4": return .green
        case "5": return .cyan
        case "6": return .purple
        default:
            let hex = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
            guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return nil }
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            return Color(red: r, green: g, blue: b)
        }
    }
}
