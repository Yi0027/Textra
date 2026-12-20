//
//  JSONCanvasModels.swift
//  Textra
//
//  Platform-independent data models and JSON codec conforming to the open
//  JSON Canvas 1.0 specification (https://jsoncanvas.org/).
//

import Foundation

/// Node types defined by JSON Canvas 1.0.
public nonisolated enum JSONCanvasNodeType: String, Codable, Hashable, Sendable {
    case text
    case file
    case link
    case group
}

/// Edge attachment sides defined by JSON Canvas 1.0.
public nonisolated enum JSONCanvasSide: String, Codable, CaseIterable, Hashable, Sendable {
    case top
    case right
    case bottom
    case left
}

/// Edge endpoint arrow styles defined by JSON Canvas 1.0.
public nonisolated enum JSONCanvasEndStyle: String, Codable, Hashable, Sendable {
    case none
    case arrow
}

/// A single node (text card, file card, link card, or group) on a `.canvas` board.
public nonisolated struct JSONCanvasNode: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var type: JSONCanvasNodeType
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var color: String?

    // Text node property
    public var text: String?

    // File node properties
    public var file: String?
    public var subpath: String?

    // Link node property
    public var url: String?

    // Group node properties
    public var label: String?
    public var background: String?
    public var backgroundStyle: String?

    public init(
        id: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased(),
        type: JSONCanvasNodeType,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        color: String? = nil,
        text: String? = nil,
        file: String? = nil,
        subpath: String? = nil,
        url: String? = nil,
        label: String? = nil,
        background: String? = nil,
        backgroundStyle: String? = nil
    ) {
        self.id = id
        self.type = type
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.color = color
        self.text = text
        self.file = file
        self.subpath = subpath
        self.url = url
        self.label = label
        self.background = background
        self.backgroundStyle = backgroundStyle
    }
}

/// A directed or undirected edge connecting two canvas nodes.
public nonisolated struct JSONCanvasEdge: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var fromNode: String
    public var fromSide: JSONCanvasSide?
    public var fromEnd: JSONCanvasEndStyle?
    public var toNode: String
    public var toSide: JSONCanvasSide?
    public var toEnd: JSONCanvasEndStyle?
    public var color: String?
    public var label: String?

    public init(
        id: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased(),
        fromNode: String,
        fromSide: JSONCanvasSide? = nil,
        fromEnd: JSONCanvasEndStyle? = nil,
        toNode: String,
        toSide: JSONCanvasSide? = nil,
        toEnd: JSONCanvasEndStyle? = .arrow,
        color: String? = nil,
        label: String? = nil
    ) {
        self.id = id
        self.fromNode = fromNode
        self.fromSide = fromSide
        self.fromEnd = fromEnd
        self.toNode = toNode
        self.toSide = toSide
        self.toEnd = toEnd
        self.color = color
        self.label = label
    }
}

/// Complete JSON Canvas 1.0 document.
public nonisolated struct JSONCanvasDocument: Codable, Equatable, Sendable {
    public var nodes: [JSONCanvasNode]
    public var edges: [JSONCanvasEdge]

    public init(nodes: [JSONCanvasNode] = [], edges: [JSONCanvasEdge] = []) {
        self.nodes = nodes
        self.edges = edges
    }
}

/// Lossless JSON Canvas 1.0 encoder and decoder.
public nonisolated enum JSONCanvasCodec {
    public static func decode(_ rawText: String) -> JSONCanvasDocument {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let doc = try? JSONDecoder().decode(JSONCanvasDocument.self, from: data) else {
            return JSONCanvasDocument()
        }
        return doc
    }

    public static func encode(_ document: JSONCanvasDocument) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(document),
              let string = String(data: data, encoding: .utf8) else {
            return "{\n  \"edges\" : [],\n  \"nodes\" : []\n}"
        }
        return string
    }
}
