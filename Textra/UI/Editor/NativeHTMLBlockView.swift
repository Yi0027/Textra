//
//  NativeHTMLBlockView.swift
//  Textra
//
//  100% native SwiftUI renderer (zero WKWebView) for HTML5 & legacy tags:
//  CSS styles, semantic sections, pre/lists/dl/figure, colspan/rowspan tables,
//  interactive forms/controls/meter/dialog, AVFoundation media, Canvas SVG, and MathML.
//

import AVFoundation
import SwiftUI

// MARK: - CSS Color & Style Resolver

public enum HTMLColorResolver {
    private static let namedColors: [String: (Double, Double, Double)] = [
        "aliceblue": (0.941, 0.973, 1.0), "antiquewhite": (0.980, 0.922, 0.843),
        "aqua": (0.0, 1.0, 1.0), "aquamarine": (0.498, 1.0, 0.831),
        "azure": (0.941, 1.0, 1.0), "beige": (0.961, 0.961, 0.863),
        "bisque": (1.0, 0.894, 0.769), "black": (0.0, 0.0, 0.0),
        "blanchedalmond": (1.0, 0.922, 0.804), "blue": (0.0, 0.0, 1.0),
        "blueviolet": (0.541, 0.169, 0.886), "brown": (0.647, 0.165, 0.165),
        "burlywood": (0.871, 0.722, 0.529), "cadetblue": (0.373, 0.620, 0.627),
        "chartreuse": (0.498, 1.0, 0.0), "chocolate": (0.824, 0.412, 0.118),
        "coral": (1.0, 0.498, 0.314), "cornflowerblue": (0.392, 0.584, 0.929),
        "cornsilk": (1.0, 0.973, 0.863), "crimson": (0.863, 0.078, 0.235),
        "cyan": (0.0, 1.0, 1.0), "darkblue": (0.0, 0.0, 0.545),
        "darkcyan": (0.0, 0.545, 0.545), "darkgoldenrod": (0.722, 0.525, 0.043),
        "darkgray": (0.663, 0.663, 0.663), "darkgrey": (0.663, 0.663, 0.663),
        "darkgreen": (0.0, 0.392, 0.0), "darkkhaki": (0.741, 0.718, 0.420),
        "darkmagenta": (0.545, 0.0, 0.545), "darkolivegreen": (0.333, 0.420, 0.184),
        "darkorange": (1.0, 0.549, 0.0), "darkorchid": (0.600, 0.196, 0.800),
        "darkred": (0.545, 0.0, 0.0), "darksalmon": (0.914, 0.588, 0.478),
        "darkseagreen": (0.561, 0.737, 0.561), "darkslateblue": (0.282, 0.239, 0.545),
        "darkslategray": (0.184, 0.310, 0.310), "darkslategrey": (0.184, 0.310, 0.310),
        "darkturquoise": (0.0, 0.808, 0.820), "darkviolet": (0.580, 0.0, 0.827),
        "deeppink": (1.0, 0.078, 0.576), "deepskyblue": (0.0, 0.749, 1.0),
        "dimgray": (0.412, 0.412, 0.412), "dimgrey": (0.412, 0.412, 0.412),
        "dodgerblue": (0.118, 0.565, 1.0), "firebrick": (0.698, 0.133, 0.133),
        "floralwhite": (1.0, 0.980, 0.941), "forestgreen": (0.133, 0.545, 0.133),
        "fuchsia": (1.0, 0.0, 1.0), "gainsboro": (0.863, 0.863, 0.863),
        "ghostwhite": (0.973, 0.973, 1.0), "gold": (1.0, 0.843, 0.0),
        "goldenrod": (0.855, 0.647, 0.125), "gray": (0.502, 0.502, 0.502),
        "grey": (0.502, 0.502, 0.502), "green": (0.0, 0.502, 0.0),
        "greenyellow": (0.678, 1.0, 0.184), "honeydew": (0.941, 1.0, 0.941),
        "hotpink": (1.0, 0.412, 0.706), "indianred": (0.804, 0.361, 0.361),
        "indigo": (0.294, 0.0, 0.510), "ivory": (1.0, 1.0, 0.941),
        "khaki": (0.941, 0.902, 0.549), "lavender": (0.902, 0.902, 0.980),
        "lavenderblush": (1.0, 0.941, 0.961), "lawngreen": (0.486, 0.988, 0.0),
        "lemonchiffon": (1.0, 0.980, 0.804), "lightblue": (0.678, 0.847, 0.902),
        "lightcoral": (0.941, 0.502, 0.502), "lightcyan": (0.878, 1.0, 1.0),
        "lightgoldenrodyellow": (0.980, 0.980, 0.824), "lightgray": (0.827, 0.827, 0.827),
        "lightgrey": (0.827, 0.827, 0.827), "lightgreen": (0.565, 0.933, 0.565),
        "lightpink": (1.0, 0.714, 0.757), "lightsalmon": (1.0, 0.627, 0.478),
        "lightseagreen": (0.125, 0.698, 0.667), "lightskyblue": (0.529, 0.808, 0.980),
        "lightslategray": (0.467, 0.533, 0.600), "lightslategrey": (0.467, 0.533, 0.600),
        "lightsteelblue": (0.690, 0.769, 0.871), "lightyellow": (1.0, 1.0, 0.878),
        "lime": (0.0, 1.0, 0.0), "limegreen": (0.196, 0.804, 0.196),
        "linen": (0.980, 0.941, 0.902), "magenta": (1.0, 0.0, 1.0),
        "maroon": (0.502, 0.0, 0.0), "mediumaquamarine": (0.400, 0.804, 0.667),
        "mediumblue": (0.0, 0.0, 0.804), "mediumorchid": (0.729, 0.333, 0.827),
        "mediumpurple": (0.576, 0.439, 0.859), "mediumseagreen": (0.235, 0.702, 0.443),
        "mediumslateblue": (0.482, 0.408, 0.933), "mediumspringgreen": (0.0, 0.980, 0.604),
        "mediumturquoise": (0.282, 0.820, 0.800), "mediumvioletred": (0.780, 0.082, 0.522),
        "midnightblue": (0.098, 0.098, 0.439), "mintcream": (0.961, 1.0, 0.980),
        "mistyrose": (1.0, 0.894, 0.882), "moccasin": (1.0, 0.894, 0.710),
        "navajowhite": (1.0, 0.871, 0.678), "navy": (0.0, 0.0, 0.502),
        "oldlace": (0.992, 0.961, 0.902), "olive": (0.502, 0.502, 0.0),
        "olivedrab": (0.420, 0.557, 0.137), "orange": (1.0, 0.647, 0.0),
        "orangered": (1.0, 0.271, 0.0), "orchid": (0.855, 0.439, 0.839),
        "palegoldenrod": (0.933, 0.910, 0.667), "palegreen": (0.596, 0.984, 0.596),
        "paleturquoise": (0.686, 0.933, 0.933), "palevioletred": (0.859, 0.439, 0.576),
        "papayawhip": (1.0, 0.937, 0.835), "peachpuff": (1.0, 0.855, 0.725),
        "peru": (0.804, 0.522, 0.247), "pink": (1.0, 0.753, 0.796),
        "plum": (0.867, 0.627, 0.867), "powderblue": (0.690, 0.878, 0.902),
        "purple": (0.502, 0.0, 0.502), "rebeccapurple": (0.400, 0.200, 0.600),
        "red": (1.0, 0.0, 0.0), "rosybrown": (0.737, 0.561, 0.561),
        "royalblue": (0.255, 0.412, 0.882), "saddlebrown": (0.545, 0.271, 0.075),
        "salmon": (0.980, 0.502, 0.447), "sandybrown": (0.957, 0.643, 0.376),
        "seagreen": (0.180, 0.545, 0.341), "seashell": (1.0, 0.961, 0.933),
        "sienna": (0.627, 0.322, 0.176), "silver": (0.753, 0.753, 0.753),
        "skyblue": (0.529, 0.808, 0.922), "slateblue": (0.416, 0.353, 0.804),
        "slategray": (0.439, 0.502, 0.565), "slategrey": (0.439, 0.502, 0.565),
        "snow": (1.0, 0.980, 0.980), "springgreen": (0.0, 1.0, 0.498),
        "steelblue": (0.275, 0.510, 0.706), "tan": (0.824, 0.706, 0.549),
        "teal": (0.0, 0.502, 0.502), "thistle": (0.847, 0.749, 0.847),
        "tomato": (1.0, 0.388, 0.278), "turquoise": (0.251, 0.878, 0.816),
        "violet": (0.933, 0.510, 0.933), "wheat": (0.961, 0.871, 0.702),
        "white": (1.0, 1.0, 1.0), "whitesmoke": (0.961, 0.961, 0.961),
        "yellow": (1.0, 1.0, 0.0), "yellowgreen": (0.604, 0.804, 0.196)
    ]

    public static func color(from raw: String?) -> Color? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, trimmed != "none", trimmed != "transparent" else { return nil }

        if trimmed.hasPrefix("#") {
            let hex = String(trimmed.dropFirst())
            if hex.count == 3, let v = UInt32(hex, radix: 16) {
                let r = Double((v >> 8) & 0xF) / 15.0
                let g = Double((v >> 4) & 0xF) / 15.0
                let b = Double(v & 0xF) / 15.0
                return Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
            }
            if hex.count == 6, let v = UInt32(hex, radix: 16) {
                let r = Double((v >> 16) & 0xFF) / 255.0
                let g = Double((v >> 8) & 0xFF) / 255.0
                let b = Double(v & 0xFF) / 255.0
                return Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
            }
            if hex.count == 8, let v = UInt32(hex, radix: 16) {
                let r = Double((v >> 24) & 0xFF) / 255.0
                let g = Double((v >> 16) & 0xFF) / 255.0
                let b = Double((v >> 8) & 0xFF) / 255.0
                let a = Double(v & 0xFF) / 255.0
                return Color(.sRGB, red: r, green: g, blue: b, opacity: a)
            }
        }

        if (trimmed.hasPrefix("rgb(") || trimmed.hasPrefix("rgba(")) && trimmed.hasSuffix(")"),
           let openParen = trimmed.firstIndex(of: "(") {
            let inner = String(trimmed[trimmed.index(after: openParen)..<trimmed.index(before: trimmed.endIndex)])
            let parts = inner.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" }).map(String.init)
            if parts.count >= 3,
               let r = Double(parts[0]),
               let g = Double(parts[1]),
               let b = Double(parts[2]) {
                let a = parts.count >= 4 ? (Double(parts[3]) ?? 1.0) : 1.0
                return Color(.sRGB, red: r / 255.0, green: g / 255.0, blue: b / 255.0, opacity: a)
            }
        }

        if let rgb = namedColors[trimmed] {
            return Color(.sRGB, red: rgb.0, green: rgb.1, blue: rgb.2, opacity: 1.0)
        }
        return nil
    }
}

private struct HTMLStyledBoxModifier: ViewModifier {
    let style: HTMLInlineStyle
    let palette: TextraThemePalette

    func body(content: Content) -> some View {
        let horizontalAlign: Alignment = {
            switch style.textAlign {
            case .center: return .center
            case .trailing: return .trailing
            default: return .leading
            }
        }()
        let textAlignment: TextAlignment = {
            switch style.textAlign {
            case .center: return .center
            case .trailing: return .trailing
            default: return .leading
            }
        }()
        let bg = HTMLColorResolver.color(from: style.backgroundColor)
        let border = HTMLColorResolver.color(from: style.borderColor) ?? (style.borderWidth != nil ? palette.border : nil)

        content
            .foregroundStyle(HTMLColorResolver.color(from: style.textColor) ?? palette.primaryText)
            .multilineTextAlignment(textAlignment)
            .frame(maxWidth: style.textAlign != nil ? .infinity : nil, alignment: horizontalAlign)
            .padding(style.padding ?? 0)
            .background {
                if let bg {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(bg)
                }
            }
            .overlay {
                if let border, let bw = style.borderWidth, bw > 0 {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(border, lineWidth: max(1, bw))
                }
            }
            .opacity(style.opacity ?? 1.0)
            .padding(.vertical, style.marginVertical ?? 0)
    }
}

// MARK: - Top-Level Native HTML Block Dispatcher

public struct NativeHTMLBlockView: View {
    public let rawHTML: String
    public var styleSheet: HTMLStyleSheet = HTMLStyleSheet()
    public let palette: TextraThemePalette
    public let fontSize: Double
    public var vaultRootURL: URL? = nil
    public var currentNoteRelativePath: String? = nil
    public var allVaultFilePaths: [String] = []
    public var syntax: SyntaxExtensionSettings = .allEnabled
    public let onOpenWikilink: (WikilinkReference) -> Void
    public var onJumpToFootnote: ((String) -> Void)? = nil
    public var onJumpToAnchor: ((String) -> Void)? = nil

    public var body: some View {
        let nodes = HTMLDocumentParser.parseFragment(rawHTML)
        HTMLNodeListView(
            nodes: nodes,
            styleSheet: styleSheet,
            palette: palette,
            fontSize: fontSize,
            vaultRootURL: vaultRootURL,
            currentNoteRelativePath: currentNoteRelativePath,
            allVaultFilePaths: allVaultFilePaths,
            syntax: syntax,
            inheritedAlignment: nil,
            onOpenWikilink: onOpenWikilink,
            onJumpToFootnote: onJumpToFootnote,
            onJumpToAnchor: onJumpToAnchor
        )
    }
}

private struct HTMLNodeListView: View {
    let nodes: [HTMLNode]
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    let currentNoteRelativePath: String?
    let allVaultFilePaths: [String]
    let syntax: SyntaxExtensionSettings
    let inheritedAlignment: HTMLTextAlignment?
    let onOpenWikilink: (WikilinkReference) -> Void
    let onJumpToFootnote: ((String) -> Void)?
    let onJumpToAnchor: ((String) -> Void)?

    var body: some View {
        let groupedRuns = groupNodesForFlow(nodes)
        VStack(alignment: alignmentFor(inheritedAlignment), spacing: 8) {
            ForEach(Array(groupedRuns.enumerated()), id: \.offset) { _, run in
                switch run {
                case .inlineRun(let inlineNodes):
                    let lines = splitInlineNodesByLineBreak(inlineNodes)
                    if lines.count <= 1 {
                        let rawFragment = HTMLDocumentParser.serializeInlineFlow(inlineNodes)
                        let parsed = MarkdownParser.parseInlines(rawFragment, lineNumber: 1, syntax: syntax)
                        if !parsed.isEmpty {
                            InlineRichTextView(
                                inlines: parsed,
                                palette: palette,
                                baseFont: .system(size: fontSize),
                                styleSheet: styleSheet,
                                onOpenWikilink: onOpenWikilink,
                                onJumpToFootnote: onJumpToFootnote,
                                onJumpToAnchor: onJumpToAnchor
                            )
                            .multilineTextAlignment(textAlignmentFor(inheritedAlignment))
                            .frame(maxWidth: inheritedAlignment != nil ? .infinity : nil, alignment: frameAlignmentFor(inheritedAlignment))
                        }
                    } else {
                        VStack(alignment: alignmentFor(inheritedAlignment), spacing: 4) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { _, lineNodes in
                                let rawLine = HTMLDocumentParser.serializeInlineFlow(lineNodes)
                                let parsedLine = MarkdownParser.parseInlines(rawLine, lineNumber: 1, syntax: syntax)
                                if parsedLine.isEmpty {
                                    Color.clear.frame(height: max(6, fontSize * 0.5))
                                } else {
                                    InlineRichTextView(
                                        inlines: parsedLine,
                                        palette: palette,
                                        baseFont: .system(size: fontSize),
                                        styleSheet: styleSheet,
                                        onOpenWikilink: onOpenWikilink,
                                        onJumpToFootnote: onJumpToFootnote,
                                        onJumpToAnchor: onJumpToAnchor
                                    )
                                    .multilineTextAlignment(textAlignmentFor(inheritedAlignment))
                                    .frame(maxWidth: inheritedAlignment != nil ? .infinity : nil, alignment: frameAlignmentFor(inheritedAlignment))
                                }
                            }
                        }
                    }
                case .element(let el):
                    HTMLElementBlockView(
                        element: el,
                        styleSheet: styleSheet,
                        palette: palette,
                        fontSize: fontSize,
                        vaultRootURL: vaultRootURL,
                        currentNoteRelativePath: currentNoteRelativePath,
                        allVaultFilePaths: allVaultFilePaths,
                        syntax: syntax,
                        inheritedAlignment: inheritedAlignment,
                        onOpenWikilink: onOpenWikilink,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                }
            }
        }
    }

    private enum FlowRun {
        case inlineRun([HTMLNode])
        case element(HTMLTagNode)
    }

    private func groupNodesForFlow(_ list: [HTMLNode]) -> [FlowRun] {
        var runs: [FlowRun] = []
        var buffer: [HTMLNode] = []

        func flushBuffer() {
            let trimmedPlain = buffer.map(\.plainText).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            let hasVisualVoid = buffer.contains { node in
                if case .element(let el) = node {
                    return el.tag == "img" || el.tag == "input" || el.tag == "progress" || el.tag == "meter" || el.tag == "button" || el.tag == "br"
                }
                return false
            }
            if !trimmedPlain.isEmpty || hasVisualVoid {
                runs.append(.inlineRun(buffer))
            }
            buffer.removeAll(keepingCapacity: true)
        }

        for node in list {
            switch node {
            case .comment:
                continue
            case .text:
                buffer.append(node)
            case .element(let el):
                if HTMLTagCatalog.invisibleTags.contains(el.tag) {
                    continue
                }
                if HTMLTagCatalog.blockLevelTags.contains(el.tag) && !isFlowInlineCandidate(el) {
                    flushBuffer()
                    runs.append(.element(el))
                } else {
                    buffer.append(node)
                }
            }
        }
        flushBuffer()
        return runs
    }

    private func isFlowInlineCandidate(_ el: HTMLTagNode) -> Bool {
        if el.tag == "img" || el.tag == "input" || el.tag == "button" || el.tag == "progress" || el.tag == "meter" {
            // Standalone large <img> without text siblings renders better as media view; inside prose keeps inline.
            return false
        }
        return HTMLTagCatalog.inlineTagNames.contains(el.tag)
    }

    private func splitInlineNodesByLineBreak(_ list: [HTMLNode]) -> [[HTMLNode]] {
        var lines: [[HTMLNode]] = []
        var current: [HTMLNode] = []
        for node in list {
            if case .element(let el) = node, el.tag == "br" {
                lines.append(current)
                current = []
            } else {
                current.append(node)
            }
        }
        lines.append(current)
        return lines
    }

    private func alignmentFor(_ align: HTMLTextAlignment?) -> HorizontalAlignment {
        switch align {
        case .center: return .center
        case .trailing: return .trailing
        default: return .leading
        }
    }

    private func textAlignmentFor(_ align: HTMLTextAlignment?) -> TextAlignment {
        switch align {
        case .center: return .center
        case .trailing: return .trailing
        default: return .leading
        }
    }

    private func frameAlignmentFor(_ align: HTMLTextAlignment?) -> Alignment {
        switch align {
        case .center: return .center
        case .trailing: return .trailing
        default: return .leading
        }
    }
}

private struct HTMLElementBlockView: View {
    let element: HTMLTagNode
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    let currentNoteRelativePath: String?
    let allVaultFilePaths: [String]
    let syntax: SyntaxExtensionSettings
    let inheritedAlignment: HTMLTextAlignment?
    let onOpenWikilink: (WikilinkReference) -> Void
    let onJumpToFootnote: ((String) -> Void)?
    let onJumpToAnchor: ((String) -> Void)?

    var body: some View {
        let style = styleSheet.resolvedStyle(for: element)
        if style.isHidden || HTMLTagCatalog.invisibleTags.contains(element.tag) {
            EmptyView()
        } else {
            renderElement(style: style)
                .modifier(HTMLStyledBoxModifier(style: style, palette: palette))
        }
    }

    @ViewBuilder
    private func renderElement(style: HTMLInlineStyle) -> some View {
        let effectiveAlign = style.textAlign ?? inheritedAlignment
        switch element.tag {
        case "html", "body", "noscript", "main", "section", "article", "header", "footer", "search":
            HTMLNodeListView(
                nodes: element.children,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                inheritedAlignment: effectiveAlign,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case "div", "p":
            HTMLNodeListView(
                nodes: element.children,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: style.fontSizePt ?? fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                inheritedAlignment: effectiveAlign,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case "center":
            HTMLNodeListView(
                nodes: element.children,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                inheritedAlignment: .center,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )
            .frame(maxWidth: .infinity, alignment: .center)

        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(String(element.tag.dropFirst())) ?? 2
            let hFont = headingFont(level: level, customPt: style.fontSizePt)
            let parsed = MarkdownParser.parseInlines(innerRawHTML(element), lineNumber: 1, syntax: syntax)
            InlineRichTextView(
                inlines: parsed,
                palette: palette,
                baseFont: hFont,
                styleSheet: styleSheet,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )
            .padding(.top, level <= 2 ? 6 : 3)

        case "hr":
            Rectangle()
                .fill(HTMLColorResolver.color(from: element.attribute("color")) ?? palette.border)
                .frame(height: max(1, HTMLInlineStyle.parseCSSLength(element.attribute("size") ?? "") ?? 1))
                .padding(.vertical, 6)

        case "aside":
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(palette.accent.opacity(0.65))
                    .frame(width: 3)
                HTMLNodeListView(
                    nodes: element.children,
                    styleSheet: styleSheet,
                    palette: palette,
                    fontSize: fontSize,
                    vaultRootURL: vaultRootURL,
                    currentNoteRelativePath: currentNoteRelativePath,
                    allVaultFilePaths: allVaultFilePaths,
                    syntax: syntax,
                    inheritedAlignment: effectiveAlign,
                    onOpenWikilink: onOpenWikilink,
                    onJumpToFootnote: onJumpToFootnote,
                    onJumpToAnchor: onJumpToAnchor
                )
                .padding(10)
                Spacer(minLength: 0)
            }
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))

        case "address":
            HTMLNodeListView(
                nodes: element.children,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                inheritedAlignment: effectiveAlign,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )
            .italic()
            .foregroundStyle(palette.secondaryText)

        case "nav":
            HTMLNavBarView(
                element: element,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                syntax: syntax,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case "blockquote":
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(palette.accent.opacity(0.6))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 6) {
                    HTMLNodeListView(
                        nodes: element.children,
                        styleSheet: styleSheet,
                        palette: palette,
                        fontSize: fontSize,
                        vaultRootURL: vaultRootURL,
                        currentNoteRelativePath: currentNoteRelativePath,
                        allVaultFilePaths: allVaultFilePaths,
                        syntax: syntax,
                        inheritedAlignment: effectiveAlign,
                        onOpenWikilink: onOpenWikilink,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                    if let cite = element.attribute("cite"), !cite.isEmpty {
                        Text(verbatim: "— \(cite)")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .padding(.leading, 12)
            }
            .padding(.vertical, 2)

        case "pre", "xmp", "listing", "plaintext":
            let codeText = extractPreText(from: element)
            HTMLPreCodeCard(text: codeText, palette: palette, fontSize: fontSize)

        case "ul", "ol", "menu", "dir", "li":
            HTMLListView(
                element: element,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case "dl", "dt", "dd":
            HTMLDefinitionListView(
                element: element,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case "figure", "figcaption":
            if element.tag == "figcaption" {
                let parsed = MarkdownParser.parseInlines(innerRawHTML(element), lineNumber: 1, syntax: syntax)
                InlineRichTextView(
                    inlines: parsed,
                    palette: palette,
                    baseFont: .caption,
                    styleSheet: styleSheet,
                    onOpenWikilink: onOpenWikilink,
                    onJumpToFootnote: onJumpToFootnote,
                    onJumpToAnchor: onJumpToAnchor
                )
                .foregroundStyle(palette.secondaryText)
                .frame(maxWidth: .infinity, alignment: .center)
            } else {
                VStack(alignment: .center, spacing: 6) {
                    HTMLNodeListView(
                        nodes: element.children,
                        styleSheet: styleSheet,
                        palette: palette,
                        fontSize: fontSize,
                        vaultRootURL: vaultRootURL,
                        currentNoteRelativePath: currentNoteRelativePath,
                        allVaultFilePaths: allVaultFilePaths,
                        syntax: syntax,
                        inheritedAlignment: .center,
                        onOpenWikilink: onOpenWikilink,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                }
                .padding(8)
                .background(palette.cardBackground.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            }

        case "details":
            let summaryElement = element.descendants(named: "summary").first
            let summaryRaw = summaryElement.map { innerRawHTML($0) }.flatMap { $0.isEmpty ? nil : $0 } ?? "Details"
            let summaryInlines = MarkdownParser.parseInlines(summaryRaw, lineNumber: 1, syntax: syntax)
            let nonSummaryChildren = element.children.filter { node in
                if case .element(let childEl) = node, childEl.tag == "summary" {
                    return false
                }
                return true
            }
            HTMLNestedDetailsView(
                summaryInlines: summaryInlines.isEmpty ? [.text("Details")] : summaryInlines,
                initialOpen: element.attribute("open") != nil,
                nodes: nonSummaryChildren,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case "table":
            NativeHTMLTableView(
                tableNode: element,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                syntax: syntax,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case "form", "fieldset", "label", "input", "button", "select", "datalist", "textarea", "output", "progress", "meter", "dialog", "isindex":
            NativeHTMLFormControlsView(
                element: element,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                syntax: syntax,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case "img", "picture", "video", "audio", "iframe", "embed", "object", "applet", "canvas", "svg", "math", "map":
            NativeHTMLMediaView(
                element: element,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                onJumpToAnchor: onJumpToAnchor
            )

        case "marquee":
            let marqueeInlines = MarkdownParser.parseInlines(innerRawHTML(element), lineNumber: 1, syntax: syntax)
            HTMLMarqueeView(
                inlines: marqueeInlines,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        case "multicol":
            let cols = max(2, min(4, Int(element.attribute("cols") ?? "2") ?? 2))
            let gutter = min(max(HTMLInlineStyle.parseCSSLength(element.attribute("gutter") ?? "") ?? 12, 4), 48)
            let meaningful = element.children.filter { node in
                switch node {
                case .comment:
                    return false
                case .text(let s):
                    return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                case .element(let el):
                    return !HTMLTagCatalog.invisibleTags.contains(el.tag)
                }
            }
            let effectiveCols = max(1, min(cols, max(1, meaningful.count)))
            let perCol = max(1, Int(ceil(Double(meaningful.count) / Double(effectiveCols))))
            let columnBuckets: [[HTMLNode]] = stride(from: 0, to: meaningful.count, by: perCol).map { startIdx in
                let endIdx = min(startIdx + perCol, meaningful.count)
                return Array(meaningful[startIdx..<endIdx])
            }
            HStack(alignment: .top, spacing: gutter) {
                ForEach(Array(columnBuckets.enumerated()), id: \.offset) { _, bucket in
                    HTMLNodeListView(
                        nodes: bucket,
                        styleSheet: styleSheet,
                        palette: palette,
                        fontSize: fontSize,
                        vaultRootURL: vaultRootURL,
                        currentNoteRelativePath: currentNoteRelativePath,
                        allVaultFilePaths: allVaultFilePaths,
                        syntax: syntax,
                        inheritedAlignment: effectiveAlign,
                        onOpenWikilink: onOpenWikilink,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(10)
            .background(palette.cardBackground.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHint("Columns: \(cols)")

        case "spacer":
            let w = HTMLInlineStyle.parseCSSLength(element.attribute("width") ?? "")
                ?? HTMLInlineStyle.parseCSSLength(element.attribute("size") ?? "")
                ?? 16
            let h = HTMLInlineStyle.parseCSSLength(element.attribute("height") ?? "")
                ?? HTMLInlineStyle.parseCSSLength(element.attribute("size") ?? "")
                ?? 16
            Color.clear.frame(width: min(max(w, 4), 240), height: min(max(h, 4), 240))

        case "frameset", "noframes", "frame":
            HTMLFramesetView(
                element: element,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                syntax: syntax,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )

        default:
            HTMLNodeListView(
                nodes: element.children,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                inheritedAlignment: effectiveAlign,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )
        }
    }

    private func headingFont(level: Int, customPt: Double?) -> Font {
        if let customPt {
            return .system(size: customPt, weight: .bold)
        }
        let scale: Double
        switch level {
        case 1: scale = 1.85
        case 2: scale = 1.5
        case 3: scale = 1.25
        case 4: scale = 1.1
        default: scale = 1.0
        }
        return .system(size: fontSize * scale, weight: .bold)
    }

    private func innerRawHTML(_ el: HTMLTagNode) -> String {
        HTMLDocumentParser.serializeInlineFlow(el.children)
    }

    private func extractPreText(from el: HTMLTagNode) -> String {
        if el.children.count == 1, case .element(let inner) = el.children[0], inner.tag == "code" {
            return inner.plainText
        }
        return el.plainText
    }
}

// MARK: - Supporting Section & List Views

private struct HTMLPreCodeCard: View {
    let text: String
    let palette: TextraThemePalette
    let fontSize: Double

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: "HTML / PRE")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
                Button {
                    TextraPasteboard.copyString(text)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        copied = false
                    }
                } label: {
                    Label(copied ? L10n.tr("reading.copied") : L10n.tr("reading.copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(palette.border.opacity(0.45))

            ScrollView(.horizontal, showsIndicators: true) {
                Text(verbatim: text)
                    .font(.system(size: max(12, fontSize - 1.5), design: .monospaced))
                    .fontDesign(.monospaced)
                    .foregroundStyle(palette.primaryText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(12)
            }
        }
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
    }
}

private struct HTMLNavBarView: View {
    let element: HTMLTagNode
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let syntax: SyntaxExtensionSettings
    let onOpenWikilink: (WikilinkReference) -> Void
    let onJumpToFootnote: ((String) -> Void)?
    let onJumpToAnchor: ((String) -> Void)?

    @Environment(\.openURL) private var openURL

    var body: some View {
        let links = element.descendants(named: "a")
        if !links.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                        let innerRaw = HTMLDocumentParser.serializeInlineFlow(link.children)
                        let href = link.attribute("href") ?? ""
                        let parsed = MarkdownParser.parseInlines(innerRaw.isEmpty ? href : innerRaw, lineNumber: 1, syntax: syntax)
                        Button {
                            if href.hasPrefix("#") {
                                onJumpToAnchor?(String(href.dropFirst()))
                            } else if let url = URL(string: href) {
                                openURL(url)
                            }
                        } label: {
                            InlineRichTextView(
                                inlines: parsed,
                                palette: palette,
                                baseFont: .system(size: max(12, fontSize - 1), weight: .medium),
                                styleSheet: styleSheet,
                                foregroundColorOverride: palette.accent,
                                singleLine: true,
                                onOpenWikilink: onOpenWikilink,
                                onJumpToFootnote: onJumpToFootnote,
                                onJumpToAnchor: onJumpToAnchor
                            )
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.accent.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(8)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct HTMLListView: View {
    let element: HTMLTagNode
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    let currentNoteRelativePath: String?
    let allVaultFilePaths: [String]
    let syntax: SyntaxExtensionSettings
    let onOpenWikilink: (WikilinkReference) -> Void
    let onJumpToFootnote: ((String) -> Void)?
    let onJumpToAnchor: ((String) -> Void)?

    var body: some View {
        let isOrdered = element.tag == "ol"
        let start = Int(element.attribute("start") ?? "1") ?? 1
        let listType = element.attribute("type") ?? "1"
        let items: [HTMLTagNode] = {
            if element.tag == "li" { return [element] }
            return element.children.compactMap { node in
                if case .element(let el) = node, el.tag == "li" { return el }
                return nil
            }
        }()

        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: marker(ordered: isOrdered, index: start + idx, type: listType))
                        .font(.system(size: fontSize, weight: isOrdered ? .medium : .bold))
                        .foregroundStyle(isOrdered ? palette.secondaryText : palette.accent)
                        .monospacedDigit()

                    HTMLNodeListView(
                        nodes: item.children,
                        styleSheet: styleSheet,
                        palette: palette,
                        fontSize: fontSize,
                        vaultRootURL: vaultRootURL,
                        currentNoteRelativePath: currentNoteRelativePath,
                        allVaultFilePaths: allVaultFilePaths,
                        syntax: syntax,
                        inheritedAlignment: nil,
                        onOpenWikilink: onOpenWikilink,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                }
            }
        }
        .padding(.leading, 10)
    }

    private func marker(ordered: Bool, index: Int, type: String) -> String {
        guard ordered else { return "•" }
        switch type {
        case "a":
            let offset = max(0, (index - 1) % 26)
            return "\(UnicodeScalar(97 + offset)!)."
        case "A":
            let offset = max(0, (index - 1) % 26)
            return "\(UnicodeScalar(65 + offset)!)."
        case "i":
            return "\(romanNumeral(index).lowercased())."
        case "I":
            return "\(romanNumeral(index))."
        default:
            return "\(index)."
        }
    }

    private func romanNumeral(_ number: Int) -> String {
        guard number > 0 && number < 4000 else { return "\(number)" }
        let table: [(Int, String)] = [
            (1000, "M"), (900, "CM"), (500, "D"), (400, "CD"),
            (100, "C"), (90, "XC"), (50, "L"), (40, "XL"),
            (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")
        ]
        var remaining = number
        var out = ""
        for (value, symbol) in table {
            while remaining >= value {
                out += symbol
                remaining -= value
            }
        }
        return out
    }
}

private struct HTMLDefinitionListView: View {
    let element: HTMLTagNode
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    let currentNoteRelativePath: String?
    let allVaultFilePaths: [String]
    let syntax: SyntaxExtensionSettings
    let onOpenWikilink: (WikilinkReference) -> Void
    let onJumpToFootnote: ((String) -> Void)?
    let onJumpToAnchor: ((String) -> Void)?

    var body: some View {
        let entries: [HTMLTagNode] = {
            if element.tag == "dt" || element.tag == "dd" { return [element] }
            return element.children.compactMap { node in
                if case .element(let el) = node, el.tag == "dt" || el.tag == "dd" || el.tag == "div" {
                    return el
                }
                return nil
            }
        }()

        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                if entry.tag == "dt" {
                    let rawDT = HTMLDocumentParser.serializeInlineFlow(entry.children)
                    let parsedDT = MarkdownParser.parseInlines(rawDT, lineNumber: 1, syntax: syntax)
                    InlineRichTextView(
                        inlines: parsedDT,
                        palette: palette,
                        baseFont: .system(size: fontSize, weight: .bold),
                        styleSheet: styleSheet,
                        onOpenWikilink: onOpenWikilink,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                    .padding(.top, 4)
                } else {
                    HTMLNodeListView(
                        nodes: entry.children,
                        styleSheet: styleSheet,
                        palette: palette,
                        fontSize: fontSize,
                        vaultRootURL: vaultRootURL,
                        currentNoteRelativePath: currentNoteRelativePath,
                        allVaultFilePaths: allVaultFilePaths,
                        syntax: syntax,
                        inheritedAlignment: nil,
                        onOpenWikilink: onOpenWikilink,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                    .padding(.leading, 18)
                }
            }
        }
    }
}

private struct HTMLNestedDetailsView: View {
    let summaryInlines: [MarkdownInline]
    let initialOpen: Bool
    let nodes: [HTMLNode]
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let vaultRootURL: URL?
    let currentNoteRelativePath: String?
    let allVaultFilePaths: [String]
    let syntax: SyntaxExtensionSettings
    let onOpenWikilink: (WikilinkReference) -> Void
    let onJumpToFootnote: ((String) -> Void)?
    let onJumpToAnchor: ((String) -> Void)?

    @State private var isExpanded: Bool = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            HTMLNodeListView(
                nodes: nodes,
                styleSheet: styleSheet,
                palette: palette,
                fontSize: fontSize,
                vaultRootURL: vaultRootURL,
                currentNoteRelativePath: currentNoteRelativePath,
                allVaultFilePaths: allVaultFilePaths,
                syntax: syntax,
                inheritedAlignment: nil,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )
            .padding(.top, 6)
        } label: {
            InlineRichTextView(
                inlines: summaryInlines,
                palette: palette,
                baseFont: .system(size: fontSize, weight: .semibold),
                styleSheet: styleSheet,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )
        }
        .padding(10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
        .onAppear { isExpanded = initialOpen }
    }
}

private struct HTMLMarqueeView: View {
    let inlines: [MarkdownInline]
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let onOpenWikilink: (WikilinkReference) -> Void
    let onJumpToFootnote: ((String) -> Void)?
    let onJumpToAnchor: ((String) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            InlineRichTextView(
                inlines: inlines,
                palette: palette,
                baseFont: .system(size: fontSize, weight: .medium),
                styleSheet: styleSheet,
                foregroundColorOverride: palette.accent,
                singleLine: true,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onJumpToAnchor: onJumpToAnchor
            )
            .offset(x: reduceMotion ? 0 : phase)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .textraHorizontalEdgeFade(fadeWidth: 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .clipped()
        .onAppear {
            guard !reduceMotion else { return }
            phase = 60
            withAnimation(.linear(duration: 6.0).repeatForever(autoreverses: true)) {
                phase = -60
            }
        }
    }
}

private struct HTMLFramesetView: View {
    let element: HTMLTagNode
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let syntax: SyntaxExtensionSettings
    let onOpenWikilink: (WikilinkReference) -> Void
    let onJumpToFootnote: ((String) -> Void)?
    let onJumpToAnchor: ((String) -> Void)?
    @Environment(\.openURL) private var openURL

    var body: some View {
        let frames = element.tag == "frame" ? [element] : element.descendants(named: "frame")
        let noframes = element.descendants(named: "noframes")
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(frames.enumerated()), id: \.offset) { _, frame in
                let src = frame.attribute("src") ?? ""
                let name = frame.attribute("name") ?? src
                HStack(spacing: 8) {
                    Image(systemName: "macwindow")
                        .foregroundStyle(palette.accent)
                    Text(verbatim: name.isEmpty ? "<frame>" : name)
                        .font(.system(size: fontSize - 1, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    if let url = URL(string: src), !src.isEmpty {
                        Button {
                            openURL(url)
                        } label: {
                            Image(systemName: "arrow.up.right.square")
                                .foregroundStyle(palette.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
            }
            ForEach(Array(noframes.enumerated()), id: \.offset) { _, nf in
                let raw = HTMLDocumentParser.serializeInlineFlow(nf.children)
                if !raw.isEmpty {
                    let parsed = MarkdownParser.parseInlines(raw, lineNumber: 1, syntax: syntax)
                    InlineRichTextView(
                        inlines: parsed,
                        palette: palette,
                        baseFont: .caption,
                        styleSheet: styleSheet,
                        foregroundColorOverride: palette.secondaryText,
                        onOpenWikilink: onOpenWikilink,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                }
            }
        }
    }
}

// MARK: - Dedicated Native Table Renderer (colspan & rowspan)

private struct HTMLTableCellSpec: Identifiable {
    var id: String { "\(row)-\(col)-\(rowSpan)-\(colSpan)" }
    let row: Int
    let col: Int
    let rowSpan: Int
    let colSpan: Int
    let isHeader: Bool
    let node: HTMLTagNode
    let style: HTMLInlineStyle
    let sectionKind: SectionKind

    enum SectionKind {
        case head, body, foot
    }
}

private nonisolated struct HTMLTableCellLayoutKey: LayoutValueKey {
    static let defaultValue: (row: Int, col: Int, rowSpan: Int, colSpan: Int) = (0, 0, 1, 1)
}

private struct HTMLTableGridLayout: Layout {
    let rowCount: Int
    let colCount: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let metrics = computeMetrics(subviews: subviews)
        return CGSize(width: metrics.totalWidth, height: metrics.totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let metrics = computeMetrics(subviews: subviews)
        for subview in subviews {
            let info = subview[HTMLTableCellLayoutKey.self]
            let rEnd = min(info.row + info.rowSpan, rowCount)
            let cEnd = min(info.col + info.colSpan, colCount)
            guard info.row < rowCount, info.col < colCount else { continue }

            let x = bounds.minX + metrics.colOffsets[info.col]
            let y = bounds.minY + metrics.rowOffsets[info.row]
            let w = metrics.colOffsets[cEnd] - metrics.colOffsets[info.col]
            let h = metrics.rowOffsets[rEnd] - metrics.rowOffsets[info.row]
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: w, height: h)
            )
        }
    }

    private struct TableMetrics {
        let colOffsets: [CGFloat]
        let rowOffsets: [CGFloat]
        var totalWidth: CGFloat { colOffsets.last ?? 0 }
        var totalHeight: CGFloat { rowOffsets.last ?? 0 }
    }

    private func computeMetrics(subviews: Subviews) -> TableMetrics {
        guard rowCount > 0, colCount > 0 else {
            return TableMetrics(colOffsets: [0], rowOffsets: [0])
        }
        var colWidths = Array(repeating: CGFloat(72), count: colCount)
        var rowHeights = Array(repeating: CGFloat(34), count: rowCount)

        // First pass: single-column cells establish baseline column widths from ideal content size
        for subview in subviews {
            let info = subview[HTMLTableCellLayoutKey.self]
            guard info.row < rowCount, info.col < colCount else { continue }
            let measured = subview.sizeThatFits(.unspecified)
            let w = measured.width.isFinite ? measured.width : 80
            if info.colSpan == 1 {
                colWidths[info.col] = max(colWidths[info.col], min(max(w, 64), 260))
            }
        }
        // Second pass: ensure spanned columns fit wide colspan headers/cells
        for subview in subviews {
            let info = subview[HTMLTableCellLayoutKey.self]
            guard info.colSpan > 1, info.col < colCount else { continue }
            let cEnd = min(info.col + info.colSpan, colCount)
            let spanSum = colWidths[info.col..<cEnd].reduce(0, +)
            let measured = subview.sizeThatFits(.unspecified)
            let mw = measured.width.isFinite ? measured.width : spanSum
            let cappedW = min(mw, 460)
            if cappedW > spanSum {
                let extra = (cappedW - spanSum) / CGFloat(cEnd - info.col)
                for c in info.col..<cEnd {
                    colWidths[c] += extra
                }
            }
        }
        // Measure row heights using exact computed column widths
        for subview in subviews {
            let info = subview[HTMLTableCellLayoutKey.self]
            guard info.row < rowCount, info.col < colCount else { continue }
            let cEnd = min(info.col + info.colSpan, colCount)
            let cellWidth = max(48, colWidths[info.col..<cEnd].reduce(0, +))
            let measured = subview.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil))
            let mh = measured.height.isFinite ? measured.height : 36
            if info.rowSpan == 1 {
                rowHeights[info.row] = max(rowHeights[info.row], max(mh, 34))
            } else {
                let rEnd = min(info.row + info.rowSpan, rowCount)
                let currentSpanH = rowHeights[info.row..<rEnd].reduce(0, +)
                if mh > currentSpanH {
                    let extra = (mh - currentSpanH) / CGFloat(rEnd - info.row)
                    for r in info.row..<rEnd {
                        rowHeights[r] += extra
                    }
                }
            }
        }

        var colOffsets: [CGFloat] = [0]
        for w in colWidths { colOffsets.append((colOffsets.last ?? 0) + w) }
        var rowOffsets: [CGFloat] = [0]
        for h in rowHeights { rowOffsets.append((rowOffsets.last ?? 0) + h) }
        return TableMetrics(colOffsets: colOffsets, rowOffsets: rowOffsets)
    }
}

public struct NativeHTMLTableView: View {
    let tableNode: HTMLTagNode
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let syntax: SyntaxExtensionSettings
    let onOpenWikilink: (WikilinkReference) -> Void
    var onJumpToFootnote: ((String) -> Void)? = nil
    var onJumpToAnchor: ((String) -> Void)? = nil

    public var body: some View {
        let parsed = buildTableModel()
        VStack(alignment: .leading, spacing: 6) {
            if let captionRaw = parsed.captionRawHTML, !captionRaw.isEmpty {
                let captionInlines = MarkdownParser.parseInlines(captionRaw, lineNumber: 1, syntax: syntax)
                InlineRichTextView(
                    inlines: captionInlines,
                    palette: palette,
                    baseFont: .caption.weight(.semibold),
                    styleSheet: styleSheet,
                    foregroundColorOverride: palette.secondaryText,
                    onOpenWikilink: onOpenWikilink,
                    onJumpToFootnote: onJumpToFootnote,
                    onJumpToAnchor: onJumpToAnchor
                )
                .frame(maxWidth: .infinity, alignment: .center)
            }

            if parsed.rowCount > 0 && parsed.colCount > 0 {
                ScrollView(.horizontal, showsIndicators: true) {
                    HTMLTableGridLayout(rowCount: parsed.rowCount, colCount: parsed.colCount) {
                        ForEach(parsed.cells) { cell in
                            cellView(cell)
                                .layoutValue(
                                    key: HTMLTableCellLayoutKey.self,
                                    value: (cell.row, cell.col, cell.rowSpan, cell.colSpan)
                                )
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(palette.border, lineWidth: 1)
                    )
                }
                .textraScrollableEdgeFade(fadeWidth: 24)
            }
        }
    }

    @ViewBuilder
    private func cellView(_ cell: HTMLTableCellSpec) -> some View {
        let align: Alignment = {
            switch cell.style.textAlign {
            case .center: return .center
            case .trailing: return .trailing
            default: return .leading
            }
        }()
        let bg: Color = {
            if let explicit = HTMLColorResolver.color(from: cell.style.backgroundColor) {
                return explicit
            }
            if cell.isHeader || cell.sectionKind == .head {
                return palette.cardBackground
            }
            if cell.sectionKind == .foot {
                return palette.cardBackground.opacity(0.65)
            }
            return cell.row.isMultiple(of: 2) ? Color.clear : palette.cardBackground.opacity(0.35)
        }()
        let rawInner = HTMLDocumentParser.serializeInlineFlow(cell.node.children)
        let inlines = MarkdownParser.parseInlines(rawInner, lineNumber: 1, syntax: syntax)

        InlineRichTextView(
            inlines: inlines,
            palette: palette,
            baseFont: .system(size: max(12, fontSize - 1), weight: cell.isHeader ? .semibold : .regular),
            styleSheet: styleSheet,
            onOpenWikilink: onOpenWikilink,
            onJumpToFootnote: onJumpToFootnote,
            onJumpToAnchor: onJumpToAnchor
        )
        .foregroundStyle(HTMLColorResolver.color(from: cell.style.textColor) ?? palette.primaryText)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: align)
        .background(bg, in: Rectangle())
        .overlay(Rectangle().stroke(palette.border.opacity(0.65), lineWidth: 0.5))
    }

    private struct TableModel {
        let captionRawHTML: String?
        let rowCount: Int
        let colCount: Int
        let cells: [HTMLTableCellSpec]
    }

    private func buildTableModel() -> TableModel {
        let captionRawHTML = tableNode.children.compactMap { node -> String? in
            if case .element(let el) = node, el.tag == "caption" {
                let raw = HTMLDocumentParser.serializeInlineFlow(el.children)
                return raw.isEmpty ? nil : raw
            }
            return nil
        }.first

        var rawRows: [(tr: HTMLTagNode, section: HTMLTableCellSpec.SectionKind)] = []
        func collectRows(in container: HTMLTagNode, section: HTMLTableCellSpec.SectionKind) {
            for child in container.children {
                guard case .element(let el) = child else { continue }
                switch el.tag {
                case "thead": collectRows(in: el, section: .head)
                case "tbody": collectRows(in: el, section: .body)
                case "tfoot": collectRows(in: el, section: .foot)
                case "tr": rawRows.append((el, section))
                default: break
                }
            }
        }
        collectRows(in: tableNode, section: .body)

        // Extract optional <colgroup>/<col> align or bgcolor hints
        var colStyles: [HTMLInlineStyle] = []
        for child in tableNode.children {
            if case .element(let el) = child {
                if el.tag == "col" {
                    let span = max(1, Int(el.attribute("span") ?? "1") ?? 1)
                    let st = styleSheet.resolvedStyle(for: el)
                    for _ in 0..<span { colStyles.append(st) }
                } else if el.tag == "colgroup" {
                    let groupStyle = styleSheet.resolvedStyle(for: el)
                    let cols = el.children.compactMap { c -> HTMLTagNode? in
                        if case .element(let cel) = c, cel.tag == "col" { return cel }
                        return nil
                    }
                    if cols.isEmpty {
                        let span = max(1, Int(el.attribute("span") ?? "1") ?? 1)
                        for _ in 0..<span { colStyles.append(groupStyle) }
                    } else {
                        for colEl in cols {
                            var combined = groupStyle
                            combined.merge(from: styleSheet.resolvedStyle(for: colEl))
                            let span = max(1, Int(colEl.attribute("span") ?? "1") ?? 1)
                            for _ in 0..<span { colStyles.append(combined) }
                        }
                    }
                }
            }
        }

        // Compute placements with occupancy grid so colspan + rowspan overlap cleanly
        var occupied = Set<String>()
        var cells: [HTMLTableCellSpec] = []
        var maxCols = 0

        for (rIdx, rowEntry) in rawRows.enumerated() {
            var cIdx = 0
            let cellNodes = rowEntry.tr.children.compactMap { node -> HTMLTagNode? in
                if case .element(let el) = node, el.tag == "th" || el.tag == "td" { return el }
                return nil
            }
            for cellEl in cellNodes {
                while occupied.contains("\(rIdx):\(cIdx)") {
                    cIdx += 1
                }
                let colSpan = max(1, min(16, Int(cellEl.attribute("colspan") ?? "1") ?? 1))
                let rowSpan = max(1, min(16, Int(cellEl.attribute("rowspan") ?? "1") ?? 1))
                for dr in 0..<rowSpan {
                    for dc in 0..<colSpan {
                        occupied.insert("\(rIdx + dr):\(cIdx + dc)")
                    }
                }
                var mergedStyle = cIdx < colStyles.count ? colStyles[cIdx] : HTMLInlineStyle()
                mergedStyle.merge(from: styleSheet.resolvedStyle(for: rowEntry.tr))
                mergedStyle.merge(from: styleSheet.resolvedStyle(for: cellEl))
                cells.append(HTMLTableCellSpec(
                    row: rIdx,
                    col: cIdx,
                    rowSpan: rowSpan,
                    colSpan: colSpan,
                    isHeader: cellEl.tag == "th" || rowEntry.section == .head,
                    node: cellEl,
                    style: mergedStyle,
                    sectionKind: rowEntry.section
                ))
                cIdx += colSpan
                maxCols = max(maxCols, cIdx)
            }
        }

        return TableModel(captionRawHTML: captionRawHTML, rowCount: rawRows.count, colCount: maxCols, cells: cells)
    }
}

// MARK: - Dedicated Native Forms & Interactive Controls

public struct NativeHTMLFormControlsView: View {
    let element: HTMLTagNode
    let styleSheet: HTMLStyleSheet
    let palette: TextraThemePalette
    let fontSize: Double
    let syntax: SyntaxExtensionSettings
    let onOpenWikilink: (WikilinkReference) -> Void
    var onJumpToFootnote: ((String) -> Void)? = nil
    var onJumpToAnchor: ((String) -> Void)? = nil

    @State private var textValues: [String: String] = [:]
    @State private var boolValues: [String: Bool] = [:]
    @State private var radioValues: [String: String] = [:]
    @State private var sliderValues: [String: Double] = [:]
    @State private var pickerValues: [String: String] = [:]
    @State private var dateValues: [String: Date] = [:]
    @State private var colorValues: [String: Color] = [:]
    @State private var dialogOpenStates: [String: Bool] = [:]
    @State private var statusBanner: String? = nil

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            renderFormNode(element, keyPrefix: "root")
            if let statusBanner, !statusBanner.isEmpty {
                Text(verbatim: statusBanner)
                    .font(.caption)
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func renderFormNode(_ el: HTMLTagNode, keyPrefix: String) -> AnyView {
        switch el.tag {
        case "form":
            return AnyView(
                VStack(alignment: .leading, spacing: 10) {
                    renderChildren(el.children, keyPrefix: "\(keyPrefix)-form")
                }
                .padding(12)
                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
            )

        case "fieldset":
            let legendElement = el.descendants(named: "legend").first
            let legendRaw = legendElement.map { HTMLDocumentParser.serializeInlineFlow($0.children) }
            let bodyNodes = el.children.filter { node in
                if case .element(let c) = node, c.tag == "legend" { return false }
                return true
            }
            return AnyView(
                VStack(alignment: .leading, spacing: 8) {
                    if let legendRaw, !legendRaw.isEmpty {
                        let parsedLegend = MarkdownParser.parseInlines(legendRaw, lineNumber: 1, syntax: syntax)
                        InlineRichTextView(
                            inlines: parsedLegend,
                            palette: palette,
                            baseFont: .caption.weight(.bold),
                            styleSheet: styleSheet,
                            foregroundColorOverride: palette.secondaryText,
                            onOpenWikilink: onOpenWikilink,
                            onJumpToFootnote: onJumpToFootnote,
                            onJumpToAnchor: onJumpToAnchor
                        )
                        .textCase(.uppercase)
                    }
                    renderChildren(bodyNodes, keyPrefix: "\(keyPrefix)-fs")
                }
                .padding(10)
                .background(palette.windowBackground.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border.opacity(0.8), lineWidth: 1))
            )

        case "label":
            return AnyView(
                HStack(spacing: 8) {
                    renderChildren(el.children, keyPrefix: "\(keyPrefix)-lbl")
                }
            )

        case "input":
            return AnyView(renderInput(el, key: keyPrefix))

        case "textarea":
            let fieldKey = el.attribute("name") ?? el.attribute("id") ?? keyPrefix
            let initial = el.plainText
            let binding = Binding<String>(
                get: { textValues[fieldKey] ?? initial },
                set: { textValues[fieldKey] = $0 }
            )
            return AnyView(
                TextEditor(text: binding)
                    .font(.system(size: max(13, fontSize - 1)))
                    .frame(minHeight: 72, maxHeight: 160)
                    .padding(6)
                    .background(palette.windowBackground, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
                    .disabled(el.attribute("disabled") != nil)
            )

        case "select":
            return AnyView(renderSelect(el, key: el.attribute("name") ?? el.attribute("id") ?? keyPrefix))

        case "button":
            let title = el.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawLabel = HTMLDocumentParser.serializeInlineFlow(el.children)
            let labelInlines = MarkdownParser.parseInlines(rawLabel.isEmpty ? "Button" : rawLabel, lineNumber: 1, syntax: syntax)
            let btnType = (el.attribute("type") ?? "button").lowercased()
            return AnyView(
                Button {
                    if btnType == "reset" {
                        textValues.removeAll()
                        boolValues.removeAll()
                        radioValues.removeAll()
                        sliderValues.removeAll()
                        pickerValues.removeAll()
                        statusBanner = "Form reset"
                    } else {
                        statusBanner = "Action triggered: \(title.isEmpty ? "Button" : title)"
                    }
                } label: {
                    InlineRichTextView(
                        inlines: labelInlines,
                        palette: palette,
                        baseFont: .system(size: max(13, fontSize - 1), weight: .medium),
                        styleSheet: styleSheet,
                        onOpenWikilink: onOpenWikilink,
                        onJumpToFootnote: onJumpToFootnote,
                        onJumpToAnchor: onJumpToAnchor
                    )
                }
                .buttonStyle(.bordered)
                .disabled(el.attribute("disabled") != nil)
            )

        case "progress":
            let valStr = el.attribute("value")
            let maxVal = max(0.001, Double(el.attribute("max") ?? "1") ?? 1.0)
            let val = valStr.flatMap(Double.init)
            let labelRaw = HTMLDocumentParser.serializeInlineFlow(el.children)
            return AnyView(
                VStack(alignment: .leading, spacing: 4) {
                    if !labelRaw.isEmpty || val != nil {
                        HStack {
                            if !labelRaw.isEmpty {
                                let labelInlines = MarkdownParser.parseInlines(labelRaw, lineNumber: 1, syntax: syntax)
                                InlineRichTextView(
                                    inlines: labelInlines,
                                    palette: palette,
                                    baseFont: .caption.weight(.medium),
                                    styleSheet: styleSheet,
                                    onOpenWikilink: onOpenWikilink,
                                    onJumpToFootnote: onJumpToFootnote,
                                    onJumpToAnchor: onJumpToAnchor
                                )
                            }
                            Spacer()
                            if let val {
                                Text(verbatim: "\(Int(((val / maxVal) * 100.0).rounded()))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(palette.accent)
                            }
                        }
                    }
                    if let val {
                        ProgressView(value: min(max(val, 0), maxVal), total: maxVal)
                            .tint(palette.accent)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(palette.accent)
                    }
                }
            )

        case "meter":
            return AnyView(renderMeter(el))

        case "output":
            let rawOut = HTMLDocumentParser.serializeInlineFlow(el.children)
            let outInlines = MarkdownParser.parseInlines(rawOut.isEmpty ? "0" : rawOut, lineNumber: 1, syntax: syntax)
            return AnyView(
                InlineRichTextView(
                    inlines: outInlines,
                    palette: palette,
                    baseFont: .system(size: max(13, fontSize - 1), design: .monospaced).weight(.semibold),
                    styleSheet: styleSheet,
                    onOpenWikilink: onOpenWikilink,
                    onJumpToFootnote: onJumpToFootnote,
                    onJumpToAnchor: onJumpToAnchor
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            )

        case "dialog":
            return AnyView(renderDialog(el, key: el.attribute("id") ?? keyPrefix))

        case "datalist":
            return AnyView(EmptyView())

        case "isindex":
            let promptText = el.attribute("prompt") ?? "Search index:"
            return AnyView(
                HStack(spacing: 8) {
                    Text(verbatim: promptText)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                    TextField(
                        text: Binding(
                            get: { textValues[keyPrefix] ?? "" },
                            set: { textValues[keyPrefix] = $0 }
                        )
                    ) {
                        Text(verbatim: "Query")
                    }
                    .textFieldStyle(.roundedBorder)
                }
            )

        default:
            return AnyView(renderChildren(el.children, keyPrefix: keyPrefix))
        }
    }

    private func containsFormControl(_ el: HTMLTagNode) -> Bool {
        if HTMLTagCatalog.formTags.contains(el.tag) || el.tag == "dialog" {
            return true
        }
        return el.children.contains { child in
            if case .element(let childEl) = child {
                return containsFormControl(childEl)
            }
            return false
        }
    }

    private func isInlineActionRow(_ container: HTMLTagNode) -> Bool {
        let elements = container.children.compactMap { node -> HTMLTagNode? in
            if case .element(let el) = node { return el }
            return nil
        }
        guard !elements.isEmpty else { return false }
        let hasTextProse = container.children.contains { node in
            if case .text(let s) = node {
                return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return false
        }
        guard !hasTextProse else { return false }
        return elements.allSatisfy { el in
            el.tag == "button" || el.tag == "input" || el.tag == "output"
        }
    }

    private func groupFormChildren(_ children: [HTMLNode]) -> [(isControl: Bool, nodes: [HTMLNode])] {
        var groups: [(Bool, [HTMLNode])] = []
        var inlineBuffer: [HTMLNode] = []

        func flushInline() {
            let hasContent = inlineBuffer.contains { node in
                switch node {
                case .text(let s): return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                case .element: return true
                case .comment: return false
                }
            }
            if hasContent {
                groups.append((false, inlineBuffer))
            }
            inlineBuffer.removeAll(keepingCapacity: true)
        }

        for child in children {
            switch child {
            case .comment:
                continue
            case .text:
                inlineBuffer.append(child)
            case .element(let el):
                if containsFormControl(el) || HTMLTagCatalog.blockLevelTags.contains(el.tag) {
                    flushInline()
                    groups.append((true, [child]))
                } else {
                    inlineBuffer.append(child)
                }
            }
        }
        flushInline()
        return groups
    }

    private func renderChildren(_ children: [HTMLNode], keyPrefix: String) -> AnyView {
        let grouped = groupFormChildren(children)
        return AnyView(
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(grouped.enumerated()), id: \.offset) { idx, group in
                    if !group.isControl {
                        let raw = HTMLDocumentParser.serializeInlineFlow(group.nodes)
                        let parsed = MarkdownParser.parseInlines(raw, lineNumber: 1, syntax: syntax)
                        if !parsed.isEmpty {
                            InlineRichTextView(
                                inlines: parsed,
                                palette: palette,
                                baseFont: .system(size: fontSize),
                                styleSheet: styleSheet,
                                onOpenWikilink: onOpenWikilink,
                                onJumpToFootnote: onJumpToFootnote,
                                onJumpToAnchor: onJumpToAnchor
                            )
                        }
                    } else if case .element(let childEl)? = group.nodes.first {
                        if HTMLTagCatalog.formTags.contains(childEl.tag) || childEl.tag == "dialog" {
                            renderFormNode(childEl, keyPrefix: "\(keyPrefix)-\(idx)")
                        } else if containsFormControl(childEl) {
                            if isInlineActionRow(childEl) {
                                HStack(spacing: 8) {
                                    ForEach(Array(childEl.children.enumerated()), id: \.offset) { cIdx, sub in
                                        if case .element(let subEl) = sub {
                                            renderFormNode(subEl, keyPrefix: "\(keyPrefix)-\(idx)-\(cIdx)")
                                        }
                                    }
                                }
                            } else {
                                renderChildren(childEl.children, keyPrefix: "\(keyPrefix)-\(idx)")
                            }
                        } else {
                            let raw = reconstructRaw(.element(childEl))
                            NativeHTMLBlockView(
                                rawHTML: raw,
                                styleSheet: styleSheet,
                                palette: palette,
                                fontSize: fontSize,
                                syntax: syntax,
                                onOpenWikilink: onOpenWikilink,
                                onJumpToFootnote: onJumpToFootnote,
                                onJumpToAnchor: onJumpToAnchor
                            )
                        }
                    }
                }
            }
        )
    }

    @ViewBuilder
    private func renderInput(_ el: HTMLTagNode, key: String) -> some View {
        let type = (el.attribute("type") ?? "text").lowercased()
        let name = el.attribute("name") ?? el.attribute("id") ?? key
        let disabled = el.attribute("disabled") != nil

        switch type {
        case "hidden":
            EmptyView()
        case "checkbox":
            let checked = boolValues[name] ?? (el.attribute("checked") != nil)
            Button {
                boolValues[name] = !checked
            } label: {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 18))
                    .foregroundStyle(checked ? palette.accent : palette.secondaryText)
            }
            .buttonStyle(.plain)
            .disabled(disabled)

        case "radio":
            let value = el.attribute("value") ?? name
            let current = radioValues[name] ?? (el.attribute("checked") != nil ? value : "")
            let selected = current == value
            Button {
                radioValues[name] = value
            } label: {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(selected ? palette.accent : palette.secondaryText)
            }
            .buttonStyle(.plain)
            .disabled(disabled)

        case "range":
            let minV = Double(el.attribute("min") ?? "0") ?? 0
            let maxV = max(minV + 0.01, Double(el.attribute("max") ?? "100") ?? 100)
            let defV = Double(el.attribute("value") ?? "") ?? (minV + maxV) / 2.0
            let cur = sliderValues[name] ?? min(max(defV, minV), maxV)
            HStack(spacing: 8) {
                Slider(
                    value: Binding(
                        get: { cur },
                        set: { sliderValues[name] = $0 }
                    ),
                    in: minV...maxV
                )
                .tint(palette.accent)
                .disabled(disabled)
                Text(verbatim: "\(Int(cur.rounded()))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(palette.secondaryText)
            }

        case "color":
            let defColor = HTMLColorResolver.color(from: el.attribute("value")) ?? palette.accent
            ColorPicker(
                "",
                selection: Binding(
                    get: { colorValues[name] ?? defColor },
                    set: { colorValues[name] = $0 }
                )
            )
            .labelsHidden()
            .disabled(disabled)

        case "date", "time", "datetime-local":
            let components: DatePickerComponents = (type == "time") ? .hourAndMinute : (type == "date" ? .date : [.date, .hourAndMinute])
            DatePicker(
                "",
                selection: Binding(
                    get: { dateValues[name] ?? Date() },
                    set: { dateValues[name] = $0 }
                ),
                displayedComponents: components
            )
            .labelsHidden()
            .datePickerStyle(.compact)
            .font(.system(size: 13))
            .fixedSize()
            .disabled(disabled)

        case "submit", "reset", "button":
            let title = el.attribute("value") ?? (type == "submit" ? "Submit" : (type == "reset" ? "Reset" : "Button"))
            Button {
                if type == "reset" {
                    textValues.removeAll()
                    boolValues.removeAll()
                    radioValues.removeAll()
                    statusBanner = "Form reset"
                } else {
                    statusBanner = "\(title) clicked"
                }
            } label: {
                Text(verbatim: title)
            }
            .buttonStyle(.borderedProminent)
            .tint(type == "submit" ? palette.accent : palette.secondaryText)
            .disabled(disabled)

        case "password":
            let placeholder = el.attribute("placeholder") ?? ""
            SecureField(
                text: Binding(
                    get: { textValues[name] ?? (el.attribute("value") ?? "") },
                    set: { textValues[name] = $0 }
                )
            ) {
                Text(verbatim: placeholder)
            }
            .textFieldStyle(.roundedBorder)
            .disabled(disabled)

        case "file":
            HStack(spacing: 6) {
                Image(systemName: "doc.badge.plus")
                    .foregroundStyle(palette.accent)
                Text(verbatim: el.attribute("placeholder") ?? "File input")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(palette.windowBackground, in: RoundedRectangle(cornerRadius: 8))

        default:
            let placeholder = el.attribute("placeholder") ?? ""
            TextField(
                text: Binding(
                    get: { textValues[name] ?? (el.attribute("value") ?? "") },
                    set: { textValues[name] = $0 }
                )
            ) {
                Text(verbatim: placeholder)
            }
            .textFieldStyle(.roundedBorder)
            .disabled(disabled)
        }
    }

    @ViewBuilder
    private func renderSelect(_ el: HTMLTagNode, key: String) -> some View {
        let options = collectOptions(from: el)
        let defaultOption = options.first(where: \.selected)?.value ?? options.first?.value ?? ""
        if !options.isEmpty {
            Picker("", selection: Binding(
                get: { pickerValues[key] ?? defaultOption },
                set: { pickerValues[key] = $0 }
            )) {
                ForEach(options, id: \.value) { opt in
                    Text(verbatim: opt.label).tag(opt.value)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .disabled(el.attribute("disabled") != nil)
        }
    }

    private func collectOptions(from el: HTMLTagNode) -> [(value: String, label: String, selected: Bool)] {
        var result: [(String, String, Bool)] = []
        for opt in el.descendants(named: "option") {
            let label = opt.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = opt.attribute("value") ?? label
            result.append((value, label.isEmpty ? value : label, opt.attribute("selected") != nil))
        }
        return result
    }

    @ViewBuilder
    private func renderMeter(_ el: HTMLTagNode) -> some View {
        let minV = Double(el.attribute("min") ?? "0") ?? 0
        let maxV = max(minV + 0.001, Double(el.attribute("max") ?? "1") ?? 1.0)
        let val = min(max(Double(el.attribute("value") ?? "0") ?? 0, minV), maxV)
        let fraction = (val - minV) / (maxV - minV)
        let low = el.attribute("low").flatMap(Double.init)
        let high = el.attribute("high").flatMap(Double.init)
        let optimum = el.attribute("optimum").flatMap(Double.init)

        let tintColor: Color = {
            if let low, let high, let opt = optimum {
                let inOptZone = (opt < low && val < low) || (opt > high && val > high) || (opt >= low && opt <= high && val >= low && val <= high)
                if inOptZone { return .green }
                if (opt < low && val > high) || (opt > high && val < low) { return .red }
                return .orange
            }
            return palette.accent
        }()

        HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.border.opacity(0.6))
                    Capsule()
                        .fill(tintColor)
                        .frame(width: max(4, geo.size.width * fraction))
                }
            }
            .frame(height: 8)
            Text(verbatim: String(format: "%.0f%%", fraction * 100))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(palette.secondaryText)
        }
        .frame(maxWidth: 240)
    }

    @ViewBuilder
    private func renderDialog(_ el: HTMLTagNode, key: String) -> some View {
        let isOpen = dialogOpenStates[key] ?? (el.attribute("open") != nil)
        if isOpen {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label {
                        Text(verbatim: "Dialog")
                    } icon: {
                        Image(systemName: "macwindow")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    Spacer()
                    Button {
                        dialogOpenStates[key] = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
                renderChildren(el.children, keyPrefix: "\(key)-dlg")
            }
            .padding(12)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.accent.opacity(0.45), lineWidth: 1.5))
        } else {
            Button {
                dialogOpenStates[key] = true
            } label: {
                Label {
                    Text(verbatim: "Open <dialog>")
                } icon: {
                    Image(systemName: "macwindow.badge.plus")
                }
                .font(.caption)
            }
            .buttonStyle(.bordered)
        }
    }

    private func reconstructRaw(_ node: HTMLNode) -> String {
        switch node {
        case .text(let s): return HTMLDocumentParser.escapeHTML(s)
        case .comment: return ""
        case .element(let el):
            let attrs = HTMLDocumentParser.serializeAttributes(el.attributes)
            if HTMLTagCatalog.voidTags.contains(el.tag) { return "<\(el.tag)\(attrs)>" }
            return "<\(el.tag)\(attrs)>\(el.children.map(reconstructRaw).joined())</\(el.tag)>"
        }
    }
}

// MARK: - Dedicated Native Media, Vector SVG, MathML & Embed Cards

public struct NativeHTMLMediaView: View {
    let element: HTMLTagNode
    let palette: TextraThemePalette
    let fontSize: Double
    var vaultRootURL: URL? = nil
    var currentNoteRelativePath: String? = nil
    var allVaultFilePaths: [String] = []
    var onJumpToAnchor: ((String) -> Void)? = nil

    @Environment(\.openURL) private var openURL

    public var body: some View {
        switch element.tag {
        case "img":
            renderImage(element)
        case "picture":
            let imgNode = element.descendants(named: "img").first
            let sourceSrc = element.descendants(named: "source").first?.attribute("srcset")?
                .split(separator: " ").first.map(String.init)
            if let imgNode {
                renderImage(imgNode, overrideSrc: imgNode.attribute("src") ?? sourceSrc)
            } else if let sourceSrc {
                renderImage(HTMLTagNode(tag: "img", attributes: ["src": sourceSrc]))
            }
        case "audio":
            if let src = resolveMediaSource(element), let mediaURL = resolveURL(src) {
                VaultAudioPlayerView(
                    fileURL: mediaURL,
                    displayTitle: (src as NSString).lastPathComponent,
                    palette: palette,
                    compact: true
                )
            } else {
                mediaFallbackCard(icon: "waveform", title: "Audio", subtitle: element.attribute("src") ?? "No source")
            }
        case "video":
            if let src = resolveMediaSource(element), let mediaURL = resolveURL(src) {
                NativeHTMLVideoPlayerCard(url: mediaURL, height: parseDim(element.attribute("height")) ?? 220, palette: palette)
            } else {
                mediaFallbackCard(icon: "film", title: "Video", subtitle: element.attribute("src") ?? "No source")
            }
        case "svg":
            NativeSVGCanvasView(svgNode: element, palette: palette)
        case "math":
            let latex = MathMLToLaTeXConverter.convert(element)
            LaTeXMathView(latex: latex, isDisplay: true, palette: palette, fontSize: fontSize)
        case "iframe", "embed", "object", "applet":
            renderEmbedCard()
        case "canvas":
            let w = parseDim(element.attribute("width")) ?? 300
            let h = parseDim(element.attribute("height")) ?? 150
            VStack(spacing: 6) {
                Image(systemName: "rectangle.dashed")
                    .font(.title3)
                    .foregroundStyle(palette.secondaryText)
                Text(verbatim: "<canvas> \(Int(w)) × \(Int(h))")
                    .font(.caption.monospaced())
                    .foregroundStyle(palette.secondaryText)
                let fallback = element.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !fallback.isEmpty {
                    Text(verbatim: fallback)
                        .font(.caption)
                        .foregroundStyle(palette.primaryText)
                }
            }
            .frame(maxWidth: min(w, 420), minHeight: min(max(h, 64), 220))
            .padding(10)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        case "map":
            let areas = element.descendants(named: "area")
            if !areas.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(areas.enumerated()), id: \.offset) { _, area in
                            let label = area.attribute("alt") ?? area.attribute("title") ?? area.attribute("href") ?? "Area"
                            Button {
                                if let href = area.attribute("href") {
                                    if href.hasPrefix("#") {
                                        onJumpToAnchor?(String(href.dropFirst()))
                                    } else if let url = URL(string: href) {
                                        openURL(url)
                                    }
                                }
                            } label: {
                                Label(label, systemImage: "mappin.and.ellipse")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func renderImage(_ img: HTMLTagNode, overrideSrc: String? = nil) -> some View {
        let src = (overrideSrc ?? img.attribute("src") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let alt = img.attribute("alt") ?? ""
        let w = parseDim(img.attribute("width"))
        let h = parseDim(img.attribute("height"))

        if let localURL = resolveLocalVaultFileURL(for: src),
           let decoded = VaultImageCache.shared.image(at: localURL) {
            VStack(alignment: .leading, spacing: 4) {
                Image(textraPlatformImage: decoded)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: w, maxHeight: h ?? 420)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                if !alt.isEmpty && w == nil {
                    Text(verbatim: alt)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
            }
        } else if let url = URL(string: src), src.lowercased().hasPrefix("http://") || src.lowercased().hasPrefix("https://") {
            VStack(alignment: .leading, spacing: 4) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: w, maxHeight: h ?? 420)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    case .failure:
                        mediaFallbackCard(icon: "photo", title: alt.isEmpty ? "Image" : alt, subtitle: src)
                    default:
                        ProgressView()
                            .frame(height: 60)
                    }
                }
                if !alt.isEmpty && w == nil {
                    Text(verbatim: alt)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
            }
        } else {
            mediaFallbackCard(icon: "photo", title: alt.isEmpty ? "<img>" : alt, subtitle: src)
        }
    }

    @ViewBuilder
    private func renderEmbedCard() -> some View {
        let src = element.attribute("src") ?? element.attribute("data") ?? ""
        let title = element.attribute("title") ?? "<\(element.tag)>"
        let host = URL(string: src)?.host ?? src
        let w = element.attribute("width")
        let h = element.attribute("height")
        let dims = (w != nil || h != nil) ? " (\(w ?? "auto") × \(h ?? "auto"))" : ""

        HStack(spacing: 12) {
            Image(systemName: element.tag == "iframe" ? "globe" : "shippingbox")
                .font(.title3)
                .foregroundStyle(palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "\(title)\(dims)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                if !host.isEmpty {
                    Text(verbatim: host)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()
            if let url = URL(string: src), !src.isEmpty {
                Button {
                    openURL(url)
                } label: {
                    Label("reading.openExternal", systemImage: "arrow.up.right.square")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
    }

    private func mediaFallbackCard(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.primaryText)
                if !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
    }

    private func resolveMediaSource(_ el: HTMLTagNode) -> String? {
        if let direct = el.attribute("src"), !direct.isEmpty { return direct }
        return el.descendants(named: "source").first(where: { ($0.attribute("src") ?? "").isEmpty == false })?.attribute("src")
    }

    private func resolveLocalVaultFileURL(for raw: String) -> URL? {
        guard let root = vaultRootURL else { return nil }
        guard let resolved = VaultAssetResolver.resolveAssetRelativePath(
            raw,
            fromNotePath: currentNoteRelativePath,
            allVaultFiles: allVaultFilePaths,
            vaultRootURL: root
        ) else {
            return nil
        }
        let candidate = root.appendingPathComponent(resolved)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    private func resolveURL(_ src: String) -> URL? {
        if let local = resolveLocalVaultFileURL(for: src) {
            return local
        }
        guard let url = URL(string: src),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    private func parseDim(_ raw: String?) -> CGFloat? {
        guard let raw, let val = HTMLInlineStyle.parseCSSLength(raw), val > 0 else { return nil }
        return CGFloat(val)
    }
}

#if os(macOS)
private struct NativeAVPlayerLayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerContainerNSView {
        let view = PlayerContainerNSView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ nsView: PlayerContainerNSView, context: Context) {
        if nsView.playerLayer.player !== player {
            nsView.playerLayer.player = player
        }
    }

    final class PlayerContainerNSView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            playerLayer.frame = bounds
        }
    }
}
#elseif os(iOS)
private struct NativeAVPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerContainerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
#endif

private struct NativeHTMLVideoPlayerCard: View {
    let url: URL
    let height: CGFloat
    let palette: TextraThemePalette

    @State private var player: AVPlayer? = nil
    @State private var isPlaying: Bool = false
    @State private var isMuted: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let player {
                NativeAVPlayerLayerView(player: player)
                    .frame(height: min(max(height, 160), 380))
                    .background(Color.black.opacity(0.85))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
            }

            if let player {
                HStack(spacing: 8) {
                    Button {
                        if isPlaying {
                            player.pause()
                        } else {
                            player.play()
                        }
                        isPlaying.toggle()
                    } label: {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        isMuted.toggle()
                        player.isMuted = isMuted
                    } label: {
                        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
        .onAppear {
            if player == nil {
                player = AVPlayer(url: url)
            }
        }
        .onDisappear {
            player?.pause()
            isPlaying = false
        }
    }
}

// MARK: - Pure-Swift Canvas SVG Renderer

public struct NativeSVGCanvasView: View {
    let svgNode: HTMLTagNode
    let palette: TextraThemePalette

    public var body: some View {
        let box = parseViewBox()
        let width = min(max(HTMLInlineStyle.parseCSSLength(svgNode.attribute("width") ?? "") ?? box.width, 40), 560)
        let height = min(max(HTMLInlineStyle.parseCSSLength(svgNode.attribute("height") ?? "") ?? box.height, 40), 400)

        Canvas { context, size in
            let scaleX = size.width / max(1, box.width)
            let scaleY = size.height / max(1, box.height)
            let uniformScale = min(scaleX, scaleY)
            let tx = (size.width - box.width * uniformScale) * 0.5 - box.minX * uniformScale
            let ty = (size.height - box.height * uniformScale) * 0.5 - box.minY * uniformScale
            context.translateBy(x: tx, y: ty)
            context.scaleBy(x: uniformScale, y: uniformScale)
            drawNodes(svgNode.children, in: &context, inheritedFill: palette.primaryText, inheritedStroke: nil)
        }
        .frame(width: width, height: height)
        .padding(8)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
    }

    private func parseViewBox() -> CGRect {
        if let vb = svgNode.attribute("viewbox") {
            let nums = vb.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
            if nums.count == 4 {
                return CGRect(x: nums[0], y: nums[1], width: max(1, nums[2]), height: max(1, nums[3]))
            }
        }
        let w = HTMLInlineStyle.parseCSSLength(svgNode.attribute("width") ?? "") ?? 200
        let h = HTMLInlineStyle.parseCSSLength(svgNode.attribute("height") ?? "") ?? 120
        return CGRect(x: 0, y: 0, width: max(1, w), height: max(1, h))
    }

    private func drawNodes(
        _ nodes: [HTMLNode],
        in context: inout GraphicsContext,
        inheritedFill: Color?,
        inheritedStroke: Color?
    ) {
        for node in nodes {
            guard case .element(let el) = node else { continue }
            let fillAttr = el.attribute("fill")
            let strokeAttr = el.attribute("stroke")
            let fillColor: Color? = (fillAttr?.lowercased() == "none") ? nil : (HTMLColorResolver.color(from: fillAttr) ?? inheritedFill)
            let strokeColor: Color? = (strokeAttr?.lowercased() == "none") ? nil : (HTMLColorResolver.color(from: strokeAttr) ?? inheritedStroke)
            let lineWidth = CGFloat(Double(el.attribute("stroke-width") ?? "1") ?? 1)
            let opacity = Double(el.attribute("opacity") ?? "1") ?? 1.0

            var layerContext = context
            layerContext.opacity *= opacity
            if let transform = el.attribute("transform") {
                applySVGTransform(transform, to: &layerContext)
            }

            if el.tag == "g" || el.tag == "svg" {
                drawNodes(el.children, in: &layerContext, inheritedFill: fillColor, inheritedStroke: strokeColor)
                continue
            }

            if el.tag == "text" {
                let x = CGFloat(Double(el.attribute("x") ?? "0") ?? 0)
                let y = CGFloat(Double(el.attribute("y") ?? "14") ?? 14)
                let size = CGFloat(Double(el.attribute("font-size") ?? "14") ?? 14)
                let text = Text(verbatim: el.plainText)
                    .font(.system(size: size))
                    .foregroundColor(fillColor ?? palette.primaryText)
                layerContext.draw(text, at: CGPoint(x: x, y: y), anchor: .bottomLeading)
                continue
            }

            if let path = buildPath(for: el) {
                if let fillColor {
                    layerContext.fill(path, with: .color(fillColor))
                }
                if let strokeColor {
                    layerContext.stroke(path, with: .color(strokeColor), lineWidth: lineWidth)
                }
            }
        }
    }

    private func applySVGTransform(_ raw: String, to context: inout GraphicsContext) {
        let lower = raw.lowercased()
        if let r = lower.range(of: #"translate\(([^)]+)\)"#, options: .regularExpression) {
            let inner = String(lower[r]).dropFirst(10).dropLast()
            let nums = inner.split(whereSeparator: { $0 == "," || $0 == " " }).compactMap { Double($0) }
            if nums.count >= 1 {
                context.translateBy(x: nums[0], y: nums.count > 1 ? nums[1] : 0)
            }
        }
        if let r = lower.range(of: #"scale\(([^)]+)\)"#, options: .regularExpression) {
            let inner = String(lower[r]).dropFirst(6).dropLast()
            let nums = inner.split(whereSeparator: { $0 == "," || $0 == " " }).compactMap { Double($0) }
            if nums.count >= 1 {
                context.scaleBy(x: nums[0], y: nums.count > 1 ? nums[1] : nums[0])
            }
        }
        if let r = lower.range(of: #"rotate\(([^)]+)\)"#, options: .regularExpression) {
            let inner = String(lower[r]).dropFirst(7).dropLast()
            let nums = inner.split(whereSeparator: { $0 == "," || $0 == " " }).compactMap { Double($0) }
            if let deg = nums.first {
                context.rotate(by: .degrees(deg))
            }
        }
    }

    private func buildPath(for el: HTMLTagNode) -> Path? {
        func num(_ attr: String, default val: CGFloat = 0) -> CGFloat {
            CGFloat(Double(el.attribute(attr) ?? "") ?? Double(val))
        }
        switch el.tag {
        case "rect":
            let rect = CGRect(x: num("x"), y: num("y"), width: num("width"), height: num("height"))
            let rx = num("rx")
            let ry = num("ry", default: rx)
            return Path(roundedRect: rect, cornerRadius: max(rx, ry))
        case "circle":
            let cx = num("cx"), cy = num("cy"), r = num("r")
            return Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        case "ellipse":
            let cx = num("cx"), cy = num("cy"), rx = num("rx"), ry = num("ry")
            return Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
        case "line":
            var p = Path()
            p.move(to: CGPoint(x: num("x1"), y: num("y1")))
            p.addLine(to: CGPoint(x: num("x2"), y: num("y2")))
            return p
        case "polyline", "polygon":
            let nums = (el.attribute("points") ?? "")
                .split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" })
                .compactMap { Double($0) }
            guard nums.count >= 4 else { return nil }
            var p = Path()
            p.move(to: CGPoint(x: nums[0], y: nums[1]))
            var idx = 2
            while idx + 1 < nums.count {
                p.addLine(to: CGPoint(x: nums[idx], y: nums[idx + 1]))
                idx += 2
            }
            if el.tag == "polygon" { p.closeSubpath() }
            return p
        case "path":
            return parseSVGPathData(el.attribute("d") ?? "")
        default:
            return nil
        }
    }

    private func parseSVGPathData(_ d: String) -> Path {
        var path = Path()
        var current = CGPoint.zero
        var startPoint = CGPoint.zero
        var lastControl: CGPoint? = nil

        let tokens = tokenizeSVGPath(d)
        var i = 0
        var activeCmd: Character = "M"

        func nextFloat() -> CGFloat? {
            guard i < tokens.count, let v = Double(tokens[i]) else { return nil }
            i += 1
            return CGFloat(v)
        }

        while i < tokens.count {
            let tok = tokens[i]
            if tok.count == 1, let ch = tok.first, ch.isLetter {
                activeCmd = ch
                i += 1
                if ch == "Z" || ch == "z" {
                    path.closeSubpath()
                    current = startPoint
                    lastControl = nil
                }
                continue
            }

            let isRel = activeCmd.isLowercase
            switch activeCmd.uppercased() {
            case "M":
                guard let x = nextFloat(), let y = nextFloat() else { i += 1; continue }
                let pt = isRel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.move(to: pt)
                current = pt
                startPoint = pt
                lastControl = nil
                activeCmd = isRel ? "l" : "L"
            case "L":
                guard let x = nextFloat(), let y = nextFloat() else { i += 1; continue }
                let pt = isRel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: pt)
                current = pt
                lastControl = nil
            case "H":
                guard let x = nextFloat() else { i += 1; continue }
                let pt = CGPoint(x: isRel ? current.x + x : x, y: current.y)
                path.addLine(to: pt)
                current = pt
                lastControl = nil
            case "V":
                guard let y = nextFloat() else { i += 1; continue }
                let pt = CGPoint(x: current.x, y: isRel ? current.y + y : y)
                path.addLine(to: pt)
                current = pt
                lastControl = nil
            case "C":
                guard let x1 = nextFloat(), let y1 = nextFloat(),
                      let x2 = nextFloat(), let y2 = nextFloat(),
                      let x = nextFloat(), let y = nextFloat() else { i += 1; continue }
                let c1 = isRel ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let c2 = isRel ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let pt = isRel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: pt, control1: c1, control2: c2)
                lastControl = c2
                current = pt
            case "S":
                guard let x2 = nextFloat(), let y2 = nextFloat(),
                      let x = nextFloat(), let y = nextFloat() else { i += 1; continue }
                let c1: CGPoint = {
                    if let lc = lastControl {
                        return CGPoint(x: 2 * current.x - lc.x, y: 2 * current.y - lc.y)
                    }
                    return current
                }()
                let c2 = isRel ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let pt = isRel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: pt, control1: c1, control2: c2)
                lastControl = c2
                current = pt
            case "Q":
                guard let x1 = nextFloat(), let y1 = nextFloat(),
                      let x = nextFloat(), let y = nextFloat() else { i += 1; continue }
                let c1 = isRel ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let pt = isRel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addQuadCurve(to: pt, control: c1)
                lastControl = c1
                current = pt
            case "T":
                guard let x = nextFloat(), let y = nextFloat() else { i += 1; continue }
                let c1: CGPoint = {
                    if let lc = lastControl {
                        return CGPoint(x: 2 * current.x - lc.x, y: 2 * current.y - lc.y)
                    }
                    return current
                }()
                let pt = isRel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addQuadCurve(to: pt, control: c1)
                lastControl = c1
                current = pt
            case "A":
                guard let _ = nextFloat(), let _ = nextFloat(),
                      let _ = nextFloat(), let _ = nextFloat(), let _ = nextFloat(),
                      let x = nextFloat(), let y = nextFloat() else { i += 1; continue }
                let pt = isRel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: pt)
                current = pt
                lastControl = nil
            default:
                i += 1
            }
        }
        return path
    }

    private func tokenizeSVGPath(_ d: String) -> [String] {
        var tokens: [String] = []
        var numberBuffer = ""

        func flushNumber() {
            if !numberBuffer.isEmpty {
                tokens.append(numberBuffer)
                numberBuffer.removeAll(keepingCapacity: true)
            }
        }

        for ch in d {
            if ch.isLetter && ch != "e" && ch != "E" {
                flushNumber()
                tokens.append(String(ch))
            } else if ch == "," || ch.isWhitespace {
                flushNumber()
            } else if ch == "-" && !numberBuffer.isEmpty && numberBuffer.last != "e" && numberBuffer.last != "E" {
                flushNumber()
                numberBuffer.append(ch)
            } else {
                numberBuffer.append(ch)
            }
        }
        flushNumber()
        return tokens
    }
}

// MARK: - MathML → LaTeX Converter

public nonisolated enum MathMLToLaTeXConverter {
    public static func convert(_ mathNode: HTMLTagNode) -> String {
        convertChildren(mathNode.children).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func convertChildren(_ nodes: [HTMLNode]) -> String {
        nodes.map { convertNode($0) }.joined(separator: " ")
    }

    private static func convertNode(_ node: HTMLNode) -> String {
        switch node {
        case .text(let s):
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        case .comment:
            return ""
        case .element(let el):
            let elemChildren = el.children.compactMap { child -> HTMLNode? in
                if case .text(let s) = child, s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return nil
                }
                return child
            }
            switch el.tag {
            case "mi", "mn", "mo":
                return el.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            case "mtext":
                let t = el.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? "" : "\\text{\(t)}"
            case "mrow", "mfenced", "semantics", "math":
                return convertChildren(elemChildren)
            case "mfrac":
                let num = elemChildren.count > 0 ? convertNode(elemChildren[0]) : ""
                let den = elemChildren.count > 1 ? convertNode(elemChildren[1]) : ""
                return "\\frac{\(num)}{\(den)}"
            case "msup":
                let base = elemChildren.count > 0 ? convertNode(elemChildren[0]) : ""
                let sup = elemChildren.count > 1 ? convertNode(elemChildren[1]) : ""
                return "{\(base)}^{\(sup)}"
            case "msub":
                let base = elemChildren.count > 0 ? convertNode(elemChildren[0]) : ""
                let sub = elemChildren.count > 1 ? convertNode(elemChildren[1]) : ""
                return "{\(base)}_{\(sub)}"
            case "msubsup":
                let base = elemChildren.count > 0 ? convertNode(elemChildren[0]) : ""
                let sub = elemChildren.count > 1 ? convertNode(elemChildren[1]) : ""
                let sup = elemChildren.count > 2 ? convertNode(elemChildren[2]) : ""
                return "{\(base)}_{\(sub)}^{\(sup)}"
            case "msqrt":
                return "\\sqrt{\(convertChildren(elemChildren))}"
            case "mroot":
                let radicand = elemChildren.count > 0 ? convertNode(elemChildren[0]) : ""
                let index = elemChildren.count > 1 ? convertNode(elemChildren[1]) : ""
                return "\\sqrt[\(index)]{\(radicand)}"
            case "mover":
                let base = elemChildren.count > 0 ? convertNode(elemChildren[0]) : ""
                return "\\overline{\(base)}"
            case "munder":
                let base = elemChildren.count > 0 ? convertNode(elemChildren[0]) : ""
                return "\\underline{\(base)}"
            case "mtable":
                return elemChildren.map { convertNode($0) }.joined(separator: " \\\\ ")
            case "mtr":
                return elemChildren.map { convertNode($0) }.joined(separator: " & ")
            case "mtd":
                return convertChildren(elemChildren)
            default:
                return convertChildren(elemChildren)
            }
        }
    }
}
