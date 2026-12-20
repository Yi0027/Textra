//
//  FreehandSketchModels.swift
//  Textra
//
//  Platform-independent vector & freehand drawing models stored as `.textrasketch` JSON.
//

import Foundation

/// 2D point in sketch coordinate space.
public nonisolated struct SketchPoint: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Interactive tools available in the Freehand Sketchpad.
public nonisolated enum SketchTool: String, CaseIterable, Identifiable, Sendable {
    case select
    case pen
    case rectangle
    case ellipse
    case diamond
    case line
    case arrow
    case text
    case occlusion
    case eraser

    public var id: String { rawValue }
}

/// Geometric or freehand element type stored in a `.textrasketch` file.
public nonisolated enum SketchElementKind: String, Codable, Hashable, Sendable {
    case freehand
    case rectangle
    case ellipse
    case diamond
    case line
    case arrow
    case text
    case occlusion
}

/// Single drawable element inside a `SketchDocument`.
public nonisolated struct SketchElement: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var kind: SketchElementKind
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var points: [SketchPoint]
    public var text: String?
    public var strokeColor: String
    public var fillColor: String?
    public var strokeWidth: Double
    public var occlusionIndex: Int?
    public var occlusionHint: String?

    public init(
        id: UUID = UUID(),
        kind: SketchElementKind,
        x: Double = 0,
        y: Double = 0,
        width: Double = 0,
        height: Double = 0,
        points: [SketchPoint] = [],
        text: String? = nil,
        strokeColor: String = "accent",
        fillColor: String? = nil,
        strokeWidth: Double = 2.5,
        occlusionIndex: Int? = nil,
        occlusionHint: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.points = points
        self.text = text
        self.strokeColor = strokeColor
        self.fillColor = fillColor
        self.strokeWidth = strokeWidth
        self.occlusionIndex = occlusionIndex
        self.occlusionHint = occlusionHint
    }
}

/// Root `.textrasketch` JSON document.
public nonisolated struct SketchDocument: Codable, Equatable, Sendable {
    public var version: Int
    public var elements: [SketchElement]
    public var backgroundImagePath: String?
    public var backgroundImageWidth: Double?
    public var backgroundImageHeight: Double?
    public var occlusionHideAll: Bool?
    public var deckTag: String?

    public init(
        version: Int = 1,
        elements: [SketchElement] = [],
        backgroundImagePath: String? = nil,
        backgroundImageWidth: Double? = nil,
        backgroundImageHeight: Double? = nil,
        occlusionHideAll: Bool? = nil,
        deckTag: String? = nil
    ) {
        self.version = version
        self.elements = elements
        self.backgroundImagePath = backgroundImagePath
        self.backgroundImageWidth = backgroundImageWidth
        self.backgroundImageHeight = backgroundImageHeight
        self.occlusionHideAll = occlusionHideAll
        self.deckTag = deckTag
    }
}

/// JSON encoder and decoder for `.textrasketch` drawings.
public nonisolated enum SketchCodec {
    public static func decode(_ rawText: String) -> SketchDocument {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let doc = try? JSONDecoder().decode(SketchDocument.self, from: data) else {
            return SketchDocument()
        }
        return doc
    }

    public static func encode(_ document: SketchDocument) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(document),
              let str = String(data: data, encoding: .utf8) else {
            return "{\n  \"elements\" : [],\n  \"version\" : 1\n}"
        }
        return str
    }
}
