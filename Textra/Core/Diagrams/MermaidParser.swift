//
//  MermaidParser.swift
//  Textra
//
//  Pure-Swift parser for Mermaid diagram code blocks supporting flowchart/graph,
//  sequence, state, pie, mindmap, and gantt diagrams.
//

import Foundation

/// Layout direction for Mermaid flowcharts.
public nonisolated enum FlowchartDirection: String, Codable, Hashable, Sendable {
    case topDown = "TD"
    case leftRight = "LR"
    case bottomTop = "BT"
    case rightLeft = "RL"
}

/// Visual shape of a flowchart node.
public nonisolated enum MermaidNodeShape: Hashable, Sendable {
    case rectangle
    case rounded
    case diamond
    case circle
    case stadium
}

public nonisolated struct MermaidFlowNode: Identifiable, Hashable, Sendable {
    public let id: String
    public var label: String
    public var shape: MermaidNodeShape
}

public nonisolated enum MermaidEdgeStyle: Hashable, Sendable {
    case solidArrow
    case dottedArrow
    case thickArrow
    case line
}

public nonisolated struct MermaidFlowEdge: Identifiable, Hashable, Sendable {
    public var id: String { "\(from)->\(to):\(label ?? "")" }
    public let from: String
    public let to: String
    public let label: String?
    public let style: MermaidEdgeStyle
}

public nonisolated struct MermaidSequenceMessage: Identifiable, Hashable, Sendable {
    public let id: Int
    public let from: String
    public let to: String
    public let text: String
    public let isDashed: Bool
}

public nonisolated struct MermaidStateTransition: Identifiable, Hashable, Sendable {
    public var id: String { "\(from)->\(to):\(label ?? "")" }
    public let from: String
    public let to: String
    public let label: String?
}

public nonisolated struct MermaidPieSlice: Identifiable, Hashable, Sendable {
    public let id: Int
    public let label: String
    public let value: Double
}

public nonisolated struct MermaidMindmapNode: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public var children: [MermaidMindmapNode]

    public init(id: UUID = UUID(), title: String, children: [MermaidMindmapNode] = []) {
        self.id = id
        self.title = title
        self.children = children
    }
}

public nonisolated struct MermaidGanttTask: Identifiable, Hashable, Sendable {
    public let id: Int
    public let title: String
    public let startIndex: Int
    public let durationUnits: Int
    public let durationLabel: String
    public let isDone: Bool
    public let isActive: Bool

    public init(
        id: Int,
        title: String,
        startIndex: Int,
        durationUnits: Int,
        durationLabel: String? = nil,
        isDone: Bool,
        isActive: Bool
    ) {
        self.id = id
        self.title = title
        self.startIndex = startIndex
        self.durationUnits = durationUnits
        self.durationLabel = durationLabel ?? "\(durationUnits)d"
        self.isDone = isDone
        self.isActive = isActive
    }
}

public nonisolated struct MermaidGanttSection: Identifiable, Hashable, Sendable {
    public var id: String { title }
    public let title: String
    public var tasks: [MermaidGanttTask]
}

/// Parsed Mermaid diagram AST.
public nonisolated enum MermaidDiagram: Equatable, Sendable {
    case flowchart(direction: FlowchartDirection, nodes: [MermaidFlowNode], edges: [MermaidFlowEdge])
    case sequence(participants: [String], messages: [MermaidSequenceMessage])
    case state(states: [String], transitions: [MermaidStateTransition])
    case pie(title: String?, slices: [MermaidPieSlice])
    case mindmap(root: MermaidMindmapNode)
    case gantt(title: String?, sections: [MermaidGanttSection])
    case unsupported(raw: String)
}

/// Pure-Swift Mermaid diagram parser.
public nonisolated enum MermaidParser {

    public static func parse(_ source: String) -> MermaidDiagram {
        let rawLines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")

        let nonEmpty = rawLines
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("%%") }

        guard let header = nonEmpty.first else {
            return .unsupported(raw: source)
        }
        let lowerHeader = header.lowercased()

        if lowerHeader.hasPrefix("graph ") || lowerHeader == "graph"
            || lowerHeader.hasPrefix("flowchart ") || lowerHeader == "flowchart" {
            return parseFlowchart(lines: nonEmpty)
        }
        if lowerHeader.hasPrefix("sequencediagram") {
            return parseSequence(lines: Array(nonEmpty.dropFirst()))
        }
        if lowerHeader.hasPrefix("statediagram") {
            return parseStateDiagram(lines: Array(nonEmpty.dropFirst()))
        }
        if lowerHeader.hasPrefix("pie") {
            return parsePie(lines: nonEmpty)
        }
        if lowerHeader.hasPrefix("mindmap") {
            return parseMindmap(rawLines: rawLines)
        }
        if lowerHeader.hasPrefix("gantt") {
            return parseGantt(lines: Array(nonEmpty.dropFirst()))
        }

        return .unsupported(raw: source)
    }

    // MARK: - Flowchart

    private static func parseFlowchart(lines: [String]) -> MermaidDiagram {
        let headerParts = lines[0].split(separator: " ").map(String.init)
        let dirRaw = headerParts.count > 1 ? headerParts[1].uppercased() : "TD"
        let direction: FlowchartDirection
        switch dirRaw {
        case "LR": direction = .leftRight
        case "RL": direction = .rightLeft
        case "BT": direction = .bottomTop
        default: direction = .topDown
        }

        var nodesOrder: [String] = []
        var nodesMap: [String: MermaidFlowNode] = [:]
        var edges: [MermaidFlowEdge] = []

        func registerNode(_ rawToken: String) -> String {
            let parsed = parseFlowNodeToken(rawToken)
            if var existing = nodesMap[parsed.id] {
                if existing.label == existing.id && parsed.label != parsed.id {
                    existing.label = parsed.label
                    existing.shape = parsed.shape
                    nodesMap[parsed.id] = existing
                }
            } else {
                nodesOrder.append(parsed.id)
                nodesMap[parsed.id] = parsed
            }
            return parsed.id
        }

        for line in lines.dropFirst() {
            if line.lowercased().hasPrefix("subgraph ") || line.lowercased() == "end"
                || line.lowercased().hasPrefix("classdef ") || line.lowercased().hasPrefix("style ") {
                continue
            }

            if let edgeMatch = splitFlowEdge(line) {
                let fromID = registerNode(edgeMatch.lhs)
                let toID = registerNode(edgeMatch.rhs)
                edges.append(MermaidFlowEdge(
                    from: fromID,
                    to: toID,
                    label: edgeMatch.label,
                    style: edgeMatch.style
                ))
            } else {
                _ = registerNode(line)
            }
        }

        let orderedNodes = nodesOrder.compactMap { nodesMap[$0] }
        return .flowchart(direction: direction, nodes: orderedNodes, edges: edges)
    }

    private static func splitFlowEdge(_ line: String) -> (lhs: String, rhs: String, label: String?, style: MermaidEdgeStyle)? {
        // Support `-- label -->`, `-->|label|`, `-.->`, `==>`, `-->`, `---`
        let patterns: [(pattern: String, style: MermaidEdgeStyle)] = [
            (#"--\s+(.+?)\s+-->"#, .solidArrow),
            (#"-.->\|(.+?)\|"#, .dottedArrow),
            (#"==>\|(.+?)\|"#, .thickArrow),
            (#"-->\|(.+?)\|"#, .solidArrow),
            (#"-.->"#, .dottedArrow),
            (#"==>"#, .thickArrow),
            (#"-->"#, .solidArrow),
            (#"---"#, .line)
        ]

        let nsLine = line as NSString
        for entry in patterns {
            guard let regex = try? NSRegularExpression(pattern: entry.pattern),
                  let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) else {
                continue
            }
            let lhs = nsLine.substring(to: match.range.location).trimmingCharacters(in: .whitespaces)
            let rhs = nsLine.substring(from: NSMaxRange(match.range)).trimmingCharacters(in: .whitespaces)
            guard !lhs.isEmpty, !rhs.isEmpty else { continue }

            var label: String?
            if match.numberOfRanges > 1 {
                let labelRange = match.range(at: 1)
                if labelRange.location != NSNotFound {
                    label = normalizeMermaidLabel(nsLine.substring(with: labelRange))
                }
            }
            return (lhs, rhs, label, entry.style)
        }
        return nil
    }

    private static func normalizeMermaidLabel(_ raw: String) -> String {
        let withNewlines = raw.replacingOccurrences(
            of: #"(?i)<br\s*/?>"#,
            with: "\n",
            options: .regularExpression
        )
        let unescaped = withNewlines.replacingOccurrences(of: "\\\"", with: "\"")
        let lines = unescaped
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripMatchingOuterQuotes(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.count >= 2,
           ((s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'"))) {
            s = String(s.dropFirst().dropLast())
        }
        return s
    }

    private static func parseFlowNodeToken(_ token: String) -> MermaidFlowNode {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        let delimiters: [(open: String, close: String, shape: MermaidNodeShape)] = [
            ("([", "])", .stadium),
            ("((", "))", .circle),
            ("[", "]", .rectangle),
            ("(", ")", .rounded),
            ("{", "}", .diamond)
        ]

        for delim in delimiters {
            if let openRange = trimmed.range(of: delim.open),
               trimmed.hasSuffix(delim.close),
               openRange.upperBound <= trimmed.index(trimmed.endIndex, offsetBy: -delim.close.count) {
                let id = String(trimmed[..<openRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                let labelEnd = trimmed.index(trimmed.endIndex, offsetBy: -delim.close.count)
                let rawInner = String(trimmed[openRange.upperBound..<labelEnd])
                let label = normalizeMermaidLabel(stripMatchingOuterQuotes(rawInner))
                let finalID = id.isEmpty ? label : id
                return MermaidFlowNode(id: finalID, label: label.isEmpty ? finalID : label, shape: delim.shape)
            }
        }
        let plainLabel = normalizeMermaidLabel(stripMatchingOuterQuotes(trimmed))
        return MermaidFlowNode(id: trimmed, label: plainLabel.isEmpty ? trimmed : plainLabel, shape: .rectangle)
    }

    // MARK: - Sequence Diagram

    private static func parseSequence(lines: [String]) -> MermaidDiagram {
        var participants: [String] = []
        var messages: [MermaidSequenceMessage] = []

        func ensureParticipant(_ name: String) {
            let cleaned = name.trimmingCharacters(in: .whitespaces)
            if !cleaned.isEmpty && !participants.contains(cleaned) {
                participants.append(cleaned)
            }
        }

        for line in lines {
            let lower = line.lowercased()
            if lower.hasPrefix("participant ") || lower.hasPrefix("actor ") {
                let rest = line.split(separator: " ", maxSplits: 1).last.map(String.init) ?? ""
                let name = rest.components(separatedBy: " as ").first ?? rest
                ensureParticipant(name)
                continue
            }

            let arrowTokens = ["-->>", "->>", "-->", "->"]
            var matchedArrow: String?
            var arrowRange: Range<String.Index>?
            for arrow in arrowTokens {
                if let range = line.range(of: arrow) {
                    matchedArrow = arrow
                    arrowRange = range
                    break
                }
            }

            if let matchedArrow, let arrowRange {
                let sender = String(line[..<arrowRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                let after = String(line[arrowRange.upperBound...])
                let parts = after.split(separator: ":", maxSplits: 1).map(String.init)
                let receiver = (parts.first ?? "").trimmingCharacters(in: .whitespaces)
                let text = parts.count > 1 ? normalizeMermaidLabel(parts[1]) : ""

                guard !sender.isEmpty, !receiver.isEmpty else { continue }
                ensureParticipant(sender)
                ensureParticipant(receiver)
                messages.append(MermaidSequenceMessage(
                    id: messages.count,
                    from: sender,
                    to: receiver,
                    text: text,
                    isDashed: matchedArrow.hasPrefix("--")
                ))
            }
        }

        return .sequence(participants: participants, messages: messages)
    }

    // MARK: - State Diagram

    private static func parseStateDiagram(lines: [String]) -> MermaidDiagram {
        var states: [String] = []
        var transitions: [MermaidStateTransition] = []

        func registerState(_ s: String) {
            let cleaned = s.trimmingCharacters(in: .whitespaces)
            if !cleaned.isEmpty && !states.contains(cleaned) {
                states.append(cleaned)
            }
        }

        for line in lines {
            if let arrowRange = line.range(of: "-->") {
                let lhs = String(line[..<arrowRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                let after = String(line[arrowRange.upperBound...])
                let parts = after.split(separator: ":", maxSplits: 1).map(String.init)
                let rhs = (parts.first ?? "").trimmingCharacters(in: .whitespaces)
                let label = parts.count > 1 ? normalizeMermaidLabel(parts[1]) : nil
                guard !lhs.isEmpty, !rhs.isEmpty else { continue }
                registerState(lhs)
                registerState(rhs)
                transitions.append(MermaidStateTransition(from: lhs, to: rhs, label: label))
            }
        }

        return .state(states: states, transitions: transitions)
    }

    // MARK: - Pie Chart

    private static func parsePie(lines: [String]) -> MermaidDiagram {
        var title: String?
        var slices: [MermaidPieSlice] = []

        let headerInline = lines[0].dropFirst(3).trimmingCharacters(in: .whitespaces)
        if headerInline.lowercased().hasPrefix("title ") {
            title = String(headerInline.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        }

        for line in lines.dropFirst() {
            if line.lowercased().hasPrefix("title ") {
                title = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                continue
            }
            if let colonIdx = line.lastIndex(of: ":") {
                let rawLabel = String(line[..<colonIdx])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                let rawValue = String(line[line.index(after: colonIdx)...])
                    .trimmingCharacters(in: .whitespaces)
                if let val = Double(rawValue), val > 0 {
                    slices.append(MermaidPieSlice(id: slices.count, label: rawLabel, value: val))
                }
            }
        }

        return .pie(title: title, slices: slices)
    }

    // MARK: - Mindmap

    private static func parseMindmap(rawLines: [String]) -> MermaidDiagram {
        var contentLines: [(indent: Int, title: String)] = []
        var foundHeader = false

        for line in rawLines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("%%") { continue }
            if !foundHeader && trimmed.lowercased().hasPrefix("mindmap") {
                foundHeader = true
                continue
            }
            let indent = line.prefix { $0 == " " || $0 == "\t" }.count
            let rawTitle = trimmed
                .replacingOccurrences(of: "root((", with: "")
                .replacingOccurrences(of: "))", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "()[]{}"))
            let cleanTitle = normalizeMermaidLabel(stripMatchingOuterQuotes(rawTitle))
            contentLines.append((indent, cleanTitle))
        }

        guard let first = contentLines.first else {
            return .mindmap(root: MermaidMindmapNode(title: "Mindmap"))
        }

        func buildSubtree(startIndex: Int, parentIndent: Int) -> (node: MermaidMindmapNode, nextIndex: Int) {
            let current = contentLines[startIndex]
            var children: [MermaidMindmapNode] = []
            var idx = startIndex + 1

            while idx < contentLines.count && contentLines[idx].indent > current.indent {
                let (child, nextIdx) = buildSubtree(startIndex: idx, parentIndent: current.indent)
                children.append(child)
                idx = nextIdx
            }
            return (MermaidMindmapNode(title: current.title, children: children), idx)
        }

        let (root, _) = buildSubtree(startIndex: 0, parentIndent: first.indent - 1)
        return .mindmap(root: root)
    }

    // MARK: - Gantt

    private static func parseGantt(lines: [String]) -> MermaidDiagram {
        var title: String?
        var sections: [MermaidGanttSection] = []
        var currentTitle = "Tasks"
        var currentTasks: [MermaidGanttTask] = []
        var cursor = 0
        var taskCounter = 0

        func flushSection() {
            if !currentTasks.isEmpty {
                sections.append(MermaidGanttSection(title: currentTitle, tasks: currentTasks))
                currentTasks = []
            }
        }

        for line in lines {
            let lower = line.lowercased()
            if lower.hasPrefix("title ") {
                title = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if lower.hasPrefix("dateformat") || lower.hasPrefix("axisformat") || lower.hasPrefix("excludes") {
                continue
            } else if lower.hasPrefix("section ") {
                flushSection()
                currentTitle = String(line.dropFirst(8)).trimmingCharacters(in: .whitespaces)
            } else if let colonIdx = line.firstIndex(of: ":") {
                let taskTitle = String(line[..<colonIdx]).trimmingCharacters(in: .whitespaces)
                let meta = String(line[line.index(after: colonIdx)...]).lowercased()
                let isDone = meta.contains("done")
                let isActive = meta.contains("active")
                let (duration, durationLabel) = parseDuration(meta)
                currentTasks.append(MermaidGanttTask(
                    id: taskCounter,
                    title: taskTitle,
                    startIndex: cursor,
                    durationUnits: duration,
                    durationLabel: durationLabel,
                    isDone: isDone,
                    isActive: isActive
                ))
                taskCounter += 1
                cursor += duration
            }
        }
        flushSection()

        return .gantt(title: title, sections: sections)
    }

    private static func parseDuration(_ meta: String) -> (units: Int, label: String) {
        for part in meta.components(separatedBy: ",") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.hasSuffix("d"), let days = Int(trimmed.dropLast()), days > 0 {
                return (max(1, min(days, 30)), "\(days)d")
            }
            if trimmed.hasSuffix("w"), let weeks = Int(trimmed.dropLast()), weeks > 0 {
                return (max(1, min(weeks * 7, 35)), "\(weeks)w")
            }
            if trimmed.hasSuffix("h"), let hours = Int(trimmed.dropLast()), hours > 0 {
                return (1, "\(hours)h")
            }
            if trimmed.hasSuffix("m"), let months = Int(trimmed.dropLast()), months > 0 {
                return (max(1, min(months * 30, 35)), "\(months)m")
            }
        }
        return (2, "2d")
    }
}
