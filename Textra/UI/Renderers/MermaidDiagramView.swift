//
//  MermaidDiagramView.swift
//  Textra
//
//  Pure-Swift native SwiftUI Canvas renderer for Mermaid diagrams
//  (flowchart, sequence, state, pie, mindmap, and gantt).
//

import SwiftUI

/// Renders a ` ```mermaid ` code block natively using SwiftUI Canvas with a Source toggle.
public struct MermaidDiagramView: View {
    public let source: String
    public let palette: TextraThemePalette

    @State private var showSource = false
    @State private var copied = false

    public init(source: String, palette: TextraThemePalette) {
        self.source = source
        self.palette = palette
    }

    public var body: some View {
        let diagram = MermaidParser.parse(source)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Label(diagramBadgeTitle(for: diagram), systemImage: "chart.xyaxis.line")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.accent)

                Spacer()

                Button(showSource ? L10n.tr("mermaid.diagram") : L10n.tr("clipper.source")) {
                    showSource.toggle()
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button {
                    TextraPasteboard.copyString(source)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(palette.border.opacity(0.45))

            if showSource {
                ScrollView(.horizontal) {
                    Text(source)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(12)
                }
            } else {
                diagramBody(for: diagram)
                    .padding(12)
            }
        }
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.border, lineWidth: 1)
        )
    }

    private func diagramBadgeTitle(for diagram: MermaidDiagram) -> String {
        switch diagram {
        case .flowchart: return "MERMAID FLOWCHART"
        case .sequence: return "MERMAID SEQUENCE"
        case .state: return "MERMAID STATE"
        case .pie: return "MERMAID PIE CHART"
        case .mindmap: return "MERMAID MINDMAP"
        case .gantt: return "MERMAID GANTT"
        case .unsupported: return "MERMAID"
        }
    }

    @ViewBuilder
    private func diagramBody(for diagram: MermaidDiagram) -> some View {
        switch diagram {
        case .flowchart(let direction, let nodes, let edges):
            FlowchartDiagramCanvas(direction: direction, nodes: nodes, edges: edges, palette: palette)
        case .sequence(let participants, let messages):
            SequenceDiagramCanvas(participants: participants, messages: messages, palette: palette)
        case .state(let states, let transitions):
            let flowNodes = states.map { s in
                MermaidFlowNode(
                    id: s,
                    label: s == "[*]" ? "●" : s,
                    shape: s == "[*]" ? .circle : .rounded
                )
            }
            let flowEdges = transitions.map {
                MermaidFlowEdge(from: $0.from, to: $0.to, label: $0.label, style: .solidArrow)
            }
            FlowchartDiagramCanvas(direction: .topDown, nodes: flowNodes, edges: flowEdges, palette: palette)
        case .pie(let title, let slices):
            PieDiagramCanvas(title: title, slices: slices, palette: palette)
        case .mindmap(let root):
            MindmapDiagramView(root: root, palette: palette)
        case .gantt(let title, let sections):
            GanttDiagramView(title: title, sections: sections, palette: palette)
        case .unsupported(let raw):
            Text(raw)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(palette.secondaryText)
        }
    }
}

// MARK: - Flowchart & State Canvas

private struct FlowchartDiagramCanvas: View {
    let direction: FlowchartDirection
    let nodes: [MermaidFlowNode]
    let edges: [MermaidFlowEdge]
    let palette: TextraThemePalette

    private struct LayoutResult {
        let rects: [String: CGRect]
        let renderedEdges: [EdgeRenderItem]
        let size: CGSize
    }

    private struct EdgeRenderItem {
        let edge: MermaidFlowEdge
        let path: Path
        let arrowFrom: CGPoint
        let arrowTo: CGPoint
        let labelCenter: CGPoint
        let pillSize: CGSize
    }

    private enum EdgeCurveKind {
        case selfLoop(center: CGPoint, normal: CGPoint)
        case quad(p1: CGPoint, ctrl: CGPoint, p2: CGPoint)
        case line(p1: CGPoint, p2: CGPoint)

        func point(at t: CGFloat) -> CGPoint {
            switch self {
            case .selfLoop(let center, _):
                return center
            case .quad(let p1, let ctrl, let p2):
                let mt = 1 - t
                return CGPoint(
                    x: mt * mt * p1.x + 2 * mt * t * ctrl.x + t * t * p2.x,
                    y: mt * mt * p1.y + 2 * mt * t * ctrl.y + t * t * p2.y
                )
            case .line(let p1, let p2):
                return CGPoint(x: p1.x + (p2.x - p1.x) * t, y: p1.y + (p2.y - p1.y) * t)
            }
        }

        func unitNormal(at t: CGFloat) -> CGPoint {
            let tangent: CGPoint
            switch self {
            case .selfLoop(_, let normal):
                return normal
            case .quad(let p1, let ctrl, let p2):
                let mt = 1 - t
                tangent = CGPoint(
                    x: 2 * mt * (ctrl.x - p1.x) + 2 * t * (p2.x - ctrl.x),
                    y: 2 * mt * (ctrl.y - p1.y) + 2 * t * (p2.y - ctrl.y)
                )
            case .line(let p1, let p2):
                tangent = CGPoint(x: p2.x - p1.x, y: p2.y - p1.y)
            }
            let len = hypot(tangent.x, tangent.y)
            guard len > 0.001 else { return CGPoint(x: 0, y: -1) }
            return CGPoint(x: -tangent.y / len, y: tangent.x / len)
        }
    }

    var body: some View {
        let layout = computeLayout()
        ScrollView([.horizontal, .vertical], showsIndicators: true) {
            Canvas { context, _ in
                // 1. Draw edge strokes & arrowheads
                for item in layout.renderedEdges {
                    let strokeStyle: StrokeStyle
                    switch item.edge.style {
                    case .dottedArrow:
                        strokeStyle = StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                    case .thickArrow:
                        strokeStyle = StrokeStyle(lineWidth: 2.8)
                    case .solidArrow, .line:
                        strokeStyle = StrokeStyle(lineWidth: 1.6)
                    }
                    context.stroke(item.path, with: .color(palette.secondaryText), style: strokeStyle)
                    if item.edge.style != .line {
                        drawArrowhead(context: &context, from: item.arrowFrom, to: item.arrowTo, color: palette.secondaryText)
                    }
                }

                // 2. Draw nodes on top of edge stems
                for node in nodes {
                    guard let rect = layout.rects[node.id] else { continue }
                    let shapePath = pathForNode(node.shape, rect: rect)
                    context.fill(shapePath, with: .color(palette.editorBackground))
                    context.stroke(shapePath, with: .color(palette.accent), lineWidth: 1.7)
                    context.draw(
                        Text(node.label)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.primaryText),
                        at: CGPoint(x: rect.midX, y: rect.midY),
                        anchor: .center
                    )
                }

                // 3. Draw edge label pills last so text is never obscured by nodes or lines
                for item in layout.renderedEdges {
                    guard let label = item.edge.label, !label.isEmpty else { continue }
                    let pillRect = CGRect(
                        x: item.labelCenter.x - item.pillSize.width / 2.0,
                        y: item.labelCenter.y - item.pillSize.height / 2.0,
                        width: item.pillSize.width,
                        height: item.pillSize.height
                    )
                    let pillPath = Path(roundedRect: pillRect, cornerRadius: 6)
                    context.fill(pillPath, with: .color(palette.editorBackground))
                    context.stroke(pillPath, with: .color(palette.border.opacity(0.9)), lineWidth: 1)
                    context.draw(
                        Text(label)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.secondaryText),
                        at: item.labelCenter,
                        anchor: .center
                    )
                }
            }
            .frame(width: layout.size.width, height: layout.size.height)
        }
        .frame(maxHeight: min(max(layout.size.height + 8, 120), 520))
    }

    private func measureText(_ text: String, fontSize: CGFloat, weight: TextraPlatformFontWeight) -> CGSize {
        let font = TextraPlatformFont.systemFont(ofSize: fontSize, weight: weight)
        let lines = text.components(separatedBy: "\n")
        var maxW: CGFloat = 0
        var totalH: CGFloat = 0
        let lineHeight = ceil(fontSize * 1.32)
        for line in lines {
            let lineSize = (line as NSString).size(withAttributes: [.font: font])
            maxW = max(maxW, lineSize.width)
            totalH += max(lineHeight, ceil(lineSize.height))
        }
        return CGSize(width: maxW, height: max(lineHeight, totalH))
    }

    private func nodeSize(for node: MermaidFlowNode) -> CGSize {
        let textSize = measureText(node.label, fontSize: 12, weight: .medium)
        switch node.shape {
        case .circle:
            let d = max(52, ceil(max(textSize.width, textSize.height)) + 26)
            return CGSize(width: d, height: d)
        case .diamond:
            let w = max(140, ceil(textSize.width * 1.48) + 46)
            let h = max(80, ceil(textSize.height * 1.75) + 34)
            return CGSize(width: w, height: h)
        case .stadium:
            return CGSize(width: max(116, ceil(textSize.width) + 44), height: max(44, ceil(textSize.height) + 22))
        case .rectangle, .rounded:
            return CGSize(width: max(116, ceil(textSize.width) + 36), height: max(44, ceil(textSize.height) + 22))
        }
    }

    private func computeLayout() -> LayoutResult {
        guard !nodes.isEmpty else {
            return LayoutResult(rects: [:], renderedEdges: [], size: CGSize(width: 240, height: 100))
        }

        // Assign topological layers via BFS from roots
        var indegree: [String: Int] = Dictionary(nodes.map { ($0.id, 0) }, uniquingKeysWith: { first, _ in first })
        var outgoing: [String: [String]] = [:]
        for edge in edges {
            indegree[edge.to, default: 0] += 1
            outgoing[edge.from, default: []].append(edge.to)
        }

        var layerOf: [String: Int] = [:]
        var queue = nodes.filter { indegree[$0.id, default: 0] == 0 }.map(\.id)
        if queue.isEmpty, let first = nodes.first { queue = [first.id] }
        for id in queue { layerOf[id] = 0 }

        var cursor = 0
        while cursor < queue.count {
            let current = queue[cursor]
            cursor += 1
            let nextLayer = (layerOf[current] ?? 0) + 1
            for neighbor in outgoing[current] ?? [] {
                if layerOf[neighbor] == nil {
                    layerOf[neighbor] = nextLayer
                    queue.append(neighbor)
                }
            }
        }
        for node in nodes where layerOf[node.id] == nil {
            layerOf[node.id] = 0
        }

        var buckets: [Int: [MermaidFlowNode]] = [:]
        for node in nodes {
            buckets[layerOf[node.id, default: 0], default: []].append(node)
        }

        let maxLayer = buckets.keys.max() ?? 0
        let isHorizontal = (direction == .leftRight || direction == .rightLeft)
        let crossGap: CGFloat = 28
        let baseLayerGap: CGFloat = 58
        let margin: CGFloat = 36

        var sizesByID: [String: CGSize] = [:]
        for node in nodes {
            sizesByID[node.id] = nodeSize(for: node)
        }

        // Group into ordered visual layers according to direction.
        var visualLayers: [[MermaidFlowNode]] = []
        for rawLayer in 0...maxLayer {
            let effectiveLayer = (direction == .bottomTop || direction == .rightLeft) ? (maxLayer - rawLayer) : rawLayer
            visualLayers.append(buckets[effectiveLayer] ?? [])
        }
        // Recompute visual layer index map for back-edge detection.
        var visualLayerOf: [String: Int] = [:]
        for (vIdx, items) in visualLayers.enumerated() {
            for node in items {
                visualLayerOf[node.id] = vIdx
            }
        }

        let layerPrimaryExtent: [CGFloat] = visualLayers.map { items in
            items.map { node -> CGFloat in
                let sz = sizesByID[node.id] ?? CGSize(width: 120, height: 46)
                return isHorizontal ? sz.width : sz.height
            }.max() ?? 0
        }
        let layerCrossExtent: [CGFloat] = visualLayers.map { items in
            guard !items.isEmpty else { return 0 }
            let sum = items.reduce(CGFloat(0)) { acc, node in
                let sz = sizesByID[node.id] ?? CGSize(width: 120, height: 46)
                return acc + (isHorizontal ? sz.height : sz.width)
            }
            return sum + CGFloat(max(0, items.count - 1)) * crossGap
        }
        let maxCrossExtent = max(80, layerCrossExtent.max() ?? 80)

        // Ensure edge labels between adjacent layers have enough room — expand gaps when 2+ labeled edges stagger.
        var layerGaps: [CGFloat] = Array(repeating: baseLayerGap, count: max(0, visualLayers.count - 1))
        var labeledEdgesInGap: [Int: [CGSize]] = [:]
        for edge in edges {
            guard let label = edge.label, !label.isEmpty,
                  let l1 = visualLayerOf[edge.from],
                  let l2 = visualLayerOf[edge.to],
                  abs(l2 - l1) == 1 else { continue }
            let gapIdx = min(l1, l2)
            let measured = measureText(label, fontSize: 11, weight: .medium)
            let pillSz = CGSize(width: max(32, ceil(measured.width) + 16), height: max(20, ceil(measured.height) + 8))
            labeledEdgesInGap[gapIdx, default: []].append(pillSz)
        }
        for (gapIdx, pillSizes) in labeledEdgesInGap where layerGaps.indices.contains(gapIdx) {
            let maxW = pillSizes.map(\.width).max() ?? 40
            let maxH = pillSizes.map(\.height).max() ?? 22
            if isHorizontal {
                let needed = pillSizes.count >= 2 ? (maxW * 1.45 + 48) : (maxW + 46)
                layerGaps[gapIdx] = max(layerGaps[gapIdx], needed)
            } else {
                let tiers = CGFloat(min(pillSizes.count, 3))
                let needed = pillSizes.count >= 2
                    ? (tiers * maxH + max(0, tiers - 1) * 10 + 36)
                    : (maxH + 34)
                layerGaps[gapIdx] = max(layerGaps[gapIdx], needed)
            }
        }

        var rects: [String: CGRect] = [:]
        var primaryCursor = margin

        for (vIdx, items) in visualLayers.enumerated() {
            let pExtent = layerPrimaryExtent[vIdx]
            let cExtent = layerCrossExtent[vIdx]
            var crossCursor = margin + max(0, (maxCrossExtent - cExtent) / 2.0)

            for node in items {
                let sz = sizesByID[node.id] ?? CGSize(width: 120, height: 46)
                let rect: CGRect
                if isHorizontal {
                    let x = primaryCursor + (pExtent - sz.width) / 2.0
                    let y = crossCursor
                    rect = CGRect(origin: CGPoint(x: x, y: y), size: sz)
                    crossCursor += sz.height + crossGap
                } else {
                    let x = crossCursor
                    let y = primaryCursor + (pExtent - sz.height) / 2.0
                    rect = CGRect(origin: CGPoint(x: x, y: y), size: sz)
                    crossCursor += sz.width + crossGap
                }
                rects[node.id] = rect
            }

            if vIdx < layerGaps.count {
                primaryCursor += pExtent + layerGaps[vIdx]
            } else {
                primaryCursor += pExtent
            }
        }

        var directedPairs: Set<String> = []
        for e in edges { directedPairs.insert("\(e.from)->\(e.to)") }

        struct PendingEdge {
            let edge: MermaidFlowEdge
            let path: Path
            let arrowFrom: CGPoint
            let arrowTo: CGPoint
            let curveKind: EdgeCurveKind
            let pillSize: CGSize
            var preferredT: CGFloat = 0.5
        }

        var pendingEdges: [PendingEdge] = []
        var backLaneIndex = 0
        for edge in edges {
            guard let fromRect = rects[edge.from],
                  let toRect = rects[edge.to] else { continue }
            let fromShape = nodes.first(where: { $0.id == edge.from })?.shape ?? .rectangle
            let toShape = nodes.first(where: { $0.id == edge.to })?.shape ?? .rectangle

            let fromLayer = visualLayerOf[edge.from] ?? 0
            let toLayer = visualLayerOf[edge.to] ?? 0
            let hasReciprocal = directedPairs.contains("\(edge.to)->\(edge.from)")
            let isSelfLoop = (edge.from == edge.to)
            let isBackEdge = isSelfLoop || (toLayer <= fromLayer) || (hasReciprocal && edge.from > edge.to)

            var path = Path()
            let arrowFrom: CGPoint
            let arrowTo: CGPoint
            let curveKind: EdgeCurveKind

            if isSelfLoop {
                let loopDepth: CGFloat = 46
                if isHorizontal {
                    let p1 = CGPoint(x: fromRect.midX + fromRect.width * 0.18, y: fromRect.maxY)
                    let p2 = CGPoint(x: fromRect.midX - fromRect.width * 0.18, y: fromRect.maxY)
                    let c1 = CGPoint(x: p1.x + 14, y: fromRect.maxY + loopDepth)
                    let c2 = CGPoint(x: p2.x - 14, y: fromRect.maxY + loopDepth)
                    path.move(to: p1)
                    path.addCurve(to: p2, control1: c1, control2: c2)
                    arrowFrom = c2
                    arrowTo = p2
                    curveKind = .selfLoop(
                        center: CGPoint(x: fromRect.midX, y: fromRect.maxY + loopDepth * 0.85),
                        normal: CGPoint(x: 0, y: 1)
                    )
                } else {
                    let p1 = CGPoint(x: fromRect.maxX, y: fromRect.midY + fromRect.height * 0.18)
                    let p2 = CGPoint(x: fromRect.maxX, y: fromRect.midY - fromRect.height * 0.18)
                    let c1 = CGPoint(x: fromRect.maxX + loopDepth, y: p1.y + 14)
                    let c2 = CGPoint(x: fromRect.maxX + loopDepth, y: p2.y - 14)
                    path.move(to: p1)
                    path.addCurve(to: p2, control1: c1, control2: c2)
                    arrowFrom = c2
                    arrowTo = p2
                    curveKind = .selfLoop(
                        center: CGPoint(x: fromRect.maxX + loopDepth * 0.85, y: fromRect.midY),
                        normal: CGPoint(x: 1, y: 0)
                    )
                }
            } else if isBackEdge {
                let laneOffset = CGFloat(backLaneIndex) * 34.0
                backLaneIndex += 1
                let bowDepth: CGFloat = 42.0 + laneOffset

                let ctrl: CGPoint
                if isHorizontal {
                    let arcY = max(fromRect.maxY, toRect.maxY) + bowDepth
                    ctrl = CGPoint(x: (fromRect.midX + toRect.midX) / 2.0, y: arcY)
                } else {
                    let arcX = max(fromRect.maxX, toRect.maxX) + bowDepth
                    ctrl = CGPoint(x: arcX, y: (fromRect.midY + toRect.midY) / 2.0)
                }
                let p1 = shapeBoundaryPoint(rect: fromRect, shape: fromShape, toward: ctrl)
                let p2 = shapeBoundaryPoint(rect: toRect, shape: toShape, toward: ctrl)
                path.move(to: p1)
                path.addQuadCurve(to: p2, control: ctrl)
                arrowFrom = ctrl
                arrowTo = p2
                curveKind = .quad(p1: p1, ctrl: ctrl, p2: p2)
            } else {
                let startCenter = CGPoint(x: fromRect.midX, y: fromRect.midY)
                let endCenter = CGPoint(x: toRect.midX, y: toRect.midY)
                let p1 = shapeBoundaryPoint(rect: fromRect, shape: fromShape, toward: endCenter)
                let p2 = shapeBoundaryPoint(rect: toRect, shape: toShape, toward: startCenter)
                path.move(to: p1)
                path.addLine(to: p2)
                arrowFrom = p1
                arrowTo = p2
                curveKind = .line(p1: p1, p2: p2)
            }

            let pillSize: CGSize
            if let label = edge.label, !label.isEmpty {
                let measured = measureText(label, fontSize: 11, weight: .medium)
                pillSize = CGSize(width: max(32, ceil(measured.width) + 16), height: max(20, ceil(measured.height) + 8))
            } else {
                pillSize = .zero
            }

            pendingEdges.append(PendingEdge(
                edge: edge,
                path: path,
                arrowFrom: arrowFrom,
                arrowTo: arrowTo,
                curveKind: curveKind,
                pillSize: pillSize
            ))
        }

        // Phase A: Detect labeled edge clusters whose midpoint pills overlap and assign symmetric staggered t values.
        let labeledIndices = pendingEdges.indices.filter { pendingEdges[$0].pillSize.width > 0 }
        func pillRectAt(center: CGPoint, size: CGSize) -> CGRect {
            CGRect(x: center.x - size.width / 2.0, y: center.y - size.height / 2.0, width: size.width, height: size.height)
        }

        var visited: Set<Int> = []
        for idx in labeledIndices {
            guard !visited.contains(idx) else { continue }
            var cluster: [Int] = [idx]
            visited.insert(idx)
            var queueIdx = 0
            while queueIdx < cluster.count {
                let cur = cluster[queueIdx]
                queueIdx += 1
                let curCenter = pendingEdges[cur].curveKind.point(at: 0.5)
                let curRect = pillRectAt(center: curCenter, size: pendingEdges[cur].pillSize).insetBy(dx: -6, dy: -6)
                for other in labeledIndices where !visited.contains(other) {
                    let otherCenter = pendingEdges[other].curveKind.point(at: 0.5)
                    let otherRect = pillRectAt(center: otherCenter, size: pendingEdges[other].pillSize).insetBy(dx: -6, dy: -6)
                    if curRect.intersects(otherRect) {
                        visited.insert(other)
                        cluster.append(other)
                    }
                }
            }

            if cluster.count >= 2 {
                cluster.sort { a, b in
                    let pa = pendingEdges[a].curveKind.point(at: 0.5)
                    let pb = pendingEdges[b].curveKind.point(at: 0.5)
                    return isHorizontal ? (pa.y < pb.y) : (pa.x < pb.x)
                }
                let presets: [CGFloat]
                if cluster.count == 2 {
                    presets = [0.30, 0.70]
                } else {
                    presets = (0..<cluster.count).map { k in
                        0.24 + (0.52 * CGFloat(k)) / CGFloat(cluster.count - 1)
                    }
                }
                for (offset, edgeIdx) in cluster.enumerated() {
                    pendingEdges[edgeIdx].preferredT = presets[offset]
                }
            }
        }

        // Phase B: Greedy global collision check against already-placed pills and node rectangles.
        let paddedNodes = rects.values.map { $0.insetBy(dx: -5, dy: -5) }
        var placedPills: [CGRect] = []
        var resolvedCenters: [Int: CGPoint] = [:]

        for idx in labeledIndices {
            let item = pendingEdges[idx]
            let prefT = item.preferredT
            let candidateTs = [prefT, 0.30, 0.70, 0.24, 0.76, 0.50, 0.18, 0.82]
            var candidates: [CGPoint] = []
            for t in candidateTs {
                candidates.append(item.curveKind.point(at: t))
            }
            for t in [prefT, 0.34, 0.66, 0.50] {
                let base = item.curveKind.point(at: t)
                let normal = item.curveKind.unitNormal(at: t)
                for shift: CGFloat in [16, -16, 28, -28, 40, -40] {
                    candidates.append(CGPoint(x: base.x + normal.x * shift, y: base.y + normal.y * shift))
                }
            }

            func intersectionPenalty(for center: CGPoint) -> (pillHits: Int, nodeHits: Int, overlapArea: CGFloat) {
                let candidateRect = pillRectAt(center: center, size: item.pillSize).insetBy(dx: -4, dy: -4)
                var pillHits = 0
                var nodeHits = 0
                var overlapArea: CGFloat = 0
                for placed in placedPills where candidateRect.intersects(placed) {
                    pillHits += 1
                    let inter = candidateRect.intersection(placed)
                    overlapArea += inter.width * inter.height
                }
                for nodeRect in paddedNodes where candidateRect.intersects(nodeRect) {
                    nodeHits += 1
                    let inter = candidateRect.intersection(nodeRect)
                    overlapArea += inter.width * inter.height
                }
                return (pillHits, nodeHits, overlapArea)
            }

            var chosen = candidates[0]
            var bestScore = intersectionPenalty(for: chosen)
            if bestScore.pillHits > 0 || bestScore.nodeHits > 0 {
                for cand in candidates.dropFirst() {
                    let score = intersectionPenalty(for: cand)
                    if score.pillHits == 0 && score.nodeHits == 0 {
                        chosen = cand
                        bestScore = score
                        break
                    }
                    let isBetter = (score.pillHits < bestScore.pillHits)
                        || (score.pillHits == bestScore.pillHits && score.nodeHits < bestScore.nodeHits)
                        || (score.pillHits == bestScore.pillHits && score.nodeHits == bestScore.nodeHits && score.overlapArea < bestScore.overlapArea)
                    if isBetter {
                        chosen = cand
                        bestScore = score
                    }
                }
            }

            resolvedCenters[idx] = chosen
            placedPills.append(pillRectAt(center: chosen, size: item.pillSize).insetBy(dx: -3, dy: -3))
        }

        // Compute true visual bounds (nodes + edge curves + resolved pill rects) and normalize origin padding.
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX: CGFloat = 0
        var maxY: CGFloat = 0

        func includeRect(_ r: CGRect) {
            minX = min(minX, r.minX)
            minY = min(minY, r.minY)
            maxX = max(maxX, r.maxX)
            maxY = max(maxY, r.maxY)
        }

        for r in rects.values { includeRect(r) }
        for (idx, item) in pendingEdges.enumerated() {
            includeRect(item.path.boundingRect)
            if item.pillSize.width > 0, let center = resolvedCenters[idx] {
                includeRect(pillRectAt(center: center, size: item.pillSize))
            }
        }
        if minX == CGFloat.greatestFiniteMagnitude {
            minX = margin
            minY = margin
        }

        let shiftX = minX < margin ? (margin - minX) : 0
        let shiftY = minY < margin ? (margin - minY) : 0
        let shiftTransform = CGAffineTransform(translationX: shiftX, y: shiftY)

        var normalizedRects: [String: CGRect] = [:]
        for (id, r) in rects {
            normalizedRects[id] = r.offsetBy(dx: shiftX, dy: shiftY)
        }

        let finalEdges: [EdgeRenderItem] = pendingEdges.enumerated().map { idx, item in
            let center = (resolvedCenters[idx] ?? item.curveKind.point(at: 0.5))
            return EdgeRenderItem(
                edge: item.edge,
                path: (shiftX != 0 || shiftY != 0) ? item.path.applying(shiftTransform) : item.path,
                arrowFrom: CGPoint(x: item.arrowFrom.x + shiftX, y: item.arrowFrom.y + shiftY),
                arrowTo: CGPoint(x: item.arrowTo.x + shiftX, y: item.arrowTo.y + shiftY),
                labelCenter: CGPoint(x: center.x + shiftX, y: center.y + shiftY),
                pillSize: item.pillSize
            )
        }

        let totalW = max(280, maxX + shiftX + margin)
        let totalH = max(130, maxY + shiftY + margin)
        return LayoutResult(rects: normalizedRects, renderedEdges: finalEdges, size: CGSize(width: totalW, height: totalH))
    }

    private func pathForNode(_ shape: MermaidNodeShape, rect: CGRect) -> Path {
        switch shape {
        case .rectangle:
            return Path(roundedRect: rect, cornerRadius: 5)
        case .rounded:
            return Path(roundedRect: rect, cornerRadius: 14)
        case .stadium:
            return Path(roundedRect: rect, cornerRadius: rect.height / 2)
        case .circle:
            return Path(ellipseIn: rect)
        case .diamond:
            var p = Path()
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            p.closeSubpath()
            return p
        }
    }

    private func shapeBoundaryPoint(rect: CGRect, shape: MermaidNodeShape, toward target: CGPoint) -> CGPoint {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let dx = target.x - center.x
        let dy = target.y - center.y
        let halfW = max(1, rect.width / 2.0)
        let halfH = max(1, rect.height / 2.0)
        guard abs(dx) > 0.001 || abs(dy) > 0.001 else {
            return center
        }

        let t: CGFloat
        switch shape {
        case .circle:
            let denom = sqrt((dx * dx) / (halfW * halfW) + (dy * dy) / (halfH * halfH))
            t = denom > 0 ? 1.0 / denom : 1.0
        case .diamond:
            let denom = abs(dx) / halfW + abs(dy) / halfH
            t = denom > 0 ? 1.0 / denom : 1.0
        case .rectangle, .rounded, .stadium:
            let tx = abs(dx) > 0.0001 ? halfW / abs(dx) : .greatestFiniteMagnitude
            let ty = abs(dy) > 0.0001 ? halfH / abs(dy) : .greatestFiniteMagnitude
            t = min(tx, ty)
        }
        return CGPoint(x: center.x + dx * t, y: center.y + dy * t)
    }

    private func drawArrowhead(context: inout GraphicsContext, from: CGPoint, to: CGPoint, color: Color) {
        let angle = atan2(to.y - from.y, to.x - from.x)
        let arrowLen: CGFloat = 9
        let p1 = CGPoint(x: to.x - arrowLen * cos(angle - .pi / 6), y: to.y - arrowLen * sin(angle - .pi / 6))
        let p2 = CGPoint(x: to.x - arrowLen * cos(angle + .pi / 6), y: to.y - arrowLen * sin(angle + .pi / 6))
        var head = Path()
        head.move(to: to)
        head.addLine(to: p1)
        head.addLine(to: p2)
        head.closeSubpath()
        context.fill(head, with: .color(color))
    }
}

// MARK: - Sequence Diagram

private struct SequenceDiagramCanvas: View {
    let participants: [String]
    let messages: [MermaidSequenceMessage]
    let palette: TextraThemePalette

    var body: some View {
        let colWidth: CGFloat = 140
        let width = max(320, CGFloat(max(1, participants.count)) * colWidth + 40)
        let height = max(160, CGFloat(messages.count) * 48 + 90)

        ScrollView(.horizontal) {
            Canvas { context, _ in
                var xCenters: [String: CGFloat] = [:]
                for (idx, name) in participants.enumerated() {
                    let cx = 20 + colWidth * (CGFloat(idx) + 0.5)
                    xCenters[name] = cx

                    let box = CGRect(x: cx - 54, y: 12, width: 108, height: 32)
                    context.fill(Path(roundedRect: box, cornerRadius: 6), with: .color(palette.editorBackground))
                    context.stroke(Path(roundedRect: box, cornerRadius: 6), with: .color(palette.accent), lineWidth: 1.5)
                    context.draw(Text(name).font(.caption.weight(.semibold)).foregroundStyle(palette.primaryText), at: CGPoint(x: cx, y: 28), anchor: .center)

                    var lifeline = Path()
                    lifeline.move(to: CGPoint(x: cx, y: 44))
                    lifeline.addLine(to: CGPoint(x: cx, y: height - 16))
                    context.stroke(lifeline, with: .color(palette.border), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                }

                for (idx, msg) in messages.enumerated() {
                    guard let x1 = xCenters[msg.from], let x2 = xCenters[msg.to] else { continue }
                    let y = 76 + CGFloat(idx) * 46
                    var line = Path()
                    line.move(to: CGPoint(x: x1, y: y))
                    line.addLine(to: CGPoint(x: x2, y: y))

                    let style = msg.isDashed ? StrokeStyle(lineWidth: 1.5, dash: [5, 4]) : StrokeStyle(lineWidth: 1.5)
                    context.stroke(line, with: .color(palette.accent), style: style)

                    let dir: CGFloat = x2 >= x1 ? 1 : -1
                    var arrow = Path()
                    arrow.move(to: CGPoint(x: x2, y: y))
                    arrow.addLine(to: CGPoint(x: x2 - dir * 8, y: y - 4))
                    arrow.addLine(to: CGPoint(x: x2 - dir * 8, y: y + 4))
                    arrow.closeSubpath()
                    context.fill(arrow, with: .color(palette.accent))

                    if !msg.text.isEmpty {
                        context.draw(
                            Text(msg.text).font(.caption2).foregroundStyle(palette.primaryText),
                            at: CGPoint(x: (x1 + x2) / 2, y: y - 11),
                            anchor: .center
                        )
                    }
                }
            }
            .frame(width: width, height: height)
        }
    }
}

// MARK: - Pie Chart

private struct PieDiagramCanvas: View {
    let title: String?
    let slices: [MermaidPieSlice]
    let palette: TextraThemePalette

    private let colors: [Color] = [.blue, .teal, .purple, .orange, .pink, .green, .indigo]

    var body: some View {
        let total = max(0.0001, slices.reduce(0) { $0 + $1.value })

        VStack(alignment: .leading, spacing: 10) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
            }

            HStack(spacing: 24) {
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let radius = min(size.width, size.height) * 0.44
                    var startAngle = Angle.degrees(-90)

                    for (idx, slice) in slices.enumerated() {
                        let sweep = Angle.degrees((slice.value / total) * 360.0)
                        var wedge = Path()
                        wedge.move(to: center)
                        wedge.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: startAngle + sweep, clockwise: false)
                        wedge.closeSubpath()
                        context.fill(wedge, with: .color(colors[idx % colors.count].opacity(0.85)))
                        context.stroke(wedge, with: .color(palette.editorBackground), lineWidth: 1.5)
                        startAngle += sweep
                    }
                }
                .frame(width: 170, height: 170)

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(slices.enumerated()), id: \.element.id) { idx, slice in
                        let pct = Int(((slice.value / total) * 100).rounded())
                        HStack(spacing: 8) {
                            Circle()
                                .fill(colors[idx % colors.count])
                                .frame(width: 10, height: 10)
                            Text(verbatim: "\(slice.label) — \(pct)%")
                                .font(.caption)
                                .foregroundStyle(palette.primaryText)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Mindmap

private struct MindmapDiagramView: View {
    let root: MermaidMindmapNode
    let palette: TextraThemePalette

    var body: some View {
        ScrollView(.horizontal) {
            MindmapNodeBranchView(node: root, depth: 0, palette: palette)
                .padding(8)
        }
    }
}

private struct MindmapNodeBranchView: View {
    let node: MermaidMindmapNode
    let depth: Int
    let palette: TextraThemePalette

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            Text(node.title)
                .font(.system(size: max(11, 14 - CGFloat(depth)), weight: depth == 0 ? .bold : .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(palette.accent.opacity(max(0.08, 0.25 - Double(depth) * 0.05)), in: Capsule())
                .overlay(Capsule().stroke(palette.accent.opacity(0.45), lineWidth: 1))
                .foregroundStyle(palette.primaryText)

            if !node.children.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(node.children) { child in
                        HStack(spacing: 8) {
                            Rectangle()
                                .fill(palette.border)
                                .frame(width: 16, height: 1.5)
                            MindmapNodeBranchView(node: child, depth: depth + 1, palette: palette)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Gantt

private struct GanttDiagramView: View {
    let title: String?
    let sections: [MermaidGanttSection]
    let palette: TextraThemePalette

    var body: some View {
        let allTasks = sections.flatMap(\.tasks)
        let totalUnits = max(1, allTasks.map { $0.startIndex + $0.durationUnits }.max() ?? 7)

        VStack(alignment: .leading, spacing: 10) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
            }

            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)

                    ForEach(section.tasks) { task in
                        HStack(spacing: 10) {
                            Text(task.title)
                                .font(.caption)
                                .foregroundStyle(palette.primaryText)
                                .frame(width: 155, alignment: .leading)
                                .lineLimit(2)

                            GeometryReader { geo in
                                let trackW = max(80, geo.size.width)
                                let unitW = trackW / CGFloat(totalUnits)
                                let xOffset = CGFloat(task.startIndex) * unitW
                                let rawBarW = CGFloat(task.durationUnits) * unitW
                                let barW = min(max(28, rawBarW), max(28, trackW - xOffset))
                                let barColor: Color = task.isDone
                                    ? Color.green.opacity(0.75)
                                    : (task.isActive ? palette.accent : palette.accent.opacity(0.45))
                                let labelInsideColor: Color = {
                                    if task.isDone || task.isActive {
                                        let bgLum = task.isDone ? 0.45 : TextraColorTools.relativeLuminance(of: palette.accent)
                                        return bgLum > 0.62 ? Color.black.opacity(0.88) : .white
                                    }
                                    return palette.primaryText
                                }()

                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(palette.border.opacity(0.22))
                                        .frame(height: 18)

                                    HStack(spacing: 0) {
                                        ForEach(1..<totalUnits, id: \.self) { step in
                                            Spacer()
                                            Rectangle()
                                                .fill(palette.border.opacity(0.35))
                                                .frame(width: 0.75, height: 18)
                                        }
                                        Spacer()
                                    }

                                    ZStack {
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(barColor)
                                        if barW >= 36 {
                                            Text(verbatim: task.durationLabel)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(labelInsideColor)
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(width: barW, height: 20)
                                    .offset(x: xOffset)

                                    if barW < 36 {
                                        Text(verbatim: task.durationLabel)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(palette.secondaryText)
                                            .offset(x: min(trackW - 24, xOffset + barW + 4))
                                    }
                                }
                            }
                            .frame(height: 22)
                        }
                    }
                }
            }
        }
    }
}
