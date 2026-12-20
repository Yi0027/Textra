//
//  GraphView.swift
//  Textra
//
//  Interactive Global and Local Knowledge Graph views powered by SwiftUI Canvas
//  and KnowledgeGraphEngine's force-directed physics layout.
//

import SwiftUI

/// Full-canvas Global Graph View with live filters, zoom/pan, node dragging, and click-to-open.
public struct GlobalGraphView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette

    @State private var nodes: [GraphNode] = []
    @State private var edges: [GraphEdge] = []
    @State private var filter = GraphFilterOptions()
    @State private var zoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero
    @State private var draggedNodeID: String?
    @State private var hoveredNodeID: String?
    @State private var isSimulating = true

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
    }

    public var body: some View {
        VStack(spacing: 0) {
            filterToolbar
            Divider()
            GraphCanvasInteractiveSurface(
                nodes: $nodes,
                edges: edges,
                activePath: workspace.activeDocument?.relativePath,
                palette: palette,
                zoomScale: $zoomScale,
                panOffset: $panOffset,
                lastPanOffset: $lastPanOffset,
                draggedNodeID: $draggedNodeID,
                hoveredNodeID: $hoveredNodeID,
                showLabels: true,
                onSelectNode: { node in
                    if let relPath = node.relativePath {
                        workspace.openNote(relativePath: relPath)
                        workspace.isShowingGlobalGraph = false
                    } else {
                        workspace.createAndOpenNote(named: node.title)
                        workspace.isShowingGlobalGraph = false
                    }
                }
            )
        }
        .background {
            palette.editorBackground.ignoresSafeArea()
        }
        .onAppear { rebuildGraph() }
        .onChange(of: filter) { _, _ in rebuildGraph() }
        .onChange(of: workspace.vaultManager.linkIndex.entriesByPath.count) { _, _ in rebuildGraph() }
        .task(id: isSimulating) {
            guard isSimulating else { return }
            while !Task.isCancelled && isSimulating {
                if !nodes.isEmpty {
                    KnowledgeGraphEngine.stepPhysics(nodes: &nodes, edges: edges)
                }
                try? await Task.sleep(for: .milliseconds(24))
            }
        }
    }

    @ViewBuilder
    private var filterToolbar: some View {
        #if os(iOS)
        let hasActiveFilters = !filter.tagFilter.isEmpty || !filter.showOrphans || !filter.showUnresolved
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("graph.filterNodes", text: $filter.searchQuery)
                    .textFieldStyle(.roundedBorder)

                Menu {
                    Picker("graph.tag", selection: $filter.tagFilter) {
                        Text("graph.allTags").tag("")
                        ForEach(workspace.vaultManager.linkIndex.allTags(), id: \.tag) { item in
                            Text(verbatim: "#\(item.tag) (\(item.count))").tag(item.tag)
                        }
                    }

                    Divider()

                    Toggle("graph.orphans", isOn: $filter.showOrphans)
                    Toggle("graph.unresolved", isOn: $filter.showUnresolved)
                } label: {
                    TextraToolbarIconLabel(
                        systemName: "line.3.horizontal.decrease.circle",
                        isActive: hasActiveFilters,
                        palette: palette
                    )
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                if !filter.tagFilter.isEmpty {
                    Button {
                        filter.tagFilter = ""
                    } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: "#\(filter.tagFilter)")
                                .font(.caption2.weight(.medium))
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption2)
                        }
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(palette.accent.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Text(verbatim: "\(nodes.count) nodes · \(edges.count) links")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)

                Spacer(minLength: 8)

                Button {
                    zoomScale = max(0.35, zoomScale - 0.15)
                } label: {
                    TextraToolbarIconLabel(systemName: "minus.magnifyingglass", palette: palette)
                }
                .buttonStyle(.plain)

                Button {
                    zoomScale = min(2.5, zoomScale + 0.15)
                } label: {
                    TextraToolbarIconLabel(systemName: "plus.magnifyingglass", palette: palette)
                }
                .buttonStyle(.plain)

                Button {
                    zoomScale = 1.0
                    panOffset = .zero
                    lastPanOffset = .zero
                    rebuildGraph()
                } label: {
                    TextraToolbarIconLabel(systemName: "arrow.counterclockwise", palette: palette)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.sidebarBackground.opacity(0.85))
        #else
        HStack(spacing: 10) {
            Label("graph.title", systemImage: "point.3.connected.trianglepath.dotted")
                .font(.headline)

            TextField("graph.filterNodes", text: $filter.searchQuery)
                .textFieldStyle(.roundedBorder)
                .frame(width: 170)

            Picker("graph.tag", selection: $filter.tagFilter) {
                Text("graph.allTags").tag("")
                ForEach(workspace.vaultManager.linkIndex.allTags(), id: \.tag) { item in
                    Text(verbatim: "#\(item.tag) (\(item.count))").tag(item.tag)
                }
            }
            .labelsHidden()
            .frame(width: 160)

            Toggle("graph.orphans", isOn: $filter.showOrphans)
                .textraCheckboxToggleStyle()
            Toggle("graph.unresolved", isOn: $filter.showUnresolved)
                .textraCheckboxToggleStyle()

            Spacer()

            Button {
                zoomScale = max(0.35, zoomScale - 0.15)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .buttonStyle(.bordered)

            Button {
                zoomScale = min(2.5, zoomScale + 0.15)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .buttonStyle(.bordered)

            Button("canvas.reset") {
                zoomScale = 1.0
                panOffset = .zero
                lastPanOffset = .zero
                rebuildGraph()
            }
            .buttonStyle(.bordered)

            Button {
                workspace.isShowingGlobalGraph = false
            } label: {
                Label("graph.closeGraph", systemImage: "xmark")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(palette.sidebarBackground.opacity(0.75))
        #endif
    }

    private func rebuildGraph() {
        let built = KnowledgeGraphEngine.buildGlobalGraph(from: workspace.vaultManager.linkIndex, filter: filter)
        nodes = built.nodes
        edges = built.edges
        for _ in 0..<110 {
            KnowledgeGraphEngine.stepPhysics(nodes: &nodes, edges: edges, repulsion: 7200, springLength: 150)
        }
    }
}

/// Compact Local Graph View designed for the Right Inspector Sidebar.
public struct LocalGraphInspectorView: View {
    @Bindable public var workspace: WorkspaceState
    public let palette: TextraThemePalette

    @State private var depth: Int = 1
    @State private var showUnresolved: Bool = false
    @State private var nodes: [GraphNode] = []
    @State private var edges: [GraphEdge] = []
    @State private var zoomScale: CGFloat = 0.85
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero
    @State private var draggedNodeID: String?
    @State private var hoveredNodeID: String?

    public init(workspace: WorkspaceState, palette: TextraThemePalette) {
        self.workspace = workspace
        self.palette = palette
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("sidebar.localGraph")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Picker("graph.depth", selection: $depth) {
                    Text(verbatim: "1 hop").tag(1)
                    Text(verbatim: "2 hops").tag(2)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 118)
            }

            Toggle("graph.showUnresolved", isOn: $showUnresolved)
                .font(.caption)
                .textraCheckboxToggleStyle()

            if workspace.activeDocument == nil {
                Text("graph.openANoteTo")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            } else if nodes.isEmpty {
                Text("graph.noLinksFoundAround")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            } else {
                GraphCanvasInteractiveSurface(
                    nodes: $nodes,
                    edges: edges,
                    activePath: workspace.activeDocument?.relativePath,
                    palette: palette,
                    zoomScale: $zoomScale,
                    panOffset: $panOffset,
                    lastPanOffset: $lastPanOffset,
                    draggedNodeID: $draggedNodeID,
                    hoveredNodeID: $hoveredNodeID,
                    showLabels: true,
                    onSelectNode: { node in
                        if let relPath = node.relativePath {
                            workspace.openNote(relativePath: relPath)
                        } else {
                            workspace.createAndOpenNote(named: node.title)
                        }
                    }
                )
                .frame(height: 290)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(palette.border, lineWidth: 1)
                )
            }

            Button {
                workspace.isShowingGlobalGraph = true
            } label: {
                Label("graph.openGlobalGraph", systemImage: "point.3.connected.trianglepath.dotted")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .onAppear { rebuildLocal() }
        .onChange(of: workspace.activeDocument?.relativePath) { _, _ in rebuildLocal() }
        .onChange(of: depth) { _, _ in rebuildLocal() }
        .onChange(of: showUnresolved) { _, _ in rebuildLocal() }
        .onChange(of: workspace.activeDocument?.rawText) { _, _ in rebuildLocal() }
    }

    private func rebuildLocal() {
        guard let activePath = workspace.activeDocument?.relativePath else {
            nodes = []
            edges = []
            return
        }
        let built = KnowledgeGraphEngine.buildLocalGraph(
            around: activePath,
            from: workspace.vaultManager.linkIndex,
            depth: depth,
            showUnresolved: showUnresolved
        )
        nodes = built.nodes
        edges = built.edges
        for _ in 0..<110 {
            KnowledgeGraphEngine.stepPhysics(nodes: &nodes, edges: edges, repulsion: 4800, springLength: 120)
        }

        // Auto-fit local graph zoom & center so all nodes and labels remain legible without clipping.
        let box = KnowledgeGraphEngine.boundingBox(of: nodes)
        let spanX = max(160.0, box.maxX - box.minX + 36.0)
        let spanY = max(140.0, box.maxY - box.minY + 36.0)
        let fitX = 240.0 / spanX
        let fitY = 270.0 / spanY
        zoomScale = CGFloat(min(0.95, max(0.46, min(fitX, fitY))))
        let midX = (box.minX + box.maxX) / 2.0
        let midY = (box.minY + box.maxY) / 2.0
        panOffset = CGSize(width: -CGFloat(midX) * zoomScale, height: -CGFloat(midY) * zoomScale)
        lastPanOffset = panOffset
    }
}

// MARK: - Shared Interactive Canvas Surface

private struct GraphCanvasInteractiveSurface: View {
    @Binding var nodes: [GraphNode]
    let edges: [GraphEdge]
    let activePath: String?
    let palette: TextraThemePalette
    @Binding var zoomScale: CGFloat
    @Binding var panOffset: CGSize
    @Binding var lastPanOffset: CGSize
    @Binding var draggedNodeID: String?
    @Binding var hoveredNodeID: String?
    let showLabels: Bool
    let onSelectNode: (GraphNode) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimFocusNodeID: String?
    @State private var dimProgress: CGFloat = 0
    @State private var hoverDwellTask: Task<Void, Never>?

    #if os(iOS)
    @State private var pinchBaseScale: CGFloat? = nil
    @State private var pinchBasePan: CGSize? = nil
    @State private var pinchBaseCentroid: CGPoint? = nil
    @State private var isPinching = false
    @State private var isTwoFingerPanning = false
    @State private var twoFingerPanLastCentroid: CGPoint? = nil
    @State private var isSingleFingerDragActive = false
    @State private var cancelCurrentSingleFingerDrag = false

    private var isTwoFingerGestureActive: Bool {
        isPinching || isTwoFingerPanning
    }
    #elseif os(macOS)
    @State private var macPinchBaseScale: CGFloat? = nil
    @State private var macPinchBasePan: CGSize? = nil
    #endif

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)

            GraphAnimatableCanvas(
                nodes: nodes,
                edges: edges,
                activePath: activePath,
                palette: palette,
                center: center,
                zoomScale: zoomScale,
                panOffset: panOffset,
                hoveredNodeID: hoveredNodeID,
                dimFocusNodeID: dimFocusNodeID,
                dimProgress: dimProgress,
                showLabels: showLabels
            )
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    let hitID = hitTestNode(at: location, center: center)?.id
                    if hoveredNodeID != hitID {
                        hoveredNodeID = hitID
                    }
                case .ended:
                    if hoveredNodeID != nil {
                        hoveredNodeID = nil
                    }
                }
            }
            .onChange(of: hoveredNodeID) { _, newHoveredID in
                handleHoverTargetChange(to: newHoveredID)
            }
            .onChange(of: draggedNodeID) { _, newDraggedID in
                if newDraggedID != nil {
                    hoverDwellTask?.cancel()
                    hoverDwellTask = nil
                    if dimProgress > 0 {
                        setDimProgress(0, duration: 0.18, isFadingOut: true)
                    }
                }
            }
            .onDisappear {
                hoverDwellTask?.cancel()
                hoverDwellTask = nil
                dimProgress = 0
                dimFocusNodeID = nil
                hoveredNodeID = nil
            }
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        #if os(iOS)
                        guard !isTwoFingerGestureActive, !cancelCurrentSingleFingerDrag else { return }
                        #endif
                        if let hit = hitTestNode(at: value.location, center: center) {
                            onSelectNode(hit)
                        }
                    }
            )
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
                        isSingleFingerDragActive = true
                        #endif
                        if draggedNodeID == nil,
                           let hit = hitTestNode(at: value.startLocation, center: center) {
                            draggedNodeID = hit.id
                        }

                        if let draggedID = draggedNodeID,
                           let idx = nodes.firstIndex(where: { $0.id == draggedID }) {
                            let world = worldPoint(fromScreen: value.location, center: center)
                            nodes[idx].x = world.x
                            nodes[idx].y = world.y
                            nodes[idx].vx = 0
                            nodes[idx].vy = 0
                            nodes[idx].isPinned = true
                        } else {
                            panOffset = CGSize(
                                width: lastPanOffset.width + value.translation.width,
                                height: lastPanOffset.height + value.translation.height
                            )
                        }
                    }
                    .onEnded { _ in
                        #if os(iOS)
                        isSingleFingerDragActive = false
                        if !isTwoFingerGestureActive {
                            cancelCurrentSingleFingerDrag = false
                        }
                        #endif
                        if let draggedID = draggedNodeID,
                           let idx = nodes.firstIndex(where: { $0.id == draggedID }) {
                            nodes[idx].isPinned = false
                        }
                        draggedNodeID = nil
                        lastPanOffset = panOffset
                    }
            )
            #if os(iOS)
            .gesture(
                TextraFocalPinchGesture(
                    onBegan: { centroid in
                        if isSingleFingerDragActive {
                            cancelCurrentSingleFingerDrag = true
                        }
                        if let draggedID = draggedNodeID,
                           let idx = nodes.firstIndex(where: { $0.id == draggedID }) {
                            nodes[idx].isPinned = false
                        }
                        draggedNodeID = nil
                        isPinching = true
                        pinchBaseScale = zoomScale
                        pinchBasePan = panOffset
                        pinchBaseCentroid = centroid
                    },
                    onChanged: { scale, centroid in
                        let baseScale = pinchBaseScale ?? zoomScale
                        let basePan = pinchBasePan ?? panOffset
                        let baseCentroid = pinchBaseCentroid ?? centroid
                        let newScale = min(3.0, max(0.3, baseScale * scale))
                        let ratio = newScale / max(baseScale, 0.001)
                        let newPan = CGSize(
                            width: (centroid.x - center.x) - (baseCentroid.x - center.x - basePan.width) * ratio,
                            height: (centroid.y - center.y) - (baseCentroid.y - center.y - basePan.height) * ratio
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
                        if isSingleFingerDragActive {
                            cancelCurrentSingleFingerDrag = true
                        }
                        if let draggedID = draggedNodeID,
                           let idx = nodes.firstIndex(where: { $0.id == draggedID }) {
                            nodes[idx].isPinned = false
                        }
                        draggedNodeID = nil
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
            #elseif os(macOS)
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let baseScale = macPinchBaseScale ?? zoomScale
                        let basePan = macPinchBasePan ?? panOffset
                        if macPinchBaseScale == nil {
                            macPinchBaseScale = baseScale
                            macPinchBasePan = basePan
                        }
                        let newScale = min(3.0, max(0.3, baseScale * value.magnification))
                        let ratio = newScale / max(baseScale, 0.001)
                        let anchor = value.startLocation
                        let newPan = CGSize(
                            width: (anchor.x - center.x) - (anchor.x - center.x - basePan.width) * ratio,
                            height: (anchor.y - center.y) - (anchor.y - center.y - basePan.height) * ratio
                        )
                        zoomScale = newScale
                        panOffset = newPan
                        lastPanOffset = newPan
                    }
                    .onEnded { _ in
                        macPinchBaseScale = nil
                        macPinchBasePan = nil
                        lastPanOffset = panOffset
                    }
            )
            #endif
        }
    }

    private func handleHoverTargetChange(to newHoveredID: String?) {
        hoverDwellTask?.cancel()
        hoverDwellTask = nil

        if dimProgress > 0 {
            setDimProgress(0, duration: 0.20, isFadingOut: true)
        }

        guard let targetID = newHoveredID, draggedNodeID == nil else {
            return
        }

        hoverDwellTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                return
            }
            guard !Task.isCancelled,
                  hoveredNodeID == targetID,
                  draggedNodeID == nil else { return }
            dimFocusNodeID = targetID
            setDimProgress(1, duration: 0.24, isFadingOut: false)
        }
    }

    private func setDimProgress(_ value: CGFloat, duration: Double, isFadingOut: Bool) {
        if reduceMotion {
            dimProgress = value
        } else {
            withAnimation(isFadingOut ? .easeOut(duration: duration) : .easeInOut(duration: duration)) {
                dimProgress = value
            }
        }
    }

    private func worldPoint(fromScreen point: CGPoint, center: CGPoint) -> (x: Double, y: Double) {
        let wx = Double((point.x - center.x - panOffset.width) / max(zoomScale, 0.1))
        let wy = Double((point.y - center.y - panOffset.height) / max(zoomScale, 0.1))
        return (wx, wy)
    }

    private func hitTestNode(at point: CGPoint, center: CGPoint) -> GraphNode? {
        for node in nodes.reversed() {
            let pt = graphScreenPoint(for: node, center: center, panOffset: panOffset, zoomScale: zoomScale)
            let hitRadius = max(14.0, graphNodeRadius(for: node) + 6.0)
            if hypot(point.x - pt.x, point.y - pt.y) <= hitRadius {
                return node
            }
        }
        return nil
    }
}

private struct GraphAnimatableCanvas: View, Animatable {
    let nodes: [GraphNode]
    let edges: [GraphEdge]
    let activePath: String?
    let palette: TextraThemePalette
    let center: CGPoint
    let zoomScale: CGFloat
    let panOffset: CGSize
    let hoveredNodeID: String?
    let dimFocusNodeID: String?
    nonisolated var dimProgress: CGFloat
    let showLabels: Bool

    nonisolated var animatableData: CGFloat {
        get { dimProgress }
        set { dimProgress = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let positions = Dictionary(nodes.map { node in
                (node.id, graphScreenPoint(for: node, center: center, panOffset: panOffset, zoomScale: zoomScale))
            }, uniquingKeysWith: { _, latest in latest })

            let clampedProgress = Double(min(max(dimProgress, 0), 1))
            let effectiveDimFocusID: String? = (clampedProgress > 0.001 && dimFocusNodeID.flatMap { positions[$0] } != nil)
                ? dimFocusNodeID
                : nil
            let dimAmount: Double = effectiveDimFocusID == nil ? 0.0 : clampedProgress

            let connectedToDimFocus: Set<String>
            if let effectiveDimFocusID {
                var related: Set<String> = [effectiveDimFocusID]
                for edge in edges {
                    if edge.sourceID == effectiveDimFocusID { related.insert(edge.targetID) }
                    if edge.targetID == effectiveDimFocusID { related.insert(edge.sourceID) }
                }
                connectedToDimFocus = related
            } else {
                connectedToDimFocus = []
            }

            // Draw edges
            for edge in edges {
                guard let p1 = positions[edge.sourceID], let p2 = positions[edge.targetID] else { continue }
                let isConnectedToFocus = effectiveDimFocusID == nil
                    || edge.sourceID == effectiveDimFocusID
                    || edge.targetID == effectiveDimFocusID

                var path = Path()
                path.move(to: p1)
                path.addLine(to: p2)

                let edgeOpacity: Double
                let lineWidth: CGFloat
                if effectiveDimFocusID == nil {
                    edgeOpacity = 0.35
                    lineWidth = 1.3
                } else if isConnectedToFocus {
                    edgeOpacity = 0.35 + (0.78 - 0.35) * dimAmount
                    lineWidth = 1.3
                } else {
                    edgeOpacity = 0.35 - (0.35 - 0.08) * dimAmount
                    lineWidth = 1.3 - (1.3 - 0.8) * CGFloat(dimAmount)
                }
                context.stroke(path, with: .color(palette.secondaryText.opacity(edgeOpacity)), lineWidth: lineWidth)
            }

            // Draw nodes and labels
            for node in nodes {
                guard let pt = positions[node.id] else { continue }
                let radius = graphNodeRadius(for: node)
                let isDimmed = effectiveDimFocusID != nil && !connectedToDimFocus.contains(node.id)
                let isActive = node.relativePath == activePath
                let isHovered = node.id == hoveredNodeID

                let fillColor: Color
                if isActive || isHovered {
                    fillColor = palette.accent
                } else if node.isUnresolved {
                    fillColor = palette.secondaryText.opacity(0.45)
                } else {
                    fillColor = palette.primaryText.opacity(0.82)
                }

                let circleRect = CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2)
                context.opacity = isDimmed ? (1.0 - (1.0 - 0.22) * dimAmount) : 1.0
                context.fill(Path(ellipseIn: circleRect), with: .color(fillColor))

                if isActive {
                    context.stroke(
                        Path(ellipseIn: circleRect.insetBy(dx: -3, dy: -3)),
                        with: .color(palette.accent.opacity(0.5)),
                        lineWidth: 2
                    )
                }

                if showLabels && (zoomScale >= 0.45 || isHovered || isActive) {
                    let label = Text(node.title)
                        .font(.system(size: isHovered || isActive ? 12 : 10.5, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(palette.primaryText)
                    let resolved = context.resolve(label)
                    let textSize = resolved.measure(in: CGSize(width: 240, height: 40))
                    let labelCenter = CGPoint(x: pt.x, y: pt.y + radius + 11)
                    let pillRect = CGRect(
                        x: labelCenter.x - textSize.width / 2 - 4,
                        y: labelCenter.y - textSize.height / 2 - 1,
                        width: textSize.width + 8,
                        height: textSize.height + 2
                    )
                    context.fill(
                        RoundedRectangle(cornerRadius: 4).path(in: pillRect),
                        with: .color(palette.editorBackground.opacity(0.82))
                    )
                    context.draw(resolved, at: labelCenter, anchor: .center)
                }
                context.opacity = 1.0
            }
        }
    }
}

private func graphNodeRadius(for node: GraphNode) -> CGFloat {
    CGFloat(min(13.0, 5.0 + Double(node.degree) * 1.1))
}

private func graphScreenPoint(for node: GraphNode, center: CGPoint, panOffset: CGSize, zoomScale: CGFloat) -> CGPoint {
    CGPoint(
        x: center.x + panOffset.width + CGFloat(node.x) * zoomScale,
        y: center.y + panOffset.height + CGFloat(node.y) * zoomScale
    )
}
