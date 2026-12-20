//
//  MarkdownAST.swift
//  Textra
//
//  Platform-independent Abstract Syntax Tree for CommonMark, GFM, Obsidian syntax,
//  <details> blocks, and optional Textra syntax extensions.
//

import Foundation

/// Column alignment inside a GFM table.
public nonisolated enum TableColumnAlignment: String, Codable, Hashable, Sendable {
    case left
    case center
    case right
    case none
}

/// Single item in a bullet or ordered list.
public nonisolated struct MarkdownListItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var inlines: [MarkdownInline]
    public var children: [MarkdownBlock]

    public init(id: UUID = UUID(), inlines: [MarkdownInline], children: [MarkdownBlock] = []) {
        self.id = id
        self.inlines = inlines
        self.children = children
    }
}

/// Single checkbox item in a task list.
public nonisolated struct MarkdownTaskItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var isChecked: Bool
    public var inlines: [MarkdownInline]
    public var lineNumber: Int

    public init(id: UUID = UUID(), isChecked: Bool, inlines: [MarkdownInline], lineNumber: Int) {
        self.id = id
        self.isChecked = isChecked
        self.inlines = inlines
        self.lineNumber = lineNumber
    }
}

/// Tab section inside a `:::tabs` block.
public nonisolated struct MarkdownTabSection: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var blocks: [MarkdownBlock]

    public init(id: UUID = UUID(), title: String, blocks: [MarkdownBlock]) {
        self.id = id
        self.title = title
        self.blocks = blocks
    }
}

/// Footnote definition parsed from `[^id]: content`.
public nonisolated struct MarkdownFootnote: Identifiable, Hashable, Sendable {
    public let id: String
    public var inlines: [MarkdownInline]
    public let lineNumber: Int

    public init(id: String, inlines: [MarkdownInline], lineNumber: Int) {
        self.id = id
        self.inlines = inlines
        self.lineNumber = lineNumber
    }
}

/// Inline Markdown AST nodes.
public nonisolated enum MarkdownInline: Hashable, Sendable {
    case text(String)
    case bold([MarkdownInline])
    case italic([MarkdownInline])
    case underline([MarkdownInline])
    case strikethrough([MarkdownInline])
    case inlineCode(String)
    case highlight(color: String?, [MarkdownInline])
    case superscript([MarkdownInline])
    case subscriptText([MarkdownInline])
    case keyboard(String)
    case badge(color: String?, label: String)
    case wikilink(WikilinkReference)
    case markdownLink(label: String, destination: String)
    case footnoteRef(String)
    case inlineMath(String)
    case tag(String)
    case styledHTML(tag: String, attributes: [String: String], children: [MarkdownInline])
    case inlineHTMLVoid(tag: String, attributes: [String: String])
    case softBreak

    /// Extracts plain readable text from an inline array.
    public static func plainText(from inlines: [MarkdownInline]) -> String {
        inlines.map { node in
            switch node {
            case .text(let s):
                return s
            case .bold(let inner), .italic(let inner), .underline(let inner), .strikethrough(let inner),
                 .highlight(_, let inner), .superscript(let inner), .subscriptText(let inner):
                return plainText(from: inner)
            case .inlineCode(let code):
                return code
            case .keyboard(let key):
                return key
            case .badge(_, let label):
                return label
            case .wikilink(let ref):
                return ref.displayText
            case .markdownLink(let label, _):
                return label
            case .footnoteRef(let id):
                return "[\(id)]"
            case .inlineMath(let latex):
                return LaTeXParser.plainUnicodePreview(latex)
            case .tag(let tag):
                return "#\(tag)"
            case .styledHTML(let tag, _, let children):
                if HTMLTagCatalog.invisibleTags.contains(tag) || tag == "rp" {
                    return ""
                }
                if tag == "rt" {
                    let rtText = plainText(from: children)
                    return rtText.isEmpty ? "" : " (\(rtText))"
                }
                return plainText(from: children)
            case .inlineHTMLVoid(let tag, let attrs):
                if tag == "img" {
                    return attrs["alt"] ?? ""
                }
                return ""
            case .softBreak:
                return " "
            }
        }.joined()
    }
}

/// Block-level Markdown AST nodes.
public nonisolated enum MarkdownBlock: Identifiable, Hashable, Sendable {
    case heading(id: UUID = UUID(), level: Int, inlines: [MarkdownInline], lineNumber: Int)
    case paragraph(id: UUID = UUID(), inlines: [MarkdownInline], lineNumber: Int)
    case bulletList(id: UUID = UUID(), items: [MarkdownListItem], lineNumber: Int)
    case orderedList(id: UUID = UUID(), start: Int, items: [MarkdownListItem], lineNumber: Int)
    case taskList(id: UUID = UUID(), items: [MarkdownTaskItem], showProgress: Bool, lineNumber: Int)
    case blockquote(id: UUID = UUID(), blocks: [MarkdownBlock], lineNumber: Int)
    case callout(id: UUID = UUID(), type: String, title: String, foldable: Bool, defaultCollapsed: Bool, blocks: [MarkdownBlock], lineNumber: Int)
    case codeBlock(id: UUID = UUID(), language: String?, code: String, lineNumber: Int)
    case table(id: UUID = UUID(), headers: [[MarkdownInline]], alignments: [TableColumnAlignment], rows: [[[MarkdownInline]]], lineNumber: Int)
    case horizontalRule(id: UUID = UUID(), lineNumber: Int)
    case details(id: UUID = UUID(), summary: String, isOpen: Bool, blocks: [MarkdownBlock], lineNumber: Int)
    case htmlBlock(id: UUID = UUID(), rawHTML: String, lineNumber: Int)
    case columns(id: UUID = UUID(), columns: [[MarkdownBlock]], lineNumber: Int)
    case tabs(id: UUID = UUID(), sections: [MarkdownTabSection], lineNumber: Int)
    case progressBar(id: UUID = UUID(), label: String?, percentage: Double, lineNumber: Int)
    case mathBlock(id: UUID = UUID(), latex: String, lineNumber: Int)
    case embed(id: UUID = UUID(), reference: WikilinkReference, lineNumber: Int)

    public var id: UUID {
        switch self {
        case .heading(let id, _, _, _),
             .paragraph(let id, _, _),
             .bulletList(let id, _, _),
             .orderedList(let id, _, _, _),
             .taskList(let id, _, _, _),
             .blockquote(let id, _, _),
             .callout(let id, _, _, _, _, _, _),
             .codeBlock(let id, _, _, _),
             .table(let id, _, _, _, _),
             .horizontalRule(let id, _),
             .details(let id, _, _, _, _),
             .htmlBlock(let id, _, _),
             .columns(let id, _, _),
             .tabs(let id, _, _),
             .progressBar(let id, _, _, _),
             .mathBlock(let id, _, _),
             .embed(let id, _, _):
            return id
        }
    }

    public var lineNumber: Int {
        switch self {
        case .heading(_, _, _, let line),
             .paragraph(_, _, let line),
             .bulletList(_, _, let line),
             .orderedList(_, _, _, let line),
             .taskList(_, _, _, let line),
             .blockquote(_, _, let line),
             .callout(_, _, _, _, _, _, let line),
             .codeBlock(_, _, _, let line),
             .table(_, _, _, _, let line),
             .horizontalRule(_, let line),
             .details(_, _, _, _, let line),
             .htmlBlock(_, _, let line),
             .columns(_, _, let line),
             .tabs(_, _, let line),
             .progressBar(_, _, _, let line),
             .mathBlock(_, _, let line),
             .embed(_, _, let line):
            return line
        }
    }
}

/// Complete parsed Markdown document with extracted metadata.
public nonisolated struct MarkdownDocument: Equatable, Sendable {
    public var frontmatter: [YAMLProperty]
    public var blocks: [MarkdownBlock]
    public var wikilinks: [WikilinkReference]
    public var tags: [String]
    public var headings: [HeadingItem]
    public var footnotes: [MarkdownFootnote]

    public init(
        frontmatter: [YAMLProperty] = [],
        blocks: [MarkdownBlock] = [],
        wikilinks: [WikilinkReference] = [],
        tags: [String] = [],
        headings: [HeadingItem] = [],
        footnotes: [MarkdownFootnote] = []
    ) {
        self.frontmatter = frontmatter
        self.blocks = blocks
        self.wikilinks = wikilinks
        self.tags = tags
        self.headings = headings
        self.footnotes = footnotes
    }

    /// Returns any aliases listed in YAML frontmatter.
    public var aliases: [String] {
        guard let prop = frontmatter.first(where: { $0.key.lowercased() == "aliases" || $0.key.lowercased() == "alias" }) else {
            return []
        }
        return prop.value
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
