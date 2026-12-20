//
//  KnowledgeGraphEngine.swift
//  Textra
//
//  Platform-independent graph builder and force-directed physics layout engine
//  for Global and Local Knowledge Graph views.
//

import Foundation

/// A node in the note knowledge graph.
public nonisolated struct GraphNode: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let relativePath: String?
    public let isUnresolved: Bool
    public let tags: [String]
    public var degree: Int
    public var x: Double
    public var y: Double
    public var vx: Double
    public var vy: Double
    public var isPinned: Bool

    public var isOrphan: Bool { degree == 0 }

    public init(
        id: String,
        title: String,
        relativePath: String?,
        isUnresolved: Bool,
        tags: [String],
        degree: Int = 0,
        x: Double = 0,
        y: Double = 0,
        vx: Double = 0,
        vy: Double = 0,
        isPinned: Bool = false
    ) {
        self.id = id
        self.title = title
        self.relativePath = relativePath
        self.isUnresolved = isUnresolved
        self.tags = tags
        self.degree = degree
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.isPinned = isPinned
    }
}

/// Directed link edge between two graph nodes.
public nonisolated struct GraphEdge: Identifiable, Hashable, Sendable {
    public var id: String { "\(sourceID)->\(targetID)" }
    public let sourceID: String
    public let targetID: String

    public init(sourceID: String, targetID: String) {
        self.sourceID = sourceID
        self.targetID = targetID
    }
}

/// Filter options for Global Graph View.
public nonisolated struct GraphFilterOptions: Equatable, Sendable {
    public var searchQuery: String = ""
    public var tagFilter: String = ""
    public var showOrphans: Bool = true
    public var showUnresolved: Bool = false

    public init(
        searchQuery: String = "",
        tagFilter: String = "",
        showOrphans: Bool = true,
        showUnresolved: Bool = false
    ) {
        self.searchQuery = searchQuery
        self.tagFilter = tagFilter
        self.showOrphans = showOrphans
        self.showUnresolved = showUnresolved
    }
}

/// Builds Global/Local graphs from `VaultLinkIndex` and steps force-directed physics.
public enum KnowledgeGraphEngine {

    /// Builds the full vault graph respecting active filters.
    public static func buildGlobalGraph(
        from index: VaultLinkIndex,
        filter: GraphFilterOptions = GraphFilterOptions()
    ) -> (nodes: [GraphNode], edges: [GraphEdge]) {
        var nodesByID: [String: GraphNode] = [:]
        var edgeSet: Set<GraphEdge> = []
        var degrees: [String: Int] = [:]

        let entries = index.entriesByPath.values.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        // Seed initial positions in a wide deterministic spiral so titles start separated.
        for (idx, entry) in entries.enumerated() {
            if !matchesFilter(entry: entry, filter: filter) { continue }
            let angle = Double(idx) * 2.399963229728653
            let radius = 85.0 * sqrt(Double(idx + 1))
            nodesByID[entry.relativePath] = GraphNode(
                id: entry.relativePath,
                title: entry.title,
                relativePath: entry.relativePath,
                isUnresolved: false,
                tags: entry.tags,
                x: cos(angle) * radius,
                y: sin(angle) * radius
            )
        }

        for entry in entries where nodesByID[entry.relativePath] != nil {
            for link in entry.wikilinks where !link.target.isEmpty {
                if let resolved = index.resolveWikilink(link.target) {
                    guard resolved != entry.relativePath, nodesByID[resolved] != nil else { continue }
                    let edge = GraphEdge(sourceID: entry.relativePath, targetID: resolved)
                    if edgeSet.insert(edge).inserted {
                        degrees[entry.relativePath, default: 0] += 1
                        degrees[resolved, default: 0] += 1
                    }
                } else if filter.showUnresolved {
                    let unresolvedID = "unresolved:\(link.target.lowercased())"
                    if nodesByID[unresolvedID] == nil {
                        let count = nodesByID.count
                        let angle = Double(count) * 2.399963229728653
                        let radius = 45.0 * sqrt(Double(count + 1))
                        nodesByID[unresolvedID] = GraphNode(
                            id: unresolvedID,
                            title: link.target,
                            relativePath: nil,
                            isUnresolved: true,
                            tags: [],
                            x: cos(angle) * radius,
                            y: sin(angle) * radius
                        )
                    }
                    let edge = GraphEdge(sourceID: entry.relativePath, targetID: unresolvedID)
                    if edgeSet.insert(edge).inserted {
                        degrees[entry.relativePath, default: 0] += 1
                        degrees[unresolvedID, default: 0] += 1
                    }
                }
            }
        }

        var resultNodes = nodesByID.values.map { node -> GraphNode in
            var copy = node
            copy.degree = degrees[node.id, default: 0]
            return copy
        }

        if !filter.showOrphans {
            let keptIDs = Set(resultNodes.filter { !$0.isOrphan }.map(\.id))
            resultNodes.removeAll { !keptIDs.contains($0.id) }
            edgeSet = Set(edgeSet.filter { keptIDs.contains($0.sourceID) && keptIDs.contains($0.targetID) })
        }

        resultNodes.sort { $0.id < $1.id }
        return (resultNodes, Array(edgeSet))
    }

    /// Builds a neighborhood subgraph centered on `centerRelativePath` up to `depth` hops.
    public static func buildLocalGraph(
        around centerRelativePath: String,
        from index: VaultLinkIndex,
        depth: Int = 1,
        showUnresolved: Bool = false
    ) -> (nodes: [GraphNode], edges: [GraphEdge]) {
        guard index.entriesByPath[centerRelativePath] != nil else { return ([], []) }

        let (allNodes, allEdges) = buildGlobalGraph(
            from: index,
            filter: GraphFilterOptions(showOrphans: true, showUnresolved: showUnresolved)
        )
        let nodeLookup = Dictionary(allNodes.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

        var visited: Set<String> = [centerRelativePath]
        var frontier: Set<String> = [centerRelativePath]
        let clampedDepth = max(1, min(depth, 3))

        for _ in 0..<clampedDepth {
            var nextFrontier: Set<String> = []
            for edge in allEdges {
                if frontier.contains(edge.sourceID) && !visited.contains(edge.targetID) {
                    visited.insert(edge.targetID)
                    nextFrontier.insert(edge.targetID)
                }
                if frontier.contains(edge.targetID) && !visited.contains(edge.sourceID) {
                    visited.insert(edge.sourceID)
                    nextFrontier.insert(edge.sourceID)
                }
            }
            frontier = nextFrontier
            if frontier.isEmpty { break }
        }

        let localEdges = allEdges.filter { visited.contains($0.sourceID) && visited.contains($0.targetID) }
        var localNodes = visited.compactMap { nodeLookup[$0] }

        // Place center node at origin and stagger neighbors at an offset angle to avoid flat collinear layouts.
        let neighborCount = max(1, localNodes.filter { $0.id != centerRelativePath }.count)
        var neighborIdx = 0
        for idx in localNodes.indices {
            if localNodes[idx].id == centerRelativePath {
                localNodes[idx].x = 0
                localNodes[idx].y = 0
            } else {
                let angle = -Double.pi / 3.0 + (Double(neighborIdx) / Double(neighborCount)) * Double.pi * 2.0
                localNodes[idx].x = cos(angle) * 130.0
                localNodes[idx].y = sin(angle) * 130.0
                neighborIdx += 1
            }
        }

        localNodes.sort { $0.id < $1.id }
        return (localNodes, localEdges)
    }

    /// Estimates the visual half-width and half-height (in world points) needed for a node and its title label.
    public static func estimatedLabelHalfSize(for node: GraphNode) -> (halfW: Double, halfH: Double) {
        let charCount = min(max(node.title.count, 6), 34)
        let halfW = Double(charCount) * 3.8 + 18.0
        let halfH = 30.0
        return (halfW, halfH)
    }

    /// Computes the combined bounding box of all nodes including their estimated title label footprints.
    public static func boundingBox(of nodes: [GraphNode]) -> (minX: Double, maxX: Double, minY: Double, maxY: Double) {
        guard let first = nodes.first else { return (-100, 100, -100, 100) }
        let firstSize = estimatedLabelHalfSize(for: first)
        var minX = first.x - firstSize.halfW
        var maxX = first.x + firstSize.halfW
        var minY = first.y - firstSize.halfH
        var maxY = first.y + firstSize.halfH

        for node in nodes.dropFirst() {
            let size = estimatedLabelHalfSize(for: node)
            minX = min(minX, node.x - size.halfW)
            maxX = max(maxX, node.x + size.halfW)
            minY = min(minY, node.y - size.halfH)
            maxY = max(maxY, node.y + size.halfH)
        }
        return (minX, maxX, minY, maxY)
    }

    /// Advances force-directed layout by one simulation tick, enforcing label-box separation.
    public static func stepPhysics(
        nodes: inout [GraphNode],
        edges: [GraphEdge],
        repulsion: Double = 6800.0,
        springLength: Double = 145.0,
        springStiffness: Double = 0.04,
        centerGravity: Double = 0.014,
        damping: Double = 0.80,
        avoidLabelOverlap: Bool = true
    ) {
        let count = nodes.count
        guard count > 1 else { return }

        var indexByID: [String: Int] = [:]
        indexByID.reserveCapacity(count)
        for idx in 0..<count {
            indexByID[nodes[idx].id] = idx
        }

        let labelSizes = nodes.map { estimatedLabelHalfSize(for: $0) }
        var fx = Array(repeating: 0.0, count: count)
        var fy = Array(repeating: 0.0, count: count)

        // Pairwise Coulomb repulsion + gentle center gravity + label bounding-box separation
        for i in 0..<count {
            fx[i] -= nodes[i].x * centerGravity
            fy[i] -= nodes[i].y * centerGravity

            for j in (i + 1)..<count {
                let dx = nodes[i].x - nodes[j].x
                let dy = nodes[i].y - nodes[j].y
                let distSq = max(dx * dx + dy * dy, 25.0)
                let dist = sqrt(distSq)
                let force = repulsion / distSq
                let ux = (dx / dist) * force
                let uy = (dy / dist) * force
                fx[i] += ux
                fy[i] += uy
                fx[j] -= ux
                fy[j] -= uy

                if avoidLabelOverlap {
                    let reqW = labelSizes[i].halfW + labelSizes[j].halfW
                    let reqH = labelSizes[i].halfH + labelSizes[j].halfH
                    let overlapX = reqW - abs(dx)
                    let overlapY = reqH - abs(dy)

                    if overlapX > 0 && overlapY > 0 {
                        // Prefer vertical staggering so connected horizontal neighbors remain compact and legible.
                        if overlapY <= overlapX * 1.25 {
                            let signY: Double = abs(dy) < 1.0 ? (i < j ? -1.0 : 1.0) : (dy >= 0 ? 1.0 : -1.0)
                            let push = min(overlapY, 22.0) * 0.24
                            fy[i] += signY * push
                            fy[j] -= signY * push
                        } else {
                            let signX: Double = abs(dx) < 1.0 ? (i < j ? -1.0 : 1.0) : (dx >= 0 ? 1.0 : -1.0)
                            let push = min(overlapX, 22.0) * 0.24
                            fx[i] += signX * push
                            fx[j] -= signX * push
                        }
                    }
                }
            }
        }

        // Hooke spring attraction along edges
        for edge in edges {
            guard let i = indexByID[edge.sourceID], let j = indexByID[edge.targetID] else { continue }
            let dx = nodes[j].x - nodes[i].x
            let dy = nodes[j].y - nodes[i].y
            let dist = max(sqrt(dx * dx + dy * dy), 1.0)
            let displacement = dist - springLength
            let force = displacement * springStiffness
            let ux = (dx / dist) * force
            let uy = (dy / dist) * force
            fx[i] += ux
            fy[i] += uy
            fx[j] -= ux
            fy[j] -= uy
        }

        // Integrate velocities and clamp max displacement
        for i in 0..<count where !nodes[i].isPinned {
            nodes[i].vx = (nodes[i].vx + fx[i]) * damping
            nodes[i].vy = (nodes[i].vy + fy[i]) * damping
            let speed = hypot(nodes[i].vx, nodes[i].vy)
            if speed > 18.0 {
                nodes[i].vx = (nodes[i].vx / speed) * 18.0
                nodes[i].vy = (nodes[i].vy / speed) * 18.0
            }
            nodes[i].x += nodes[i].vx
            nodes[i].y += nodes[i].vy
        }
    }

    private static func matchesFilter(entry: IndexedNoteEntry, filter: GraphFilterOptions) -> Bool {
        let query = filter.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            let matchesText = entry.title.localizedCaseInsensitiveContains(query)
                || entry.relativePath.localizedCaseInsensitiveContains(query)
            if !matchesText { return false }
        }

        let tagFilter = filter.tagFilter
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .lowercased()
        if !tagFilter.isEmpty {
            let hasTag = entry.tags.contains { tag in
                let lower = tag.lowercased()
                return lower == tagFilter || lower.hasPrefix("\(tagFilter)/")
            }
            if !hasTag { return false }
        }

        return true
    }
}
