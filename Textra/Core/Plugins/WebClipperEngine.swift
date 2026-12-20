//
//  WebClipperEngine.swift
//  Textra
//
//  Pure-Swift HTML5 DOM parser & converter producing either Pure CommonMark/GFM Markdown
//  or Textra Enhanced Markdown (<details>, > [!CALLOUT], :::tabs, ==highlight==, <kbd>, [progress:], badges).
//

import Foundation

/// External image discovered inside a clipped web page, ready for optional local download.
public nonisolated struct ClippedImageReference: Identifiable, Hashable, Sendable {
    public let id: String
    public let originalURLString: String
    public let altText: String

    public init(id: String? = nil, originalURLString: String, altText: String) {
        self.id = id ?? originalURLString
        self.originalURLString = originalURLString
        self.altText = altText
    }
}

/// Result produced by `WebClipperEngine.convert`.
public nonisolated struct WebClipResult: Equatable, Sendable {
    public let title: String
    public let sourceURL: String?
    public let author: String?
    public let publishedDate: String?
    public let markdown: String
    public let images: [ClippedImageReference]

    public init(
        title: String,
        sourceURL: String?,
        author: String?,
        publishedDate: String?,
        markdown: String,
        images: [ClippedImageReference]
    ) {
        self.title = title
        self.sourceURL = sourceURL
        self.author = author
        self.publishedDate = publishedDate
        self.markdown = markdown
        self.images = images
    }
}

/// Converts raw web HTML into clean Markdown using a self-contained pure-Swift HTML5 tree builder.
public nonisolated enum WebClipperEngine {
    /// Converts raw HTML into either Pure Markdown or Textra-enhanced Markdown.
    public static func convert(
        html: String,
        sourceURL: URL? = nil,
        mode: WebClipperMode = .textraEnhanced,
        includeFrontmatter: Bool = true,
        clippedAt: Date = Date()
    ) -> WebClipResult {
        let root = parseHTML(html)
        let metadata = extractMetadata(from: root, sourceURL: sourceURL)
        pruneBoilerplate(in: root, mode: mode)
        let contentRoot = selectMainContainer(in: root)

        var context = ConversionContext(sourceURL: sourceURL, mode: mode)
        let rawBody = renderChildrenBlocks(of: contentRoot, context: &context)
        let cleanedBody = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)

        var sections: [String] = []
        if includeFrontmatter {
            sections.append(
                buildFrontmatter(
                    title: metadata.title,
                    sourceURL: metadata.canonicalURL ?? sourceURL?.absoluteString,
                    author: metadata.author,
                    published: metadata.publishedDate,
                    clippedAt: clippedAt
                )
            )
        }

        let bodyStartsWithTopHeading = cleanedBody.hasPrefix("# ")
        if !bodyStartsWithTopHeading {
            sections.append("# \(metadata.title)")
        }
        if !cleanedBody.isEmpty {
            sections.append(cleanedBody)
        }

        let joined = sections.joined(separator: "\n\n")
        let linted = MarkdownLinterEngine.lint(
            joined,
            settings: LinterSettings(
                lintOnManualSave: false,
                trimTrailingWhitespace: true,
                preserveTwoSpaceHardBreaks: true,
                collapseMultipleBlankLines: true,
                ensureSingleTrailingNewline: true,
                normalizeHeadingSpacing: true,
                normalizeBulletListMarkers: true,
                alignMarkdownTables: true,
                formatHTMLIndentation: false,
                normalizeFrontmatterTags: false,
                updateModifiedTimestamp: false
            )
        ).formattedText

        return WebClipResult(
            title: metadata.title,
            sourceURL: metadata.canonicalURL ?? sourceURL?.absoluteString,
            author: metadata.author,
            publishedDate: metadata.publishedDate,
            markdown: linted,
            images: context.images
        )
    }

    /// Heuristic detector for thin client-rendered SPA shells that benefit from WKWebView rendering.
    public static func looksLikeEmptySPA(html: String) -> Bool {
        let lower = html.lowercased()
        let spaMarkers = [
            "id=\"root\"", "id='root'",
            "id=\"app\"", "id='app'",
            "id=\"__next\"", "__next_data__",
            "data-reactroot", "ng-app"
        ]
        guard spaMarkers.contains(where: { lower.contains($0) }) else { return false }

        let strippedBody: String = {
            if let bodyRange = lower.range(of: "<body"),
               let closeBody = lower.range(of: "</body>") {
                return String(html[bodyRange.lowerBound..<closeBody.upperBound])
            }
            return html
        }()
        let visibleText = strippedBody
            .replacingOccurrences(of: "<script[\\s\\S]*?</script>", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<style[\\s\\S]*?</style>", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return visibleText.count < 240
    }

    /// Sanitizes an arbitrary web page title into a safe macOS vault filename (without extension).
    public static func sanitizeFilename(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleanedScalars = raw.unicodeScalars.map { scalar -> Character in
            forbidden.contains(scalar) ? " " : Character(scalar)
        }
        let collapsed = String(cleanedScalars)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if collapsed.isEmpty {
            return "Clipped Page"
        }
        if collapsed.count > 80 {
            return String(collapsed.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return collapsed
    }

    /// Rewrites remote image URLs inside Markdown and HTML tags after local asset download.
    public static func rewriteImageURLs(in markdown: String, replacements: [String: String]) -> String {
        var result = markdown
        for (remote, local) in replacements.sorted(by: { $0.key.count > $1.key.count }) {
            result = result.replacingOccurrences(of: "(\(remote))", with: "(\(local))")
            result = result.replacingOccurrences(of: "src=\"\(remote)\"", with: "src=\"\(local)\"")
            result = result.replacingOccurrences(of: "src='\(remote)'", with: "src='\(local)'")
        }
        return result
    }

    // MARK: - Lightweight HTML5 DOM Model

    private final class HTMLElement {
        let tag: String
        var attributes: [String: String]
        var children: [HTMLChild]

        init(tag: String, attributes: [String: String] = [:], children: [HTMLChild] = []) {
            self.tag = tag
            self.attributes = attributes
            self.children = children
        }

        var textContent: String {
            children.map { child in
                switch child {
                case .text(let value): return value
                case .element(let el): return el.textContent
                }
            }.joined()
        }

        func attribute(_ name: String) -> String? {
            attributes[name.lowercased()]
        }
    }

    private enum HTMLChild {
        case text(String)
        case element(HTMLElement)
    }

    private struct PageMetadata {
        var title: String
        var author: String?
        var publishedDate: String?
        var canonicalURL: String?
    }

    private struct ConversionContext {
        let sourceURL: URL?
        let mode: WebClipperMode
        var images: [ClippedImageReference] = []
        var seenImageURLs: Set<String> = []
        var listDepth: Int = 0

        mutating func recordImage(urlString: String, alt: String) {
            guard !urlString.isEmpty, seenImageURLs.insert(urlString).inserted else { return }
            images.append(ClippedImageReference(originalURLString: urlString, altText: alt))
        }
    }

    // MARK: - Tolerant Pure-Swift HTML5 Parser

    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr"
    ]

    private static let rawTextTags: Set<String> = [
        "script", "style", "noscript", "template", "textarea", "title"
    ]

    private static func parseHTML(_ html: String) -> HTMLElement {
        let root = HTMLElement(tag: "document")
        var stack: [HTMLElement] = [root]
        var index = html.startIndex

        while index < html.endIndex {
            guard let lt = html[index...].firstIndex(of: "<") else {
                let tailText = decodeHTMLEntities(String(html[index...]))
                if !tailText.isEmpty {
                    stack[stack.count - 1].children.append(.text(tailText))
                }
                break
            }

            if lt > index {
                let plain = decodeHTMLEntities(String(html[index..<lt]))
                if !plain.isEmpty {
                    stack[stack.count - 1].children.append(.text(plain))
                }
            }

            let afterLT = html.index(after: lt)
            guard afterLT < html.endIndex else { break }

            // Comment <!-- ... -->
            if html[afterLT...].hasPrefix("!--") {
                let searchStart = html.index(afterLT, offsetBy: 3, limitedBy: html.endIndex) ?? html.endIndex
                if let endRange = html[searchStart...].range(of: "-->") {
                    index = endRange.upperBound
                } else {
                    break
                }
                continue
            }

            // Declarations <!DOCTYPE ...> or <?xml ...?>
            let firstChar = html[afterLT]
            if firstChar == "!" || firstChar == "?" {
                if let gt = html[afterLT...].firstIndex(of: ">") {
                    index = html.index(after: gt)
                } else {
                    break
                }
                continue
            }

            // Locate closing `>` outside quotes
            guard let gt = findTagEnd(in: html, from: afterLT) else {
                let literal = decodeHTMLEntities(String(html[lt...]))
                stack[stack.count - 1].children.append(.text(literal))
                break
            }

            let rawTagBody = String(html[afterLT..<gt]).trimmingCharacters(in: .whitespacesAndNewlines)
            index = html.index(after: gt)
            guard !rawTagBody.isEmpty else { continue }

            // Closing tag `</tag>`
            if rawTagBody.hasPrefix("/") {
                let closeName = String(rawTagBody.dropFirst())
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .components(separatedBy: .whitespacesAndNewlines).first?
                    .lowercased() ?? ""
                if !closeName.isEmpty,
                   let matchIdx = stack.lastIndex(where: { $0.tag == closeName }),
                   matchIdx > 0 {
                    stack.removeSubrange(matchIdx..<stack.count)
                }
                continue
            }

            // Self-closing or opening tag
            let isSelfClosing = rawTagBody.hasSuffix("/")
            let cleanedBody = isSelfClosing ? String(rawTagBody.dropLast()) : rawTagBody
            guard let parsed = parseOpeningTagBody(cleanedBody) else { continue }
            let tag = parsed.tag

            applyImplicitAutoClose(forNewTag: tag, stack: &stack)

            let element = HTMLElement(tag: tag, attributes: parsed.attributes)
            stack[stack.count - 1].children.append(.element(element))

            if isSelfClosing || voidTags.contains(tag) {
                continue
            }

            // Raw-text tags (`<script>`, `<style>`, `<title>`, `<textarea>`, etc.)
            if rawTextTags.contains(tag) {
                if let closeRange = html[index...].range(of: "</\(tag)", options: [.caseInsensitive]) {
                    let rawSlice = String(html[index..<closeRange.lowerBound])
                    let content: String = (tag == "title" || tag == "textarea")
                        ? decodeHTMLEntities(rawSlice)
                        : rawSlice
                    if !content.isEmpty {
                        element.children.append(.text(content))
                    }
                    if let closeGT = html[closeRange.upperBound...].firstIndex(of: ">") {
                        index = html.index(after: closeGT)
                    } else {
                        index = html.endIndex
                    }
                } else {
                    let rawSlice = String(html[index...])
                    if !rawSlice.isEmpty {
                        element.children.append(.text(rawSlice))
                    }
                    index = html.endIndex
                }
                continue
            }

            stack.append(element)
        }

        return root
    }

    private static func findTagEnd(in html: String, from start: String.Index) -> String.Index? {
        var quote: Character?
        var idx = start
        while idx < html.endIndex {
            let ch = html[idx]
            if let q = quote {
                if ch == q { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == ">" {
                return idx
            }
            idx = html.index(after: idx)
        }
        return nil
    }

    private static func parseOpeningTagBody(_ body: String) -> (tag: String, attributes: [String: String])? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var idx = trimmed.startIndex
        while idx < trimmed.endIndex && !trimmed[idx].isWhitespace {
            idx = trimmed.index(after: idx)
        }
        let tag = String(trimmed[..<idx]).lowercased()
        guard !tag.isEmpty else { return nil }

        var attributes: [String: String] = [:]
        while idx < trimmed.endIndex {
            while idx < trimmed.endIndex && trimmed[idx].isWhitespace {
                idx = trimmed.index(after: idx)
            }
            guard idx < trimmed.endIndex else { break }

            let nameStart = idx
            while idx < trimmed.endIndex && !trimmed[idx].isWhitespace && trimmed[idx] != "=" {
                idx = trimmed.index(after: idx)
            }
            let attrName = String(trimmed[nameStart..<idx]).lowercased()
            guard !attrName.isEmpty else {
                idx = trimmed.index(after: idx)
                continue
            }

            while idx < trimmed.endIndex && trimmed[idx].isWhitespace {
                idx = trimmed.index(after: idx)
            }

            var attrValue = ""
            if idx < trimmed.endIndex && trimmed[idx] == "=" {
                idx = trimmed.index(after: idx)
                while idx < trimmed.endIndex && trimmed[idx].isWhitespace {
                    idx = trimmed.index(after: idx)
                }
                if idx < trimmed.endIndex {
                    let ch = trimmed[idx]
                    if ch == "\"" || ch == "'" {
                        idx = trimmed.index(after: idx)
                        let valStart = idx
                        while idx < trimmed.endIndex && trimmed[idx] != ch {
                            idx = trimmed.index(after: idx)
                        }
                        attrValue = decodeHTMLEntities(String(trimmed[valStart..<idx]))
                        if idx < trimmed.endIndex {
                            idx = trimmed.index(after: idx)
                        }
                    } else {
                        let valStart = idx
                        while idx < trimmed.endIndex && !trimmed[idx].isWhitespace {
                            idx = trimmed.index(after: idx)
                        }
                        attrValue = decodeHTMLEntities(String(trimmed[valStart..<idx]))
                    }
                }
            }
            attributes[attrName] = attrValue
        }

        return (tag, attributes)
    }

    private static func applyImplicitAutoClose(forNewTag tag: String, stack: inout [HTMLElement]) {
        guard stack.count > 1 else { return }
        switch tag {
        case "p", "div", "section", "article", "main", "ul", "ol", "table", "blockquote", "pre",
             "h1", "h2", "h3", "h4", "h5", "h6", "hr", "details", "figure":
            if stack.last?.tag == "p" {
                stack.removeLast()
            }
        case "li":
            while stack.count > 1 {
                let topTag = stack[stack.count - 1].tag
                if topTag == "ul" || topTag == "ol" { break }
                if topTag == "li" {
                    stack.removeLast()
                    break
                }
                if topTag == "p" {
                    stack.removeLast()
                } else {
                    break
                }
            }
        case "dt", "dd":
            if let lastTag = stack.last?.tag, lastTag == "dt" || lastTag == "dd" {
                stack.removeLast()
            }
        case "td", "th":
            while stack.count > 1 {
                let topTag = stack[stack.count - 1].tag
                if topTag == "tr" || topTag == "table" { break }
                if topTag == "td" || topTag == "th" {
                    stack.removeLast()
                    break
                }
                if topTag == "p" {
                    stack.removeLast()
                } else {
                    break
                }
            }
        case "tr":
            while stack.count > 1 {
                let topTag = stack[stack.count - 1].tag
                if topTag == "table" || topTag == "thead" || topTag == "tbody" || topTag == "tfoot" { break }
                if topTag == "tr" {
                    stack.removeLast()
                    break
                }
                if topTag == "td" || topTag == "th" || topTag == "p" {
                    stack.removeLast()
                } else {
                    break
                }
            }
        default:
            break
        }
    }

    private static let namedEntities: [String: String] = [
        "amp": "&",
        "lt": "<",
        "gt": ">",
        "quot": "\"",
        "apos": "'",
        "#39": "'",
        "nbsp": " ",
        "mdash": "—",
        "ndash": "–",
        "hellip": "…",
        "laquo": "«",
        "raquo": "»",
        "copy": "©",
        "reg": "®",
        "trade": "™",
        "times": "×",
        "rarr": "→",
        "larr": "←",
        "lsquo": "‘",
        "rsquo": "’",
        "ldquo": "“",
        "rdquo": "”"
    ]

    private static func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        var idx = text.startIndex
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "&", let semi = text[idx...].firstIndex(of: ";") {
                let dist = text.distance(from: idx, to: semi)
                if dist > 1 && dist <= 12 {
                    let entityName = String(text[text.index(after: idx)..<semi])
                    if let replacement = resolveEntity(entityName) {
                        result += replacement
                        idx = text.index(after: semi)
                        continue
                    }
                }
            }
            result.append(ch)
            idx = text.index(after: idx)
        }
        return result
    }

    private static func resolveEntity(_ entity: String) -> String? {
        if let named = namedEntities[entity.lowercased()] {
            return named
        }
        if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
            let hex = String(entity.dropFirst(2))
            if let code = UInt32(hex, radix: 16), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
        } else if entity.hasPrefix("#") {
            let dec = String(entity.dropFirst())
            if let code = UInt32(dec, radix: 10), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
        }
        return nil
    }

    // MARK: - Metadata Extraction

    private static func extractMetadata(from root: HTMLElement, sourceURL: URL?) -> PageMetadata {
        var ogTitle: String?
        var htmlTitle: String?
        var firstH1: String?
        var author: String?
        var published: String?
        var canonical: String?

        walkElements(in: root) { element in
            switch element.tag {
            case "title":
                let text = collapseWhitespace(element.textContent)
                if !text.isEmpty && htmlTitle == nil {
                    htmlTitle = text
                }
            case "h1":
                let text = collapseWhitespace(element.textContent)
                if !text.isEmpty && firstH1 == nil {
                    firstH1 = text
                }
            case "meta":
                let prop = (element.attribute("property") ?? "").lowercased()
                let name = (element.attribute("name") ?? "").lowercased()
                let content = collapseWhitespace(element.attribute("content") ?? "")
                guard !content.isEmpty else { break }

                if prop == "og:title" || name == "twitter:title" {
                    ogTitle = ogTitle ?? content
                } else if name == "author" || prop == "article:author" {
                    author = author ?? content
                } else if prop == "article:published_time" || name == "date" || name == "pubdate" {
                    published = published ?? content
                }
            case "link":
                let rel = (element.attribute("rel") ?? "").lowercased()
                if rel == "canonical", let href = element.attribute("href"), !href.isEmpty {
                    canonical = resolveURLString(href, against: sourceURL)
                }
            case "time":
                if published == nil, let dt = element.attribute("datetime"), !dt.isEmpty {
                    published = dt
                }
            default:
                break
            }
        }

        let resolvedTitle = [ogTitle, firstH1, htmlTitle, sourceURL?.host]
            .compactMap { $0 }
            .first(where: { !$0.isEmpty }) ?? "Clipped Page"

        return PageMetadata(
            title: resolvedTitle,
            author: author,
            publishedDate: published,
            canonicalURL: canonical
        )
    }

    // MARK: - Boilerplate Pruning & Readability Selection

    private static let droppedTags: Set<String> = [
        "script", "style", "noscript", "template", "svg", "iframe",
        "nav", "footer", "form"
    ]

    private static let richHTMLDroppedTags: Set<String> = [
        "script", "style", "noscript", "template", "nav", "footer"
    ]

    private static let noiseTokens: [String] = [
        "cookie", "consent", "newsletter", "subscribe-banner",
        "breadcrumb", "share-buttons", "social-share", "advertisement",
        "ad-container", "promo-banner", "related-posts", "comments-section",
        "table-of-contents", "on-this-page"
    ]

    private static let sidebarAsideTokens: [String] = [
        "sidebar", "toc", "related", "promo", "navigation", "menu", "banner", "drawer", "rail"
    ]

    private static func pruneBoilerplate(in element: HTMLElement, mode: WebClipperMode) {
        let excludedTags = mode == .richHTML ? richHTMLDroppedTags : droppedTags
        element.children = element.children.compactMap { child in
            guard case .element(let childElem) = child else { return child }
            if excludedTags.contains(childElem.tag) || hasHiddenOrNoiseMarker(childElem, parent: element) {
                return nil
            }
            if mode == .richHTML && childElem.tag == "svg" && isTinyDecorativeSVG(childElem) {
                return nil
            }
            pruneBoilerplate(in: childElem, mode: mode)
            return .element(childElem)
        }
    }

    private static func isTinyDecorativeSVG(_ svg: HTMLElement) -> Bool {
        func parseDim(_ raw: String?) -> Double? {
            guard let raw else { return nil }
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "px", with: "", options: .caseInsensitive)
            return Double(cleaned)
        }
        if let w = parseDim(svg.attribute("width")), let h = parseDim(svg.attribute("height")), w < 24 && h < 24 {
            return true
        }
        return false
    }

    private static func hasHiddenOrNoiseMarker(_ element: HTMLElement, parent: HTMLElement) -> Bool {
        if element.tag == "body" || element.tag == "html" || element.tag == "article" || element.tag == "main" {
            return false
        }
        if element.attribute("hidden") != nil || element.attribute("aria-hidden")?.lowercased() == "true" {
            return true
        }

        // Keep interactive tab buttons inside tablist containers so :::tabs can read their titles.
        if element.tag == "button" {
            let role = (element.attribute("role") ?? "").lowercased()
            let parentRole = (parent.attribute("role") ?? "").lowercased()
            let parentCls = (parent.attribute("class") ?? "").lowercased()
            let isTabButton = role == "tab"
                || parentRole == "tablist"
                || parentCls.contains("tab-buttons")
                || parentCls.contains("tabs-nav")
            return !isTabButton
        }

        // Preserve <aside> callouts (e.g. Apple DocC `<aside class="note">`), drop sidebar chrome <aside>.
        if detectCalloutType(on: element) != nil {
            return false
        }

        let classAndID = ((element.attribute("class") ?? "") + " " + (element.attribute("id") ?? "")).lowercased()
        let role = (element.attribute("role") ?? "").lowercased()
        if role == "navigation" || role == "banner" || role == "contentinfo" {
            return true
        }
        if element.tag == "aside" {
            if role == "complementary" || sidebarAsideTokens.contains(where: { classAndID.contains($0) }) {
                return true
            }
            // Keep content <aside> blocks inside articles if they don't look like sidebars.
            return false
        }
        return noiseTokens.contains(where: { classAndID.contains($0) })
    }

    private static func selectMainContainer(in root: HTMLElement) -> HTMLElement {
        let body = firstDescendant(named: "body", in: root) ?? root

        if let article = bestCandidate(amongTags: ["article"], in: body) {
            return article
        }
        if let main = bestCandidate(amongTags: ["main"], in: body) {
            return main
        }

        var roleMain: HTMLElement?
        walkElements(in: body) { el in
            if roleMain == nil && el.attribute("role")?.lowercased() == "main" {
                roleMain = el
            }
        }
        if let roleMain {
            return roleMain
        }

        if let bestSection = bestScoredContainer(in: body) {
            return bestSection
        }
        return body
    }

    private static func bestCandidate(amongTags tags: Set<String>, in root: HTMLElement) -> HTMLElement? {
        var candidates: [(element: HTMLElement, score: Int)] = []
        walkElements(in: root) { el in
            if tags.contains(el.tag) {
                let score = readabilityScore(for: el)
                if score > 20 {
                    candidates.append((el, score))
                }
            }
        }
        return candidates.max(by: { $0.score < $1.score })?.element
    }

    private static func bestScoredContainer(in body: HTMLElement) -> HTMLElement? {
        var best: (element: HTMLElement, score: Int)?
        walkElements(in: body) { el in
            guard el.tag == "div" || el.tag == "section" else { return }
            let score = readabilityScore(for: el)
            if score > 160 && (best == nil || score > best!.score) {
                best = (el, score)
            }
        }
        return best?.element
    }

    private static func readabilityScore(for element: HTMLElement) -> Int {
        let totalChars = collapseWhitespace(element.textContent).count
        guard totalChars > 0 else { return 0 }

        var paragraphCount = 0
        var linkChars = 0
        walkElements(in: element) { child in
            if child.tag == "p" {
                paragraphCount += 1
            } else if child.tag == "a" {
                linkChars += collapseWhitespace(child.textContent).count
            }
        }
        let nonLinkChars = max(0, totalChars - linkChars)
        return nonLinkChars + paragraphCount * 45 - (linkChars / 2)
    }

    // MARK: - Recursive Block Rendering

    private static func renderChildrenBlocks(of element: HTMLElement, context: inout ConversionContext) -> String {
        var blocks: [String] = []
        var inlineAccumulator = ""

        func flushInlineAccumulator() {
            let trimmed = collapseInlineBlockWhitespace(inlineAccumulator)
            if !trimmed.isEmpty {
                blocks.append(trimmed)
            }
            inlineAccumulator = ""
        }

        for child in element.children {
            switch child {
            case .text(let text):
                inlineAccumulator += text
            case .element(let childElem):
                if isBlockElement(element: childElem) {
                    flushInlineAccumulator()
                    let rendered = renderBlock(childElem, context: &context)
                    if !rendered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        blocks.append(rendered)
                    }
                } else {
                    inlineAccumulator += renderInline(childElem, context: &context)
                }
            }
        }
        flushInlineAccumulator()

        return blocks.joined(separator: "\n\n")
    }

    private static func isBlockElement(element: HTMLElement) -> Bool {
        let blockTags: Set<String> = [
            "html", "body",
            "h1", "h2", "h3", "h4", "h5", "h6",
            "p", "div", "section", "article", "main", "header", "aside",
            "blockquote", "pre", "ul", "ol", "table", "hr",
            "details", "dialog", "multicol", "figure", "figcaption", "dl", "dt", "dd",
            "picture", "video", "audio", "svg", "math", "iframe"
        ]
        if blockTags.contains(element.tag) { return true }
        if detectCalloutType(on: element) != nil { return true }
        let role = (element.attribute("role") ?? "").lowercased()
        return role == "tablist" || role == "tabpanel" || role == "alert" || role == "note"
    }

    private static func renderBlock(_ element: HTMLElement, context: inout ConversionContext) -> String {
        if let tabsMarkdown = tryRenderTabsContainer(element, context: &context) {
            return tabsMarkdown
        }

        if let columnsMarkdown = tryRenderColumnsContainer(element, context: &context) {
            return columnsMarkdown
        }

        if let calloutType = detectCalloutType(on: element) {
            let (customTitle, bodyChildren) = splitCalloutTitleAndBodyChildren(element, context: &context)
            let tempBodyContainer = HTMLElement(tag: "div", children: bodyChildren)
            let inner = renderChildrenBlocks(of: tempBodyContainer, context: &context)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !inner.isEmpty || (customTitle?.isEmpty == false) else { return "" }
            let quotedBody = inner
                .components(separatedBy: "\n")
                .map { $0.isEmpty ? ">" : "> \($0)" }
                .joined(separator: "\n")

            if context.mode == .textraEnhanced || context.mode == .richHTML {
                let headerLine: String
                if let customTitle, !customTitle.isEmpty,
                   customTitle.compare(calloutType, options: .caseInsensitive) != .orderedSame {
                    headerLine = "> [!\(calloutType)] \(customTitle)"
                } else {
                    headerLine = "> [!\(calloutType)]"
                }
                return quotedBody.isEmpty ? headerLine : "\(headerLine)\n\(quotedBody)"
            } else {
                let titleLabel = (customTitle?.isEmpty == false ? customTitle! : calloutType.capitalized)
                let prefix = "> **\(titleLabel):**"
                return quotedBody.isEmpty ? prefix : "\(prefix)\n\(quotedBody)"
            }
        }

        switch element.tag {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(String(element.tag.dropFirst())) ?? 1
            let text = collapseInlineBlockWhitespace(renderChildrenInlines(of: element, context: &context))
            guard !text.isEmpty else { return "" }
            return "\(String(repeating: "#", count: level)) \(text)"

        case "p":
            return collapseInlineBlockWhitespace(renderChildrenInlines(of: element, context: &context))

        case "hr":
            return "---"

        case "pre":
            return renderCodeBlock(element)

        case "blockquote", "aside":
            let inner = renderChildrenBlocks(of: element, context: &context)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !inner.isEmpty else { return "" }
            return inner
                .components(separatedBy: "\n")
                .map { $0.isEmpty ? ">" : "> \($0)" }
                .joined(separator: "\n")

        case "picture":
            if let img = firstDescendant(named: "img", in: element) {
                return renderInline(img, context: &context)
            }
            if let source = firstDescendant(named: "source", in: element),
               let rawSrc = source.attribute("srcset")?.components(separatedBy: ",").first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .whitespaces).first,
               !rawSrc.isEmpty {
                let resolved = resolveURLString(rawSrc, against: context.sourceURL)
                context.recordImage(urlString: resolved, alt: "")
                return "![](\(resolved))"
            }
            return renderChildrenBlocks(of: element, context: &context)

        case "video", "audio":
            let rawSrc = element.attribute("src")
                ?? firstDescendant(named: "source", in: element)?.attribute("src")
            if context.mode == .richHTML, let rawSrc, !rawSrc.isEmpty {
                let resolved = resolveURLString(rawSrc, against: context.sourceURL)
                var attrs = " controls src=\"\(HTMLDocumentParser.escapeHTML(resolved))\""
                if element.tag == "video", let poster = element.attribute("poster"), !poster.isEmpty {
                    let resolvedPoster = resolveURLString(poster, against: context.sourceURL)
                    attrs += " poster=\"\(HTMLDocumentParser.escapeHTML(resolvedPoster))\""
                }
                return "<\(element.tag)\(attrs)></\(element.tag)>"
            }
            if let rawSrc, !rawSrc.isEmpty {
                let resolved = resolveURLString(rawSrc, against: context.sourceURL)
                let label = element.tag == "video" ? "Video" : "Audio"
                return "[\(label)](\(resolved))"
            }
            return ""

        case "iframe":
            guard context.mode == .richHTML,
                  let rawSrc = element.attribute("src")?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawSrc.isEmpty else {
                return ""
            }
            let resolved = resolveURLString(rawSrc, against: context.sourceURL)
            let lower = resolved.lowercased()
            guard lower.hasPrefix("https://") || lower.hasPrefix("http://") else { return "" }
            return "<iframe src=\"\(HTMLDocumentParser.escapeHTML(resolved))\"></iframe>"

        case "svg", "math":
            guard context.mode == .richHTML else { return "" }
            return serializeSanitizedHTML(element, context: &context)

        case "ul":
            return renderList(element, ordered: false, context: &context)

        case "ol":
            return renderList(element, ordered: true, context: &context)

        case "table":
            if context.mode == .richHTML && shouldPreserveRichHTMLTable(element) {
                return serializeSanitizedHTML(element, context: &context)
            }
            return renderTable(element, context: &context)

        case "details":
            return renderDetailsBlock(element, context: &context)

        case "dialog":
            if context.mode == .richHTML {
                return serializeSanitizedHTML(element, context: &context)
            }
            return renderChildrenBlocks(of: element, context: &context)

        case "figure":
            if context.mode == .richHTML {
                return serializeSanitizedHTML(element, context: &context)
            }
            return renderChildrenBlocks(of: element, context: &context)

        case "figcaption":
            let caption = collapseInlineBlockWhitespace(renderChildrenInlines(of: element, context: &context))
            return caption.isEmpty ? "" : "*\(caption)*"

        case "dl":
            if context.mode == .richHTML {
                return renderDefinitionListHTML(element, context: &context)
            }
            return renderChildrenBlocks(of: element, context: &context)

        case "dt":
            let term = collapseInlineBlockWhitespace(renderChildrenInlines(of: element, context: &context))
            return term.isEmpty ? "" : "**\(term)**"

        case "dd":
            let def = collapseInlineBlockWhitespace(renderChildrenInlines(of: element, context: &context))
            return def.isEmpty ? "" : ": \(def)"

        default:
            return renderChildrenBlocks(of: element, context: &context)
        }
    }

    private static func renderCodeBlock(_ preElement: HTMLElement) -> String {
        var language = extractCodeLanguage(from: preElement) ?? ""
        var codeTarget = preElement
        if let codeChild = firstDirectChild(named: "code", in: preElement) {
            codeTarget = codeChild
            if language.isEmpty {
                language = extractCodeLanguage(from: codeChild) ?? ""
            }
        }
        let rawCode = extractPreformattedText(from: codeTarget)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
        guard !rawCode.isEmpty else { return "" }
        let fence = rawCode.contains("```") ? "~~~~" : "```"
        return "\(fence)\(language)\n\(rawCode)\n\(fence)"
    }

    private static func extractCodeLanguage(from element: HTMLElement) -> String? {
        let cls = element.attribute("class") ?? ""
        for token in cls.components(separatedBy: .whitespaces) {
            let lower = token.lowercased()
            if lower.hasPrefix("language-") {
                return String(lower.dropFirst("language-".count))
            }
            if lower.hasPrefix("lang-") {
                return String(lower.dropFirst("lang-".count))
            }
            if lower.hasPrefix("brush:") {
                return String(lower.dropFirst("brush:".count))
            }
        }
        if let dataLang = element.attribute("data-lang"), !dataLang.isEmpty {
            return dataLang.lowercased()
        }
        return nil
    }

    private static func extractPreformattedText(from element: HTMLElement) -> String {
        element.children.map { child in
            switch child {
            case .text(let s):
                return s
            case .element(let el):
                return el.tag == "br" ? "\n" : extractPreformattedText(from: el)
            }
        }.joined()
    }

    private static func renderList(_ listElement: HTMLElement, ordered: Bool, context: inout ConversionContext) -> String {
        let listItems = listElement.children.compactMap { child -> HTMLElement? in
            if case .element(let el) = child, el.tag == "li" { return el }
            return nil
        }
        guard !listItems.isEmpty else { return "" }

        let indent = String(repeating: "  ", count: context.listDepth)
        var lines: [String] = []
        var number = Int(listElement.attribute("start") ?? "1") ?? 1

        for li in listItems {
            var inlineText = ""
            var nestedLists: [String] = []
            var checkboxPrefix: String?

            for child in li.children {
                switch child {
                case .text(let s):
                    inlineText += s
                case .element(let childElem):
                    if childElem.tag == "input", childElem.attribute("type")?.lowercased() == "checkbox" {
                        let isChecked = childElem.attribute("checked") != nil
                        checkboxPrefix = isChecked ? "[x] " : "[ ] "
                    } else if childElem.tag == "ul" {
                        context.listDepth += 1
                        let nested = renderList(childElem, ordered: false, context: &context)
                        context.listDepth -= 1
                        if !nested.isEmpty { nestedLists.append(nested) }
                    } else if childElem.tag == "ol" {
                        context.listDepth += 1
                        let nested = renderList(childElem, ordered: true, context: &context)
                        context.listDepth -= 1
                        if !nested.isEmpty { nestedLists.append(nested) }
                    } else if childElem.tag == "p" {
                        let pText = collapseInlineBlockWhitespace(renderChildrenInlines(of: childElem, context: &context))
                        if !pText.isEmpty {
                            if !inlineText.isEmpty { inlineText += " " }
                            inlineText += pText
                        }
                    } else {
                        inlineText += renderInline(childElem, context: &context)
                    }
                }
            }

            let cleanedItemText = collapseInlineBlockWhitespace(inlineText)
            let marker = ordered ? "\(number). " : "- "
            if ordered { number += 1 }
            let prefix = checkboxPrefix ?? ""
            if !cleanedItemText.isEmpty || !prefix.isEmpty {
                lines.append("\(indent)\(marker)\(prefix)\(cleanedItemText)")
            }
            for nested in nestedLists {
                lines.append(nested)
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func renderTable(_ tableElement: HTMLElement, context: inout ConversionContext) -> String {
        var rows: [HTMLElement] = []
        collectElements(named: "tr", in: tableElement, into: &rows)
        guard !rows.isEmpty else { return "" }

        var matrix: [[String]] = []
        for row in rows {
            let cells = row.children.compactMap { child -> HTMLElement? in
                if case .element(let el) = child, el.tag == "th" || el.tag == "td" { return el }
                return nil
            }
            guard !cells.isEmpty else { continue }
            let rowStrings = cells.map { cell -> String in
                let raw = collapseInlineBlockWhitespace(renderChildrenInlines(of: cell, context: &context))
                return raw.replacingOccurrences(of: "|", with: "\\|")
            }
            matrix.append(rowStrings)
        }
        guard !matrix.isEmpty else { return "" }

        let columnCount = matrix.map(\.count).max() ?? 1
        let normalized = matrix.map { row -> [String] in
            row.count == columnCount ? row : row + Array(repeating: "", count: columnCount - row.count)
        }

        let header = normalized[0]
        let separator = Array(repeating: "---", count: columnCount)
        var mdLines: [String] = []
        mdLines.append("| " + header.joined(separator: " | ") + " |")
        mdLines.append("| " + separator.joined(separator: " | ") + " |")
        for bodyRow in normalized.dropFirst() {
            mdLines.append("| " + bodyRow.joined(separator: " | ") + " |")
        }
        return mdLines.joined(separator: "\n")
    }

    private static func renderDetailsBlock(_ element: HTMLElement, context: inout ConversionContext) -> String {
        let summaryElem = firstDirectChild(named: "summary", in: element)
        let summaryText = collapseInlineBlockWhitespace(
            summaryElem.map { renderChildrenInlines(of: $0, context: &context) } ?? "Details"
        )

        var bodyParts: [String] = []
        for child in element.children {
            switch child {
            case .text(let s):
                let t = collapseInlineBlockWhitespace(s)
                if !t.isEmpty { bodyParts.append(t) }
            case .element(let el):
                if el.tag == "summary" { continue }
                let part = isBlockElement(element: el)
                    ? renderBlock(el, context: &context)
                    : collapseInlineBlockWhitespace(renderInline(el, context: &context))
                if !part.isEmpty { bodyParts.append(part) }
            }
        }
        let body = bodyParts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)

        if context.mode == .textraEnhanced || context.mode == .richHTML {
            return "<details>\n<summary>\(summaryText)</summary>\n\n\(body)\n</details>"
        } else {
            return body.isEmpty ? "**\(summaryText)**" : "**\(summaryText)**\n\n\(body)"
        }
    }

    private static func tryRenderTabsContainer(_ element: HTMLElement, context: inout ConversionContext) -> String? {
        guard context.mode == .textraEnhanced || context.mode == .richHTML else { return nil }
        let directElems = element.children.compactMap { child -> HTMLElement? in
            if case .element(let el) = child { return el }
            return nil
        }
        guard !directElems.isEmpty else { return nil }

        var tabTitles: [String] = []
        var tabPanels: [HTMLElement] = []

        for child in directElems {
            let role = (child.attribute("role") ?? "").lowercased()
            let cls = (child.attribute("class") ?? "").lowercased()
            if role == "tablist" || cls.contains("tab-buttons") || cls.contains("tabs-nav") {
                walkElements(in: child) { item in
                    let itemRole = (item.attribute("role") ?? "").lowercased()
                    if itemRole == "tab" || item.tag == "button" || item.tag == "li" || item.tag == "a" {
                        let title = collapseWhitespace(item.textContent)
                        if !title.isEmpty && !tabTitles.contains(title) {
                            tabTitles.append(title)
                        }
                    }
                }
            } else if role == "tabpanel" || cls.contains("tab-panel") || cls.contains("tab-pane") {
                tabPanels.append(child)
            }
        }

        if tabPanels.isEmpty && !tabTitles.isEmpty {
            walkElements(in: element) { candidate in
                let role = (candidate.attribute("role") ?? "").lowercased()
                let cls = (candidate.attribute("class") ?? "").lowercased()
                if role == "tabpanel" || cls.contains("tab-panel") || cls.contains("tab-pane") {
                    tabPanels.append(candidate)
                }
            }
        }

        guard !tabTitles.isEmpty, tabTitles.count == tabPanels.count else {
            return nil
        }

        var output = ":::tabs\n"
        for (idx, panel) in tabPanels.enumerated() {
            let title = tabTitles[idx]
            let content = renderChildrenBlocks(of: panel, context: &context)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            output += "@tab \(title)\n\(content)\n\n"
        }
        output += ":::"
        return output
    }

    private static func tryRenderColumnsContainer(_ element: HTMLElement, context: inout ConversionContext) -> String? {
        guard context.mode == .textraEnhanced,
              element.tag == "div" || element.tag == "section" else {
            return nil
        }
        let classTokens = Set((element.attribute("class") ?? "").lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init))
        let hasColumnsHint = classTokens.contains("columns")
            || classTokens.contains("two-columns")
            || classTokens.contains("grid-2")
            || element.attribute("data-columns") != nil
        guard hasColumnsHint else { return nil }

        let directElems = element.children.compactMap { child -> HTMLElement? in
            if case .element(let el) = child { return el }
            return nil
        }
        guard (2...3).contains(directElems.count) else { return nil }
        let renderedCols = directElems
            .map { renderChildrenBlocks(of: $0, context: &context).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard renderedCols.count >= 2 else { return nil }
        return ":::columns\n" + renderedCols.joined(separator: "\n|||\n") + "\n:::"
    }

    private static func splitCalloutTitleAndBodyChildren(
        _ element: HTMLElement,
        context: inout ConversionContext
    ) -> (title: String?, bodyChildren: [HTMLChild]) {
        guard let firstElemIdx = element.children.firstIndex(where: { child in
            if case .element = child { return true }
            if case .text(let s) = child {
                return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return false
        }) else {
            return (nil, element.children)
        }

        if case .element(let firstEl) = element.children[firstElemIdx] {
            let cls = (firstEl.attribute("class") ?? "").lowercased()
            let tokens = Set(cls.split(whereSeparator: { $0.isWhitespace }).map(String.init))
            let isTitleTag = firstEl.tag == "header"
                || firstEl.tag == "h4" || firstEl.tag == "h5" || firstEl.tag == "h6"
                || tokens.contains("label")
                || cls.contains("callout-title")
                || cls.contains("admonition-title")
                || cls.contains("admonitionheading")
                || cls.contains("admonition-heading")
                || cls.contains("markdown-alert-title")
                || cls.contains("custom-block-title")

            if isTitleTag {
                let titleText = collapseWhitespace(firstEl.textContent)
                var remaining = element.children
                remaining.remove(at: firstElemIdx)
                return (titleText.isEmpty ? nil : titleText, remaining)
            }
        }
        return (nil, element.children)
    }

    private static func detectCalloutType(on element: HTMLElement) -> String? {
        guard element.tag == "aside" || element.tag == "div" || element.tag == "section" || element.tag == "blockquote" else {
            return nil
        }

        if let dataCallout = element.attribute("data-callout")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !dataCallout.isEmpty {
            return normalizedCalloutName(dataCallout)
        }

        let cls = (element.attribute("class") ?? "").lowercased()
        let tokens = Set(cls.split(whereSeparator: { $0.isWhitespace }).map(String.init))
        let role = (element.attribute("role") ?? "").lowercased()
        let ariaLabel = (element.attribute("aria-label") ?? "").lowercased()

        // Apple DocC, GitHub Alerts, Docusaurus, VitePress, Sphinx, MkDocs, Bootstrap alerts.
        let substringMap: [(pattern: String, callout: String)] = [
            ("markdown-alert-note", "NOTE"),
            ("markdown-alert-tip", "TIP"),
            ("markdown-alert-important", "IMPORTANT"),
            ("markdown-alert-warning", "WARNING"),
            ("markdown-alert-caution", "CAUTION"),
            ("admonition-note", "NOTE"),
            ("theme-admonition-note", "NOTE"),
            ("admonition-info", "INFO"),
            ("theme-admonition-info", "INFO"),
            ("admonition-tip", "TIP"),
            ("theme-admonition-tip", "TIP"),
            ("admonition-warning", "WARNING"),
            ("theme-admonition-warning", "WARNING"),
            ("admonition-caution", "CAUTION"),
            ("theme-admonition-caution", "CAUTION"),
            ("admonition-danger", "DANGER"),
            ("theme-admonition-danger", "DANGER"),
            ("callout-note", "NOTE"),
            ("callout-info", "INFO"),
            ("callout-tip", "TIP"),
            ("callout-warning", "WARNING"),
            ("callout-danger", "DANGER"),
            ("callout-important", "IMPORTANT"),
            ("alert-info", "INFO"),
            ("alert-success", "SUCCESS"),
            ("alert-warning", "WARNING"),
            ("alert-danger", "DANGER")
        ]
        for entry in substringMap where cls.contains(entry.pattern) {
            return entry.callout
        }

        let exactTokenMap: [(token: String, callout: String)] = [
            ("note", "NOTE"),
            ("important", "IMPORTANT"),
            ("warning", "WARNING"),
            ("caution", "CAUTION"),
            ("danger", "DANGER"),
            ("tip", "TIP"),
            ("hint", "TIP"),
            ("experiment", "EXAMPLE"),
            ("example", "EXAMPLE"),
            ("deprecated", "WARNING"),
            ("attention", "WARNING"),
            ("info", "INFO"),
            ("seealso", "INFO"),
            ("question", "QUESTION"),
            ("faq", "QUESTION"),
            ("success", "SUCCESS"),
            ("bug", "BUG"),
            ("todo", "TODO"),
            ("abstract", "ABSTRACT"),
            ("summary", "ABSTRACT")
        ]
        for entry in exactTokenMap where tokens.contains(entry.token) {
            return entry.callout
        }

        if element.tag == "aside" {
            for entry in exactTokenMap where ariaLabel == entry.token || ariaLabel.hasPrefix("\(entry.token) ") {
                return entry.callout
            }
        }

        if role == "note" { return "NOTE" }
        if role == "alert" { return "WARNING" }
        if tokens.contains("admonition") || tokens.contains("callout") || tokens.contains("custom-block") || tokens.contains("theme-admonition") {
            return "NOTE"
        }
        return nil
    }

    private static func normalizedCalloutName(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return cleaned.isEmpty ? "NOTE" : cleaned
    }

    // MARK: - Inline Rendering

    private static func renderChildrenInlines(of element: HTMLElement, context: inout ConversionContext) -> String {
        element.children.map { child in
            switch child {
            case .text(let s):
                return s
            case .element(let el):
                return renderInline(el, context: &context)
            }
        }.joined()
    }

    private static func renderInline(_ element: HTMLElement, context: inout ConversionContext) -> String {
        let excludedTags = context.mode == .richHTML ? richHTMLDroppedTags : droppedTags
        if excludedTags.contains(element.tag) { return "" }

        switch element.tag {
        case "br":
            return context.mode == .richHTML ? "<br>" : "  \n"

        case "wbr":
            return context.mode == .richHTML ? "<wbr>" : ""

        case "strong", "b":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            return inner.isEmpty ? "" : "**\(inner)**"

        case "em", "i":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            return inner.isEmpty ? "" : "*\(inner)*"

        case "u", "ins":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            guard !inner.isEmpty else { return "" }
            if context.mode == .richHTML {
                return "<\(element.tag)>\(inner)</\(element.tag)>"
            }
            return context.mode == .textraEnhanced ? "<u>\(inner)</u>" : inner

        case "del", "s", "strike":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            return inner.isEmpty ? "" : "~~\(inner)~~"

        case "button":
            if context.mode == .richHTML {
                let inner = collapseInlineWhitespace(element.textContent)
                return inner.isEmpty ? "" : "<button>\(HTMLDocumentParser.escapeHTML(inner))</button>"
            }
            return ""

        case "q":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            guard !inner.isEmpty else { return "" }
            return context.mode == .richHTML ? "<q>\(inner)</q>" : "\"\(inner)\""

        case "cite", "dfn", "small", "samp", "var", "bdi", "bdo":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            guard !inner.isEmpty else { return "" }
            if context.mode == .richHTML {
                return "<\(element.tag)>\(inner)</\(element.tag)>"
            }
            return element.tag == "cite" ? "*\(inner)*" : (element.tag == "samp" || element.tag == "var" ? "`\(inner)`" : inner)

        case "abbr":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            guard !inner.isEmpty else { return "" }
            if context.mode == .richHTML {
                if let title = element.attribute("title"), !title.isEmpty {
                    return "<abbr title=\"\(HTMLDocumentParser.escapeHTML(title))\">\(inner)</abbr>"
                }
                return "<abbr>\(inner)</abbr>"
            }
            return inner

        case "ruby":
            if context.mode == .richHTML {
                return serializeSanitizedHTML(element, context: &context)
            }
            return collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))

        case "time":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            guard !inner.isEmpty else { return "" }
            if context.mode == .richHTML, let dt = element.attribute("datetime"), !dt.isEmpty {
                return "<time datetime=\"\(HTMLDocumentParser.escapeHTML(dt))\">\(inner)</time>"
            }
            return context.mode == .richHTML ? "<time>\(inner)</time>" : inner

        case "data":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            guard !inner.isEmpty else { return "" }
            if context.mode == .richHTML, let val = element.attribute("value"), !val.isEmpty {
                return "<data value=\"\(HTMLDocumentParser.escapeHTML(val))\">\(inner)</data>"
            }
            return inner

        case "code", "tt":
            let cleaned = element.textContent.trimmingCharacters(in: .newlines)
            guard !cleaned.isEmpty else { return "" }
            return cleaned.contains("`") ? "`` \(cleaned) ``" : "`\(cleaned)`"

        case "mark":
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            guard !inner.isEmpty else { return "" }
            if context.mode == .richHTML { return "<mark>\(inner)</mark>" }
            return context.mode == .textraEnhanced ? "==\(inner)==" : "**\(inner)**"

        case "kbd":
            let inner = collapseInlineWhitespace(element.textContent)
            guard !inner.isEmpty else { return "" }
            return (context.mode == .textraEnhanced || context.mode == .richHTML) ? "<kbd>\(inner)</kbd>" : "`\(inner)`"

        case "sup":
            let inner = collapseInlineWhitespace(element.textContent)
            guard !inner.isEmpty else { return "" }
            if context.mode == .richHTML { return "<sup>\(inner)</sup>" }
            return context.mode == .textraEnhanced ? "^\(inner)^" : inner

        case "sub":
            let inner = collapseInlineWhitespace(element.textContent)
            guard !inner.isEmpty else { return "" }
            if context.mode == .richHTML { return "<sub>\(inner)</sub>" }
            return context.mode == .textraEnhanced ? "~\(inner)~" : inner

        case "progress":
            let value = Double(element.attribute("value") ?? "0") ?? 0
            let maxVal = max(1, Double(element.attribute("max") ?? "100") ?? 100)
            if context.mode == .richHTML {
                return "<progress value=\"\(value)\" max=\"\(maxVal)\"></progress>"
            }
            let pct = Int(((value / maxVal) * 100).rounded().clamping(to: 0...100))
            return context.mode == .textraEnhanced ? "[progress: \(pct)%]" : "Progress: \(pct)%"

        case "meter":
            if context.mode == .richHTML {
                return serializeSanitizedHTML(element, context: &context)
            }
            return collapseInlineWhitespace(element.textContent)

        case "a":
            let href = element.attribute("href")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let label = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            let fallbackLabel = label.isEmpty ? href : label
            guard !href.isEmpty,
                  !href.lowercased().hasPrefix("javascript:") else {
                return fallbackLabel
            }
            let resolvedHref = resolveURLString(href, against: context.sourceURL)
            return "[\(fallbackLabel)](\(resolvedHref))"

        case "img":
            guard let rawSrc = extractImageSource(from: element),
                  !rawSrc.lowercased().hasPrefix("data:image/svg") else {
                return ""
            }
            let resolvedSrc = resolveURLString(rawSrc, against: context.sourceURL)
            let alt = collapseWhitespace(element.attribute("alt") ?? "")
                .replacingOccurrences(of: "]", with: "")
            context.recordImage(urlString: resolvedSrc, alt: alt)
            return "![\(alt)](\(resolvedSrc))"

        case "span":
            let cls = (element.attribute("class") ?? "").lowercased()
            let inner = collapseInlineWhitespace(renderChildrenInlines(of: element, context: &context))
            guard !inner.isEmpty else { return "" }
            if context.mode == .richHTML,
               let safeStyle = filteredSafeInlineStyle(element.attribute("style")) {
                return "<span style=\"\(HTMLDocumentParser.escapeHTML(safeStyle))\">\(inner)</span>"
            }
            let isBadgeLike = cls.contains("badge") || cls.contains("pill") || cls.contains("chip")
            if (context.mode == .textraEnhanced || context.mode == .richHTML) && isBadgeLike && inner.count <= 32 {
                return "[badge: \(inner)]"
            }
            return inner

        default:
            if isBlockElement(element: element) {
                return "\n\n" + renderBlock(element, context: &context) + "\n\n"
            }
            return renderChildrenInlines(of: element, context: &context)
        }
    }

    private static func extractImageSource(from img: HTMLElement) -> String? {
        for attr in ["src", "data-src", "data-original"] {
            if let value = img.attribute(attr)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }
        }
        if let srcset = img.attribute("srcset"), !srcset.isEmpty {
            let firstEntry = srcset.components(separatedBy: ",").first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .whitespaces).first
            if let firstEntry, !firstEntry.isEmpty {
                return firstEntry
            }
        }
        return nil
    }

    // MARK: - Helpers

    private static func buildFrontmatter(
        title: String,
        sourceURL: String?,
        author: String?,
        published: String?,
        clippedAt: Date
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let dateString = formatter.string(from: clippedAt)

        var lines: [String] = ["---"]
        lines.append("title: \"\(escapeYAML(title))\"")
        if let sourceURL, !sourceURL.isEmpty {
            lines.append("source: \"\(escapeYAML(sourceURL))\"")
        }
        if let author, !author.isEmpty {
            lines.append("author: \"\(escapeYAML(author))\"")
        }
        if let published, !published.isEmpty {
            lines.append("published: \"\(escapeYAML(published))\"")
        }
        lines.append("clipped_at: \(dateString)")
        lines.append("tags: [clipping]")
        lines.append("---")
        return lines.joined(separator: "\n")
    }

    private static func escapeYAML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func resolveURLString(_ raw: String, against baseURL: URL?) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("#") {
            return trimmed
        }
        if let baseURL, let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL {
            return resolved.absoluteString
        }
        return trimmed
    }

    // MARK: - Rich HTML Serialization Helpers

    private static func shouldPreserveRichHTMLTable(_ table: HTMLElement) -> Bool {
        var needsHTML = table.attribute("style") != nil
        walkElements(in: table) { el in
            if el.tag == "caption" || el.tag == "tfoot" || el.tag == "colgroup" || el.tag == "col" {
                needsHTML = true
            }
            if el.tag == "td" || el.tag == "th" {
                if let cs = Int(el.attribute("colspan") ?? ""), cs > 1 { needsHTML = true }
                if let rs = Int(el.attribute("rowspan") ?? ""), rs > 1 { needsHTML = true }
                if el.attribute("style") != nil || el.attribute("align") != nil { needsHTML = true }
            }
        }
        return needsHTML
    }

    private static func renderDefinitionListHTML(_ dl: HTMLElement, context: inout ConversionContext) -> String {
        var lines = ["<dl>"]
        for child in dl.children {
            guard case .element(let el) = child else { continue }
            if el.tag == "dt" || el.tag == "dd" {
                let inner = collapseInlineBlockWhitespace(renderChildrenInlines(of: el, context: &context))
                lines.append("  <\(el.tag)>\(inner)</\(el.tag)>")
            }
        }
        lines.append("</dl>")
        return lines.count > 2 ? lines.joined(separator: "\n") : ""
    }

    private static func filteredSafeInlineStyle(_ rawStyle: String?) -> String? {
        guard let rawStyle, !rawStyle.isEmpty else { return nil }
        let allowedProps: Set<String> = ["color", "background-color", "font-weight", "font-style", "text-decoration"]
        let kept = rawStyle
            .components(separatedBy: ";")
            .compactMap { decl -> String? in
                let parts = decl.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard parts.count == 2 else { return nil }
                let prop = parts[0].lowercased()
                let val = parts[1]
                guard allowedProps.contains(prop), !val.isEmpty else { return nil }
                return "\(prop): \(val)"
            }
        return kept.isEmpty ? nil : kept.joined(separator: "; ")
    }

    private static func serializeSanitizedHTML(_ element: HTMLElement, context: inout ConversionContext) -> String {
        let tag = element.tag
        if tag == "script" { return "" }

        var sanitizedAttrs: [String: String] = [:]
        for (rawKey, rawVal) in element.attributes {
            let key = rawKey.lowercased()
            if key.hasPrefix("on") { continue }
            if (key == "href" || key == "src" || key == "poster"),
               rawVal.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("javascript:") {
                continue
            }
            if key == "src" || key == "href" || key == "poster" {
                sanitizedAttrs[key] = resolveURLString(rawVal, against: context.sourceURL)
            } else {
                sanitizedAttrs[key] = rawVal
            }
        }

        if tag == "img", let resolvedSrc = sanitizedAttrs["src"], !resolvedSrc.isEmpty {
            let alt = collapseWhitespace(sanitizedAttrs["alt"] ?? "")
            context.recordImage(urlString: resolvedSrc, alt: alt)
        }

        let attrStr = HTMLDocumentParser.serializeAttributes(sanitizedAttrs)
        if HTMLTagCatalog.voidTags.contains(tag) {
            return "<\(tag)\(attrStr)>"
        }

        let childrenStr = element.children.map { child -> String in
            switch child {
            case .text(let s):
                return HTMLDocumentParser.escapeHTML(s)
            case .element(let el):
                return serializeSanitizedHTML(el, context: &context)
            }
        }.joined()
        return "<\(tag)\(attrStr)>\(childrenStr)</\(tag)>"
    }

    private static func firstDirectChild(named tagName: String, in element: HTMLElement) -> HTMLElement? {
        for child in element.children {
            if case .element(let el) = child, el.tag == tagName {
                return el
            }
        }
        return nil
    }

    private static func firstDescendant(named tagName: String, in element: HTMLElement) -> HTMLElement? {
        for child in element.children {
            guard case .element(let el) = child else { continue }
            if el.tag == tagName {
                return el
            }
            if let nested = firstDescendant(named: tagName, in: el) {
                return nested
            }
        }
        return nil
    }

    private static func walkElements(in root: HTMLElement, visit: (HTMLElement) -> Void) {
        visit(root)
        for child in root.children {
            if case .element(let el) = child {
                walkElements(in: el, visit: visit)
            }
        }
    }

    private static func collectElements(named tagName: String, in root: HTMLElement, into results: inout [HTMLElement]) {
        if root.tag == tagName {
            results.append(root)
        }
        for child in root.children {
            if case .element(let el) = child {
                collectElements(named: tagName, in: el, into: &results)
            }
        }
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func collapseInlineWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: "[ \\t\\r\\n]+", with: " ", options: .regularExpression)
    }

    private static func collapseInlineBlockWhitespace(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.enumerated().map { idx, line -> String in
            let hasHardBreak = idx < lines.count - 1 && line.hasSuffix("  ")
            var normalized = line
                .replacingOccurrences(of: "[ \\t\\r]+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if hasHardBreak && !normalized.isEmpty {
                normalized += "  "
            }
            return normalized
        }
        .joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension Comparable {
    nonisolated func clamping(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
