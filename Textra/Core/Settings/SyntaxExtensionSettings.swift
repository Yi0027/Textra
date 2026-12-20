//
//  SyntaxExtensionSettings.swift
//  Textra
//
//  Pure-Foundation configuration toggles for Markdown syntax extensions
//  and HTML rendering blocks, shared across macOS, iOS, and watchOS.
//

import Foundation

/// Granular switches for Textra's optional Markdown syntax extensions and HTML plugin groups.
public nonisolated struct SyntaxExtensionSettings: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var coloredHighlights: Bool
    public var superSubScript: Bool
    public var keyboardTags: Bool
    public var detailsBlocks: Bool
    public var underlineTags: Bool
    public var multiColumnBlocks: Bool
    public var interactiveWidgets: Bool
    public var htmlTagsPluginEnabled: Bool
    public var htmlInlineSemantics: Bool
    public var htmlBlockStructure: Bool
    public var htmlInteractiveElements: Bool
    public var htmlMediaAndGraphics: Bool
    public var htmlFormsAndControls: Bool
    public var htmlDeprecatedTags: Bool

    public init(
        isEnabled: Bool = true,
        coloredHighlights: Bool = true,
        superSubScript: Bool = true,
        keyboardTags: Bool = true,
        detailsBlocks: Bool = true,
        underlineTags: Bool = true,
        multiColumnBlocks: Bool = true,
        interactiveWidgets: Bool = true,
        htmlTagsPluginEnabled: Bool = true,
        htmlInlineSemantics: Bool = true,
        htmlBlockStructure: Bool = true,
        htmlInteractiveElements: Bool = true,
        htmlMediaAndGraphics: Bool = true,
        htmlFormsAndControls: Bool = true,
        htmlDeprecatedTags: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.coloredHighlights = coloredHighlights
        self.superSubScript = superSubScript
        self.keyboardTags = keyboardTags
        self.detailsBlocks = detailsBlocks
        self.underlineTags = underlineTags
        self.multiColumnBlocks = multiColumnBlocks
        self.interactiveWidgets = interactiveWidgets
        self.htmlTagsPluginEnabled = htmlTagsPluginEnabled
        self.htmlInlineSemantics = htmlInlineSemantics
        self.htmlBlockStructure = htmlBlockStructure
        self.htmlInteractiveElements = htmlInteractiveElements
        self.htmlMediaAndGraphics = htmlMediaAndGraphics
        self.htmlFormsAndControls = htmlFormsAndControls
        self.htmlDeprecatedTags = htmlDeprecatedTags
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case coloredHighlights
        case superSubScript
        case keyboardTags
        case detailsBlocks
        case underlineTags
        case multiColumnBlocks
        case interactiveWidgets
        case htmlTagsPluginEnabled
        case htmlInlineSemantics
        case htmlBlockStructure
        case htmlInteractiveElements
        case htmlMediaAndGraphics
        case htmlFormsAndControls
        case htmlDeprecatedTags
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.coloredHighlights = try container.decodeIfPresent(Bool.self, forKey: .coloredHighlights) ?? true
        self.superSubScript = try container.decodeIfPresent(Bool.self, forKey: .superSubScript) ?? true
        self.keyboardTags = try container.decodeIfPresent(Bool.self, forKey: .keyboardTags) ?? true
        self.detailsBlocks = try container.decodeIfPresent(Bool.self, forKey: .detailsBlocks) ?? true
        self.underlineTags = try container.decodeIfPresent(Bool.self, forKey: .underlineTags) ?? true
        self.multiColumnBlocks = try container.decodeIfPresent(Bool.self, forKey: .multiColumnBlocks) ?? true
        self.interactiveWidgets = try container.decodeIfPresent(Bool.self, forKey: .interactiveWidgets) ?? true
        self.htmlTagsPluginEnabled = try container.decodeIfPresent(Bool.self, forKey: .htmlTagsPluginEnabled) ?? true
        self.htmlInlineSemantics = try container.decodeIfPresent(Bool.self, forKey: .htmlInlineSemantics) ?? true
        self.htmlBlockStructure = try container.decodeIfPresent(Bool.self, forKey: .htmlBlockStructure) ?? true
        self.htmlInteractiveElements = try container.decodeIfPresent(Bool.self, forKey: .htmlInteractiveElements) ?? true
        self.htmlMediaAndGraphics = try container.decodeIfPresent(Bool.self, forKey: .htmlMediaAndGraphics) ?? true
        self.htmlFormsAndControls = try container.decodeIfPresent(Bool.self, forKey: .htmlFormsAndControls) ?? true
        self.htmlDeprecatedTags = try container.decodeIfPresent(Bool.self, forKey: .htmlDeprecatedTags) ?? true
    }

    public static let allEnabled = SyntaxExtensionSettings()
    public static let allDisabled = SyntaxExtensionSettings(
        isEnabled: false,
        coloredHighlights: false,
        superSubScript: false,
        keyboardTags: true,
        detailsBlocks: true,
        underlineTags: true,
        multiColumnBlocks: false,
        interactiveWidgets: false,
        htmlTagsPluginEnabled: true,
        htmlInlineSemantics: true,
        htmlBlockStructure: true,
        htmlInteractiveElements: true,
        htmlMediaAndGraphics: true,
        htmlFormsAndControls: true,
        htmlDeprecatedTags: true
    )

    public var allowsColoredHighlights: Bool { isEnabled && coloredHighlights }
    public var allowsSuperSubScript: Bool { isEnabled && superSubScript }
    public var allowsKeyboardTags: Bool { htmlTagsPluginEnabled && keyboardTags }
    public var allowsDetailsBlocks: Bool { htmlTagsPluginEnabled && detailsBlocks }
    public var allowsUnderlineTags: Bool { htmlTagsPluginEnabled && underlineTags }
    public var allowsMultiColumnBlocks: Bool { isEnabled && multiColumnBlocks }
    public var allowsInteractiveWidgets: Bool { isEnabled && interactiveWidgets }
    public var allowsHTMLInlineSemantics: Bool { htmlTagsPluginEnabled && htmlInlineSemantics }
    public var allowsHTMLBlockStructure: Bool { htmlTagsPluginEnabled && htmlBlockStructure }
    public var allowsHTMLInteractive: Bool { htmlTagsPluginEnabled && htmlInteractiveElements }
    public var allowsHTMLMediaAndGraphics: Bool { htmlTagsPluginEnabled && htmlMediaAndGraphics }
    public var allowsHTMLFormsAndControls: Bool { htmlTagsPluginEnabled && htmlFormsAndControls }
    public var allowsHTMLDeprecatedTags: Bool { htmlTagsPluginEnabled && htmlDeprecatedTags }
}
