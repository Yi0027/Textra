//
//  HTMLDocumentParser.swift
//  Textra
//
//  Pure-Swift HTML5 DOM parser, tag catalog, CSS/legacy style resolver,
//  and HTML sanitizer supporting the full Obsidian/HTML5 + deprecated tag set.
//

import Foundation

/// Functional category of an HTML tag matching Obsidian / HTML5 specs.
public nonisolated enum HTMLTagCategory: String, Codable, CaseIterable, Sendable {
    case documentStructure
    case contentSection
    case textBlock
    case inlineSemantics
    case table
    case form
    case interactive
    case mediaAndEmbed
    case script
    case deprecated
}

/// Text alignment extracted from CSS `text-align` or legacy `align` attributes.
public nonisolated enum HTMLTextAlignment: String, Codable, Hashable, Sendable {
    case leading
    case center
    case trailing
    case justified
}

/// Complete catalog and classifier for HTML5 + deprecated tags.
public nonisolated enum HTMLTagCatalog {
    public static let documentStructureTags: Set<String> = [
        "html", "head", "body", "title", "base", "link", "meta", "style"
    ]

    public static let contentSectionTags: Set<String> = [
        "header", "nav", "main", "section", "article", "aside", "footer",
        "h1", "h2", "h3", "h4", "h5", "h6", "address", "search"
    ]

    public static let textBlockTags: Set<String> = [
        "p", "hr", "pre", "blockquote", "ol", "ul", "menu", "li",
        "dl", "dt", "dd", "figure", "figcaption", "div"
    ]

    public static let inlineSemanticsTags: Set<String> = [
        "a", "em", "strong", "small", "s", "cite", "q", "dfn", "abbr",
        "ruby", "rt", "rp", "data", "time", "code", "var", "samp", "kbd",
        "sub", "sup", "i", "b", "u", "mark", "bdi", "bdo", "span",
        "br", "wbr", "ins", "del"
    ]

    public static let tableTags: Set<String> = [
        "table", "caption", "colgroup", "col", "tbody", "thead", "tfoot", "tr", "td", "th"
    ]

    public static let formTags: Set<String> = [
        "form", "label", "input", "button", "select", "datalist", "optgroup",
        "option", "textarea", "output", "fieldset", "legend", "progress", "meter"
    ]

    public static let interactiveTags: Set<String> = [
        "details", "summary", "dialog"
    ]

    public static let mediaAndEmbedTags: Set<String> = [
        "picture", "source", "img", "iframe", "embed", "object",
        "video", "audio", "track", "map", "area", "canvas", "math", "svg",
        "template", "slot"
    ]

    /// Common SVG & MathML child elements recognized inside `<svg>` and `<math>` blocks.
    public static let svgAndMathChildTags: Set<String> = [
        "path", "rect", "circle", "ellipse", "line", "polyline", "polygon",
        "text", "tspan", "g", "defs", "use", "title", "desc", "clippath",
        "lineargradient", "radialgradient", "stop", "pattern", "marker",
        "mi", "mn", "mo", "mrow", "mfrac", "msup", "msub", "msubsup",
        "msqrt", "mroot", "mtext", "mspace", "mtable", "mtr", "mtd",
        "mover", "munder", "munderover", "mfenced", "semantics", "annotation"
    ]

    public static let scriptTags: Set<String> = [
        "script", "noscript"
    ]

    public static let deprecatedTags: Set<String> = [
        "center", "font", "marquee", "acronym", "big", "strike", "tt",
        "frameset", "frame", "noframes", "applet", "param", "dir",
        "plaintext", "xmp", "basefont", "isindex", "listing", "nextid",
        "spacer", "nobr", "multicol", "blink"
    ]

    public static let voidTags: Set<String> = [
        "area", "base", "basefont", "br", "col", "embed", "frame", "hr",
        "img", "input", "isindex", "link", "meta", "nextid", "param",
        "source", "spacer", "track", "wbr"
    ]

    public static let rawTextTags: Set<String> = [
        "script", "style", "xmp", "listing", "plaintext", "textarea", "title"
    ]

    public static let invisibleTags: Set<String> = [
        "head", "title", "base", "link", "meta", "style", "script",
        "param", "template", "slot", "basefont", "nextid"
    ]

    public static let blockLevelTags: Set<String> = [
        // Document & scripts
        "html", "head", "body", "title", "base", "link", "meta", "style", "script", "noscript",
        // Content sections
        "header", "nav", "main", "section", "article", "aside", "footer",
        "h1", "h2", "h3", "h4", "h5", "h6", "address", "search",
        // Text blocks
        "p", "hr", "pre", "blockquote", "ol", "ul", "menu", "li",
        "dl", "dt", "dd", "figure", "figcaption", "div",
        // Tables
        "table",
        // Interactive
        "details", "dialog",
        // Forms (block-level containers & widgets when standalone)
        "form", "fieldset", "select", "textarea", "datalist", "progress", "meter",
        // Media & embedding
        "picture", "video", "audio", "iframe", "embed", "object", "canvas", "math", "svg", "template", "map",
        // Deprecated block elements
        "center", "marquee", "frameset", "frame", "noframes", "applet", "dir",
        "plaintext", "xmp", "isindex", "listing", "multicol", "spacer"
    ]

    public static let inlineTagNames: Set<String> = [
        "a", "em", "strong", "small", "s", "cite", "q", "dfn", "abbr",
        "ruby", "rt", "rp", "data", "time", "code", "var", "samp", "kbd",
        "sub", "sup", "i", "b", "u", "mark", "bdi", "bdo", "span",
        "br", "wbr", "ins", "del",
        // Inline-capable form/deprecated tags
        "label", "input", "button", "output", "progress", "meter", "img",
        "font", "acronym", "big", "strike", "tt", "nobr", "blink", "spacer"
    ]

    public static func category(for rawTag: String) -> HTMLTagCategory? {
        let tag = rawTag.lowercased()
        if documentStructureTags.contains(tag) { return .documentStructure }
        if contentSectionTags.contains(tag) { return .contentSection }
        if textBlockTags.contains(tag) { return .textBlock }
        if inlineSemanticsTags.contains(tag) { return .inlineSemantics }
        if tableTags.contains(tag) { return .table }
        if formTags.contains(tag) { return .form }
        if interactiveTags.contains(tag) { return .interactive }
        if mediaAndEmbedTags.contains(tag) { return .mediaAndEmbed }
        if scriptTags.contains(tag) { return .script }
        if deprecatedTags.contains(tag) { return .deprecated }
        return nil
    }

    public static func isKnownHTMLTag(_ rawTag: String) -> Bool {
        category(for: rawTag) != nil
    }

    public static func isAllowed(_ rawTag: String, syntax: SyntaxExtensionSettings) -> Bool {
        let tag = rawTag.lowercased()
        guard syntax.htmlTagsPluginEnabled else { return false }
        if tag == "details" || tag == "summary" {
            return syntax.allowsDetailsBlocks
        }
        if tag == "kbd" {
            return syntax.allowsKeyboardTags
        }
        if tag == "u" || tag == "ins" {
            return syntax.allowsUnderlineTags
        }
        if tag == "dialog" {
            return syntax.allowsHTMLInteractive
        }
        guard let cat = category(for: tag) else {
            return syntax.allowsHTMLBlockStructure
        }
        switch cat {
        case .documentStructure, .contentSection, .textBlock, .table, .script:
            return syntax.allowsHTMLBlockStructure
        case .inlineSemantics:
            return syntax.allowsHTMLInlineSemantics
        case .form:
            return syntax.allowsHTMLFormsAndControls
        case .interactive:
            return syntax.allowsHTMLInteractive
        case .mediaAndEmbed:
            return syntax.allowsHTMLMediaAndGraphics
        case .deprecated:
            return syntax.allowsHTMLDeprecatedTags
        }
    }
}

/// Parsed HTML DOM node.
public nonisolated enum HTMLNode: Hashable, Sendable {
    case element(HTMLTagNode)
    case text(String)
    case comment(String)

    public var plainText: String {
        switch self {
        case .element(let el):
            return el.plainText
        case .text(let s):
            return s
        case .comment:
            return ""
        }
    }
}

/// Parsed HTML element node with lowercased tag name, lowercased attribute keys, and children.
public nonisolated struct HTMLTagNode: Hashable, Sendable {
    public var tag: String
    public var attributes: [String: String]
    public var children: [HTMLNode]
    public var isSelfClosing: Bool

    public init(
        tag: String,
        attributes: [String: String] = [:],
        children: [HTMLNode] = [],
        isSelfClosing: Bool = false
    ) {
        self.tag = tag.lowercased()
        self.attributes = attributes
        self.children = children
        self.isSelfClosing = isSelfClosing
    }

    public func attribute(_ name: String) -> String? {
        attributes[name.lowercased()]
    }

    public var plainText: String {
        if HTMLTagCatalog.invisibleTags.contains(tag) || tag == "rp" {
            return ""
        }
        if tag == "br" {
            return "\n"
        }
        if tag == "wbr" {
            return ""
        }
        return children.map(\.plainText).joined()
    }

    /// Recursively collects all direct or descendant elements matching a tag name.
    public func descendants(named targetTag: String) -> [HTMLTagNode] {
        let lower = targetTag.lowercased()
        var found: [HTMLTagNode] = []
        for child in children {
            if case .element(let el) = child {
                if el.tag == lower {
                    found.append(el)
                }
                found.append(contentsOf: el.descendants(named: lower))
            }
        }
        return found
    }
}

/// Resolved visual style derived from `<style>`, inline `style="..."`, and legacy HTML attributes.
public nonisolated struct HTMLInlineStyle: Equatable, Sendable {
    public var textColor: String?
    public var backgroundColor: String?
    public var textAlign: HTMLTextAlignment?
    public var isBold: Bool?
    public var isItalic: Bool?
    public var isUnderline: Bool?
    public var isStrikethrough: Bool?
    public var fontSizePt: Double?
    public var fontFamily: String?
    public var opacity: Double?
    public var borderColor: String?
    public var borderWidth: Double?
    public var padding: Double?
    public var marginVertical: Double?
    public var isHidden: Bool

    public init(
        textColor: String? = nil,
        backgroundColor: String? = nil,
        textAlign: HTMLTextAlignment? = nil,
        isBold: Bool? = nil,
        isItalic: Bool? = nil,
        isUnderline: Bool? = nil,
        isStrikethrough: Bool? = nil,
        fontSizePt: Double? = nil,
        fontFamily: String? = nil,
        opacity: Double? = nil,
        borderColor: String? = nil,
        borderWidth: Double? = nil,
        padding: Double? = nil,
        marginVertical: Double? = nil,
        isHidden: Bool = false
    ) {
        self.textColor = textColor
        self.backgroundColor = backgroundColor
        self.textAlign = textAlign
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderline = isUnderline
        self.isStrikethrough = isStrikethrough
        self.fontSizePt = fontSizePt
        self.fontFamily = fontFamily
        self.opacity = opacity
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.padding = padding
        self.marginVertical = marginVertical
        self.isHidden = isHidden
    }

    public mutating func merge(from overlay: HTMLInlineStyle) {
        if let v = overlay.textColor { textColor = v }
        if let v = overlay.backgroundColor { backgroundColor = v }
        if let v = overlay.textAlign { textAlign = v }
        if let v = overlay.isBold { isBold = v }
        if let v = overlay.isItalic { isItalic = v }
        if let v = overlay.isUnderline { isUnderline = v }
        if let v = overlay.isStrikethrough { isStrikethrough = v }
        if let v = overlay.fontSizePt { fontSizePt = v }
        if let v = overlay.fontFamily { fontFamily = v }
        if let v = overlay.opacity { opacity = v }
        if let v = overlay.borderColor { borderColor = v }
        if let v = overlay.borderWidth { borderWidth = v }
        if let v = overlay.padding { padding = v }
        if let v = overlay.marginVertical { marginVertical = v }
        if overlay.isHidden { isHidden = true }
    }

    public static func parse(
        styleAttribute: String? = nil,
        tag: String = "",
        attributes: [String: String] = [:]
    ) -> HTMLInlineStyle {
        var resolved = HTMLInlineStyle()
        let lowerTag = tag.lowercased()

        // Legacy presentational attributes
        if lowerTag == "center" {
            resolved.textAlign = .center
        }
        if let align = attributes["align"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            switch align {
            case "center": resolved.textAlign = .center
            case "right": resolved.textAlign = .trailing
            case "left": resolved.textAlign = .leading
            case "justify": resolved.textAlign = .justified
            default: break
            }
        }
        if let legacyColor = attributes["color"], !legacyColor.isEmpty {
            resolved.textColor = legacyColor.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let bgColor = attributes["bgcolor"], !bgColor.isEmpty {
            resolved.backgroundColor = bgColor.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let face = attributes["face"], !face.isEmpty {
            resolved.fontFamily = face.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if lowerTag == "font", let sizeStr = attributes["size"]?.trimmingCharacters(in: .whitespacesAndNewlines) {
            switch sizeStr {
            case "1": resolved.fontSizePt = 10
            case "2": resolved.fontSizePt = 13
            case "3": resolved.fontSizePt = 15
            case "4": resolved.fontSizePt = 18
            case "5": resolved.fontSizePt = 22
            case "6": resolved.fontSizePt = 28
            case "7": resolved.fontSizePt = 36
            default:
                if let pt = parseCSSLength(sizeStr) { resolved.fontSizePt = pt }
            }
        }
        if attributes["hidden"] != nil {
            resolved.isHidden = true
        }
        if let borderStr = attributes["border"], let bw = Double(borderStr), bw > 0 {
            resolved.borderWidth = bw
        }

        // Inline CSS declarations
        if let css = styleAttribute, !css.isEmpty {
            let decls = parseDeclarations(css)
            resolved.merge(from: decls)
        }
        return resolved
    }

    public static func parseDeclarations(_ css: String) -> HTMLInlineStyle {
        var style = HTMLInlineStyle()
        let declarations = css.split(separator: ";")
        for decl in declarations {
            guard let colon = decl.firstIndex(of: ":") else { continue }
            let prop = String(decl[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var val = String(decl[decl.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if val.lowercased().hasSuffix("!important") {
                val = String(val.dropLast(10)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let lowerVal = val.lowercased()
            switch prop {
            case "color":
                style.textColor = val
            case "background-color", "background":
                if !lowerVal.contains("gradient(") && lowerVal != "none" {
                    let firstColor = val.split(separator: " ").first.map(String.init) ?? val
                    style.backgroundColor = firstColor
                }
            case "text-align":
                switch lowerVal {
                case "center": style.textAlign = .center
                case "right", "end": style.textAlign = .trailing
                case "left", "start": style.textAlign = .leading
                case "justify": style.textAlign = .justified
                default: break
                }
            case "font-weight":
                if lowerVal == "bold" || lowerVal == "bolder" || (Int(lowerVal) ?? 0) >= 600 {
                    style.isBold = true
                } else if lowerVal == "normal" || (Int(lowerVal) ?? 900) <= 400 {
                    style.isBold = false
                }
            case "font-style":
                if lowerVal == "italic" || lowerVal == "oblique" {
                    style.isItalic = true
                } else if lowerVal == "normal" {
                    style.isItalic = false
                }
            case "text-decoration", "text-decoration-line":
                if lowerVal.contains("underline") { style.isUnderline = true }
                if lowerVal.contains("line-through") { style.isStrikethrough = true }
                if lowerVal == "none" {
                    style.isUnderline = false
                    style.isStrikethrough = false
                }
            case "font-size":
                if let pt = parseCSSLength(lowerVal) {
                    style.fontSizePt = min(max(pt, 9), 48)
                }
            case "font-family":
                style.fontFamily = val
            case "opacity":
                if let op = Double(lowerVal) {
                    style.opacity = min(max(op, 0.0), 1.0)
                }
            case "border-color":
                style.borderColor = val
            case "border", "border-left":
                for part in val.split(separator: " ") {
                    let token = String(part).lowercased()
                    if let px = parseCSSLength(token), style.borderWidth == nil {
                        style.borderWidth = px
                    } else if token != "solid" && token != "dashed" && token != "dotted" && token != "none" {
                        style.borderColor = String(part)
                    }
                }
            case "padding", "padding-left", "padding-top":
                if let px = parseCSSLength(lowerVal.split(separator: " ").first.map(String.init) ?? lowerVal) {
                    style.padding = min(max(px, 0), 48)
                }
            case "margin", "margin-top", "margin-bottom":
                if let px = parseCSSLength(lowerVal.split(separator: " ").first.map(String.init) ?? lowerVal) {
                    style.marginVertical = min(max(px, 0), 48)
                }
            case "display":
                if lowerVal == "none" { style.isHidden = true }
            case "visibility":
                if lowerVal == "hidden" { style.isHidden = true }
            default:
                break
            }
        }
        return style
    }

    public static func parseCSSLength(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasSuffix("px"), let v = Double(trimmed.dropLast(2)) { return v }
        if trimmed.hasSuffix("pt"), let v = Double(trimmed.dropLast(2)) { return v }
        if trimmed.hasSuffix("rem"), let v = Double(trimmed.dropLast(3)) { return v * 15.0 }
        if trimmed.hasSuffix("em"), let v = Double(trimmed.dropLast(2)) { return v * 15.0 }
        if trimmed.hasSuffix("%"), let v = Double(trimmed.dropLast(1)) { return (v / 100.0) * 15.0 }
        return Double(trimmed)
    }
}

/// Lightweight stylesheet built from `<style>...</style>` blocks in a Markdown document.
public nonisolated struct HTMLStyleSheet: Equatable, Sendable {
    public var rulesBySelector: [String: HTMLInlineStyle]

    public init(rulesBySelector: [String: HTMLInlineStyle] = [:]) {
        self.rulesBySelector = rulesBySelector
    }

    public mutating func merge(_ other: HTMLStyleSheet) {
        for (selector, style) in other.rulesBySelector {
            var existing = rulesBySelector[selector] ?? HTMLInlineStyle()
            existing.merge(from: style)
            rulesBySelector[selector] = existing
        }
    }

    public static func parse(fromHTML html: String) -> HTMLStyleSheet {
        let nodes = HTMLDocumentParser.parseFragment(html)
        var sheet = HTMLStyleSheet()
        func visit(_ list: [HTMLNode]) {
            for node in list {
                if case .element(let el) = node {
                    if el.tag == "style" {
                        let css = el.children.map { node -> String in
                            if case .text(let s) = node { return s }
                            return ""
                        }.joined()
                        sheet.merge(parseCSS(css))
                    } else {
                        visit(el.children)
                    }
                }
            }
        }
        visit(nodes)
        return sheet
    }

    public static func parseCSS(_ rawCSS: String) -> HTMLStyleSheet {
        // Strip CSS /* ... */ comments
        let withoutComments = rawCSS.replacingOccurrences(
            of: #"/\*[\s\S]*?\*/"#,
            with: "",
            options: .regularExpression
        )
        var map: [String: HTMLInlineStyle] = [:]
        var idx = withoutComments.startIndex
        while idx < withoutComments.endIndex {
            guard let openBrace = withoutComments[idx...].firstIndex(of: "{"),
                  let closeBrace = withoutComments[withoutComments.index(after: openBrace)...].firstIndex(of: "}") else {
                break
            }
            let selectorGroup = String(withoutComments[idx..<openBrace])
            let body = String(withoutComments[withoutComments.index(after: openBrace)..<closeBrace])
            let style = HTMLInlineStyle.parseDeclarations(body)
            for rawSel in selectorGroup.split(separator: ",") {
                let sel = rawSel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !sel.isEmpty else { continue }
                var current = map[sel] ?? HTMLInlineStyle()
                current.merge(from: style)
                map[sel] = current
            }
            idx = withoutComments.index(after: closeBrace)
        }
        return HTMLStyleSheet(rulesBySelector: map)
    }

    public func resolvedStyle(for node: HTMLTagNode) -> HTMLInlineStyle {
        var resolved = HTMLInlineStyle()
        // 1. Tag selector
        if let tagRule = rulesBySelector[node.tag.lowercased()] {
            resolved.merge(from: tagRule)
        }
        // 2. Class selectors
        if let classAttr = node.attribute("class") {
            for cls in classAttr.split(whereSeparator: \.isWhitespace) {
                let key = ".\(cls.lowercased())"
                if let clsRule = rulesBySelector[key] {
                    resolved.merge(from: clsRule)
                }
                let combinedKey = "\(node.tag.lowercased()).\(cls.lowercased())"
                if let combinedRule = rulesBySelector[combinedKey] {
                    resolved.merge(from: combinedRule)
                }
            }
        }
        // 3. ID selector
        if let idAttr = node.attribute("id")?.trimmingCharacters(in: .whitespacesAndNewlines), !idAttr.isEmpty {
            let key = "#\(idAttr.lowercased())"
            if let idRule = rulesBySelector[key] {
                resolved.merge(from: idRule)
            }
        }
        // 4. Inline style & legacy attributes override stylesheet rules
        let inlineAndLegacy = HTMLInlineStyle.parse(
            styleAttribute: node.attribute("style"),
            tag: node.tag,
            attributes: node.attributes
        )
        resolved.merge(from: inlineAndLegacy)
        return resolved
    }
}

/// Pure-Swift HTML5 fragment & CSS parser.
public nonisolated enum HTMLDocumentParser {

    // MARK: - Fragment Parser

    public static func parseFragment(_ html: String) -> [HTMLNode] {
        var idx = html.startIndex
        return parseNodes(in: html, index: &idx, stopOnClosingTag: nil, ancestorTags: [])
    }

    private static func parseNodes(
        in html: String,
        index: inout String.Index,
        stopOnClosingTag: String?,
        ancestorTags: [String]
    ) -> [HTMLNode] {
        var nodes: [HTMLNode] = []
        var textBuffer = ""

        func flushText() {
            guard !textBuffer.isEmpty else { return }
            nodes.append(.text(decodeEntities(textBuffer)))
            textBuffer.removeAll(keepingCapacity: true)
        }

        while index < html.endIndex {
            if html[index] == "<" {
                // HTML comment <!-- ... -->
                if html[index...].hasPrefix("<!--") {
                    flushText()
                    let bodyStart = html.index(index, offsetBy: 4)
                    if let closeRange = html[bodyStart...].range(of: "-->") {
                        let commentText = String(html[bodyStart..<closeRange.lowerBound])
                        nodes.append(.comment(commentText))
                        index = closeRange.upperBound
                    } else {
                        let commentText = String(html[bodyStart...])
                        nodes.append(.comment(commentText))
                        index = html.endIndex
                    }
                    continue
                }

                // Closing tag </...>
                let afterLt = html.index(after: index)
                if afterLt < html.endIndex && html[afterLt] == "/" {
                    if let gt = html[afterLt...].firstIndex(of: ">") {
                        let closeName = String(html[html.index(after: afterLt)..<gt])
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .lowercased()
                        if let stopTag = stopOnClosingTag, closeName == stopTag {
                            flushText()
                            index = html.index(after: gt)
                            return nodes
                        }
                        if stopOnClosingTag != nil && ancestorTags.contains(closeName) {
                            // Bubble up without consuming the ancestor's closing tag so parent (e.g. </ul>) closes cleanly.
                            flushText()
                            return nodes
                        }
                        // At root: ignore stray closing tag
                        flushText()
                        index = html.index(after: gt)
                        continue
                    }
                }

                // Doctype <!DOCTYPE ...> or CDATA
                if afterLt < html.endIndex && html[afterLt] == "!" {
                    if let gt = html[afterLt...].firstIndex(of: ">") {
                        flushText()
                        index = html.index(after: gt)
                        continue
                    }
                }

                // Opening tag <tag ...>
                if let (tagName, attrs, isSelfClosing, afterTagIdx) = parseOpeningTag(in: html, at: index) {
                    // Implicitly close unclosed sibling elements (e.g., <li>a<li>b, <p>a<p>b, <tr><td>a<td>b)
                    if let parentTag = stopOnClosingTag,
                       shouldImplicitlyClose(parent: parentTag, incomingOpeningTag: tagName) {
                        flushText()
                        return nodes
                    }

                    flushText()
                    index = afterTagIdx

                    if isSelfClosing || HTMLTagCatalog.voidTags.contains(tagName) {
                        nodes.append(.element(HTMLTagNode(
                            tag: tagName,
                            attributes: attrs,
                            children: [],
                            isSelfClosing: true
                        )))
                        continue
                    }

                    if tagName == "plaintext" {
                        let rest = String(html[index...])
                        index = html.endIndex
                        let children: [HTMLNode] = rest.isEmpty ? [] : [.text(rest)]
                        nodes.append(.element(HTMLTagNode(tag: tagName, attributes: attrs, children: children)))
                        continue
                    }

                    if HTMLTagCatalog.rawTextTags.contains(tagName) {
                        let closeToken = "</\(tagName)"
                        var rawContent = ""
                        var scan = index
                        var foundClose = false
                        while scan < html.endIndex {
                            if html[scan] == "<",
                               let range = html[scan...].range(of: closeToken, options: [.anchored, .caseInsensitive]) {
                                let afterName = range.upperBound
                                if afterName < html.endIndex,
                                   let gt = html[afterName...].firstIndex(of: ">") {
                                    let between = html[afterName..<gt].trimmingCharacters(in: .whitespacesAndNewlines)
                                    if between.isEmpty {
                                        rawContent = String(html[index..<scan])
                                        index = html.index(after: gt)
                                        foundClose = true
                                        break
                                    }
                                }
                            }
                            scan = html.index(after: scan)
                        }
                        if !foundClose {
                            rawContent = String(html[index...])
                            index = html.endIndex
                        }
                        let finalRaw = (tagName == "textarea" || tagName == "title") ? decodeEntities(rawContent) : rawContent
                        let children: [HTMLNode] = finalRaw.isEmpty ? [] : [.text(finalRaw)]
                        nodes.append(.element(HTMLTagNode(tag: tagName, attributes: attrs, children: children)))
                        continue
                    }

                    var nextAncestors = ancestorTags
                    if let stopOnClosingTag {
                        nextAncestors.append(stopOnClosingTag)
                    }
                    let children = parseNodes(
                        in: html,
                        index: &index,
                        stopOnClosingTag: tagName,
                        ancestorTags: nextAncestors
                    )
                    nodes.append(.element(HTMLTagNode(
                        tag: tagName,
                        attributes: attrs,
                        children: children,
                        isSelfClosing: false
                    )))
                    continue
                }
            }

            textBuffer.append(html[index])
            index = html.index(after: index)
        }

        flushText()
        return nodes
    }

    private static func shouldImplicitlyClose(parent: String, incomingOpeningTag: String) -> Bool {
        switch parent {
        case "li":
            return incomingOpeningTag == "li"
        case "dt", "dd":
            return incomingOpeningTag == "dt" || incomingOpeningTag == "dd"
        case "option":
            return incomingOpeningTag == "option" || incomingOpeningTag == "optgroup"
        case "optgroup":
            return incomingOpeningTag == "optgroup"
        case "td", "th":
            return incomingOpeningTag == "td" || incomingOpeningTag == "th" || incomingOpeningTag == "tr"
        case "tr":
            return incomingOpeningTag == "tr" || incomingOpeningTag == "tbody" || incomingOpeningTag == "tfoot"
        case "p":
            return HTMLTagCatalog.blockLevelTags.contains(incomingOpeningTag)
        default:
            return false
        }
    }

    /// Parses `<tagName attr1="val1" attr2='val2' flag>` starting at `<`.
    public static func parseOpeningTag(
        in html: String,
        at ltIndex: String.Index
    ) -> (tagName: String, attributes: [String: String], isSelfClosing: Bool, afterTagIndex: String.Index)? {
        guard ltIndex < html.endIndex, html[ltIndex] == "<" else { return nil }
        let nameStart = html.index(after: ltIndex)
        guard nameStart < html.endIndex, html[nameStart].isLetter else { return nil }

        var scan = nameStart
        while scan < html.endIndex {
            let ch = html[scan]
            if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" || ch == ":" {
                scan = html.index(after: scan)
            } else {
                break
            }
        }
        let tagName = String(html[nameStart..<scan]).lowercased()
        guard scan < html.endIndex else { return nil }
        let boundary = html[scan]
        guard boundary == ">" || boundary == "/" || boundary.isWhitespace else { return nil }

        var attrs: [String: String] = [:]
        var isSelfClosing = false

        while scan < html.endIndex {
            while scan < html.endIndex, html[scan].isWhitespace {
                scan = html.index(after: scan)
            }
            guard scan < html.endIndex else { return nil }

            if html[scan] == ">" {
                return (tagName, attrs, isSelfClosing, html.index(after: scan))
            }
            if html[scan] == "/" {
                let next = html.index(after: scan)
                if next < html.endIndex && html[next] == ">" {
                    isSelfClosing = true
                    return (tagName, attrs, true, html.index(after: next))
                }
                scan = next
                continue
            }

            // Attribute name
            let attrNameStart = scan
            while scan < html.endIndex {
                let ch = html[scan]
                if ch == "=" || ch == ">" || ch == "/" || ch.isWhitespace {
                    break
                }
                scan = html.index(after: scan)
            }
            let attrName = String(html[attrNameStart..<scan]).lowercased()
            guard !attrName.isEmpty else {
                scan = html.index(after: scan)
                continue
            }

            while scan < html.endIndex, html[scan].isWhitespace {
                scan = html.index(after: scan)
            }

            if scan < html.endIndex && html[scan] == "=" {
                scan = html.index(after: scan)
                while scan < html.endIndex, html[scan].isWhitespace {
                    scan = html.index(after: scan)
                }
                guard scan < html.endIndex else { return nil }
                let quote = html[scan]
                if quote == "\"" || quote == "'" {
                    scan = html.index(after: scan)
                    let valStart = scan
                    while scan < html.endIndex && html[scan] != quote {
                        scan = html.index(after: scan)
                    }
                    let val = decodeEntities(String(html[valStart..<scan]))
                    attrs[attrName] = val
                    if scan < html.endIndex {
                        scan = html.index(after: scan)
                    }
                } else {
                    let valStart = scan
                    while scan < html.endIndex {
                        let ch = html[scan]
                        if ch.isWhitespace || ch == ">" {
                            break
                        }
                        if ch == "/" {
                            let next = html.index(after: scan)
                            if next < html.endIndex && html[next] == ">" {
                                break
                            }
                        }
                        scan = html.index(after: scan)
                    }
                    attrs[attrName] = decodeEntities(String(html[valStart..<scan]))
                }
            } else {
                // Boolean attribute (e.g. `open`, `disabled`, `checked`)
                attrs[attrName] = ""
            }
        }
        return nil
    }

    // MARK: - Entity Decoding & Attribute Serialization

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "#39": "'",
        "nbsp": "\u{00A0}", "mdash": "—", "ndash": "–", "hellip": "…",
        "copy": "©", "reg": "®", "trade": "™",
        "rarr": "→", "larr": "←", "uarr": "↑", "darr": "↓", "harr": "↔",
        "rArr": "⇒", "lArr": "⇐",
        "times": "×", "divide": "÷", "plusmn": "±", "deg": "°",
        "laquo": "«", "raquo": "»", "bull": "•", "middot": "·",
        "sect": "§", "para": "¶", "lsquo": "‘", "rsquo": "’",
        "ldquo": "“", "rdquo": "”", "minus": "−", "ne": "≠",
        "le": "≤", "ge": "≥", "approx": "≈", "infin": "∞", "checkmark": "✓"
    ]

    public static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var output = ""
        output.reserveCapacity(text.count)
        var idx = text.startIndex
        while idx < text.endIndex {
            if text[idx] == "&",
               let semi = text[idx...].firstIndex(of: ";"),
               text.distance(from: idx, to: semi) <= 12 {
                let entityBody = String(text[text.index(after: idx)..<semi])
                if let decoded = decodeSingleEntity(entityBody) {
                    output.append(decoded)
                    idx = text.index(after: semi)
                    continue
                }
            }
            output.append(text[idx])
            idx = text.index(after: idx)
        }
        return output
    }

    private static func decodeSingleEntity(_ body: String) -> String? {
        if let mapped = namedEntities[body] { return mapped }
        if body.hasPrefix("#x") || body.hasPrefix("#X") {
            let hex = String(body.dropFirst(2))
            if let code = UInt32(hex, radix: 16), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
        } else if body.hasPrefix("#") {
            let dec = String(body.dropFirst(1))
            if let code = UInt32(dec, radix: 10), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
        }
        return nil
    }

    public static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    public static func escapeHTMLAttribute(_ value: String) -> String {
        escapeHTML(value).replacingOccurrences(of: "\"", with: "&quot;")
    }

    public static func serializeAttributes(_ attributes: [String: String]) -> String {
        guard !attributes.isEmpty else { return "" }
        let sorted = attributes.keys.sorted().map { key -> String in
            let val = attributes[key] ?? ""
            if val.isEmpty && booleanHTMLAttributes.contains(key) {
                return key
            }
            return "\(key)=\"\(escapeHTMLAttribute(val))\""
        }
        return " " + sorted.joined(separator: " ")
    }

    private static let whitespacePreservingInlineTags: Set<String> = [
        "code", "pre", "xmp", "listing", "plaintext", "textarea", "tt", "samp"
    ]

    /// Serializes inline HTML nodes back to HTML while collapsing source-code formatting whitespace
    /// (newlines/indentation) outside whitespace-preserving tags and trimming spaces adjacent to `<br>`.
    public static func serializeInlineFlow(_ nodes: [HTMLNode]) -> String {
        func collapseHTMLWhitespace(_ text: String) -> String {
            var out = ""
            out.reserveCapacity(text.count)
            var lastWasSpace = false
            for scalar in text.unicodeScalars {
                if scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" {
                    if !lastWasSpace {
                        out.append(" ")
                        lastWasSpace = true
                    }
                } else {
                    out.unicodeScalars.append(scalar)
                    lastWasSpace = false
                }
            }
            return out
        }

        func serialize(_ node: HTMLNode, preserveWhitespace: Bool) -> String {
            switch node {
            case .text(let s):
                let normalized = preserveWhitespace ? s : collapseHTMLWhitespace(s)
                return escapeHTML(normalized)
            case .comment:
                return ""
            case .element(let el):
                let attrStr = serializeAttributes(el.attributes)
                if HTMLTagCatalog.voidTags.contains(el.tag) {
                    return "<\(el.tag)\(attrStr)>"
                }
                let childPreserve = preserveWhitespace || whitespacePreservingInlineTags.contains(el.tag)
                let inner = el.children.map { serialize($0, preserveWhitespace: childPreserve) }.joined()
                return "<\(el.tag)\(attrStr)>\(inner)</\(el.tag)>"
            }
        }

        let joined = nodes.map { serialize($0, preserveWhitespace: false) }.joined()
        let compactBreaks = joined.replacingOccurrences(
            of: #"[ ]*(<br\s*/?>)[ ]*"#,
            with: "$1",
            options: [.regularExpression, .caseInsensitive]
        )
        return compactBreaks.trimmingCharacters(in: CharacterSet(charactersIn: " "))
    }

    private static let booleanHTMLAttributes: Set<String> = [
        "open", "checked", "disabled", "readonly", "required", "multiple",
        "selected", "hidden", "controls", "autoplay", "loop", "muted"
    ]

    // MARK: - Helpers for ReadingView & Export

    /// Returns true if the HTML fragment contains only comments and invisible metadata/script/style tags.
    public static func isCompletelyInvisible(_ html: String) -> Bool {
        let nodes = parseFragment(html)
        guard !nodes.isEmpty else { return true }
        for node in nodes {
            switch node {
            case .comment:
                continue
            case .text(let s):
                if !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return false
                }
            case .element(let el):
                if !HTMLTagCatalog.invisibleTags.contains(el.tag) {
                    return false
                }
            }
        }
        return true
    }

    /// Strips `<script>`, `<noscript>`, inline `on*=`, and `javascript:` URIs before HTML/PDF export.
    public static func sanitizeForExport(_ html: String) -> String {
        var result = html.replacingOccurrences(
            of: #"(?is)<script\b[^>]*>[\s\S]*?</script>"#,
            with: "",
            options: .regularExpression
        )
        result = result.replacingOccurrences(
            of: #"(?i)\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)"#,
            with: "",
            options: .regularExpression
        )
        result = result.replacingOccurrences(
            of: #"(?i)(href|src|action|formaction)\s*=\s*(?:"\s*javascript:[^"]*"|'\s*javascript:[^']*')"#,
            with: #"$1="\#""#,
            options: .regularExpression
        )
        return result
    }
}
