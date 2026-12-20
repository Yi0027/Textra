//
//  MarkdownSerializer.swift
//  Textra
//
//  Pure-Swift lossless serializer converting MarkdownDocument AST back into clean .md text.
//

import Foundation

public nonisolated enum MarkdownSerializer {
    private static let escapablePlainTextCharacters: Set<Character> = [
        "\\", "*", "_", "~", "`", "[", "]", "^", "=", "$", "<", "#"
    ]

    /// Backslash-escapes literal Markdown syntax characters so plain text entered in WYSIWYG stays literal.
    public static func escapePlainText(_ text: String) -> String {
        var output = ""
        output.reserveCapacity(text.count)
        for ch in text {
            if escapablePlainTextCharacters.contains(ch) {
                output.append("\\")
            }
            output.append(ch)
        }
        return output
    }

    /// Serializes a complete `MarkdownDocument` including YAML frontmatter and blocks.
    public static func serialize(_ document: MarkdownDocument, escapePlainText: Bool = false) -> String {
        var sections: [String] = []

        if !document.frontmatter.isEmpty {
            sections.append(serializeFrontmatter(document.frontmatter))
        }

        let body = serializeBlocks(document.blocks, escapePlainText: escapePlainText)
        if !body.isEmpty {
            sections.append(body)
        }

        if !document.footnotes.isEmpty {
            let renderedFootnotes = document.footnotes.map { fn in
                "[^\(fn.id)]: \(serializeInlines(fn.inlines, escapePlainText: escapePlainText))"
            }.joined(separator: "\n")
            sections.append(renderedFootnotes)
        }

        return sections.joined(separator: "\n\n")
    }

    /// Serializes YAML frontmatter properties.
    public static func serializeFrontmatter(_ properties: [YAMLProperty]) -> String {
        var lines: [String] = ["---"]
        for prop in properties {
            if prop.kind == .list {
                let items = prop.value
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                lines.append("\(prop.key): [\(items.joined(separator: ", "))]")
            } else {
                lines.append("\(prop.key): \(prop.value)")
            }
        }
        lines.append("---")
        return lines.joined(separator: "\n")
    }

    /// Serializes an array of Markdown blocks separated by blank lines.
    public static func serializeBlocks(_ blocks: [MarkdownBlock], escapePlainText: Bool = false) -> String {
        blocks.map { serializeBlock($0, escapePlainText: escapePlainText) }.joined(separator: "\n\n")
    }

    /// Serializes a single block node.
    public static func serializeBlock(_ block: MarkdownBlock, escapePlainText: Bool = false) -> String {
        switch block {
        case .heading(_, let level, let inlines, _):
            let hashes = String(repeating: "#", count: min(max(level, 1), 6))
            return "\(hashes) \(serializeInlinesPreservingBlockID(inlines, escapePlainText: escapePlainText))"

        case .paragraph(_, let inlines, _):
            if escapePlainText, let standaloneID = standaloneBlockIDToken(from: inlines) {
                return "^\(standaloneID)"
            }
            return serializeInlinesPreservingBlockID(inlines, escapePlainText: escapePlainText)

        case .bulletList(_, let items, _):
            return items.map { item in
                let head = "- \(serializeInlinesPreservingBlockID(item.inlines, escapePlainText: escapePlainText))"
                guard !item.children.isEmpty else { return head }
                let childLines = item.children.map { child in
                    serializeBlock(child, escapePlainText: escapePlainText)
                        .components(separatedBy: "\n")
                        .map { "  \($0)" }
                        .joined(separator: "\n")
                }.joined(separator: "\n")
                return "\(head)\n\(childLines)"
            }.joined(separator: "\n")

        case .orderedList(_, let start, let items, _):
            return items.enumerated().map { offset, item in
                let head = "\(start + offset). \(serializeInlinesPreservingBlockID(item.inlines, escapePlainText: escapePlainText))"
                guard !item.children.isEmpty else { return head }
                let childLines = item.children.map { child in
                    serializeBlock(child, escapePlainText: escapePlainText)
                        .components(separatedBy: "\n")
                        .map { "  \($0)" }
                        .joined(separator: "\n")
                }.joined(separator: "\n")
                return "\(head)\n\(childLines)"
            }.joined(separator: "\n")

        case .taskList(_, let items, _, _):
            return items.map { item in
                let mark = item.isChecked ? "x" : " "
                return "- [\(mark)] \(serializeInlinesPreservingBlockID(item.inlines, escapePlainText: escapePlainText))"
            }.joined(separator: "\n")

        case .blockquote(_, let innerBlocks, _):
            let rendered = serializeBlocks(innerBlocks, escapePlainText: escapePlainText)
            return rendered.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator: "\n")

        case .callout(_, let type, let title, let foldable, let defaultCollapsed, let innerBlocks, _):
            let foldSymbol = foldable ? (defaultCollapsed ? "-" : "+") : ""
            let header = "> [!\(type)]\(foldSymbol) \(title)"
            let body = serializeBlocks(innerBlocks, escapePlainText: escapePlainText)
            if body.isEmpty { return header }
            let prefixedBody = body.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator: "\n")
            return "\(header)\n\(prefixedBody)"

        case .codeBlock(_, let language, let code, _):
            let lang = language ?? ""
            return "```\(lang)\n\(code)\n```"

        case .table(_, let headers, let alignments, let rows, _):
            let headerLine = "| " + headers.map { serializeInlines($0, escapePlainText: escapePlainText) }.joined(separator: " | ") + " |"
            let alignCells = (0..<headers.count).map { idx -> String in
                let align = idx < alignments.count ? alignments[idx] : .none
                switch align {
                case .left: return ":---"
                case .center: return ":---:"
                case .right: return "---:"
                case .none: return "---"
                }
            }
            let delimiterLine = "| " + alignCells.joined(separator: " | ") + " |"
            let rowLines = rows.map { row in
                "| " + row.map { serializeInlines($0, escapePlainText: escapePlainText) }.joined(separator: " | ") + " |"
            }
            return ([headerLine, delimiterLine] + rowLines).joined(separator: "\n")

        case .horizontalRule:
            return "---"

        case .details(_, let summary, let isOpen, let innerBlocks, _):
            let openAttr = isOpen ? " open" : ""
            let body = serializeBlocks(innerBlocks, escapePlainText: escapePlainText)
            return "<details\(openAttr)>\n<summary>\(summary)</summary>\n\n\(body)\n\n</details>"

        case .htmlBlock(_, let rawHTML, _):
            return rawHTML

        case .columns(_, let columns, _):
            let renderedCols = columns.map { serializeBlocks($0, escapePlainText: escapePlainText) }.joined(separator: "\n---\n")
            return ":::columns\n\(renderedCols)\n:::"

        case .tabs(_, let sections, _):
            let renderedTabs = sections.map { section in
                ":::tab \(section.title)\n\(serializeBlocks(section.blocks, escapePlainText: escapePlainText))"
            }.joined(separator: "\n")
            return ":::tabs\n\(renderedTabs)\n:::"

        case .progressBar(_, let label, let percentage, _):
            let rounded = Int(percentage.rounded())
            if let label, !label.isEmpty {
                return "[progress: \(label) | \(rounded)%]"
            }
            return "[progress: \(rounded)%]"

        case .mathBlock(_, let latex, _):
            return "$$\n\(latex)\n$$"

        case .embed(_, let reference, _):
            return reference.raw
        }
    }

    /// Serializes inline AST nodes back into Markdown text.
    public static func serializeInlines(_ inlines: [MarkdownInline], escapePlainText: Bool = false) -> String {
        inlines.map { node in
            switch node {
            case .text(let s):
                return escapePlainText ? Self.escapePlainText(s) : s
            case .bold(let inner):
                return "**\(serializeInlines(inner, escapePlainText: escapePlainText))**"
            case .italic(let inner):
                return "*\(serializeInlines(inner, escapePlainText: escapePlainText))*"
            case .underline(let inner):
                return "<u>\(serializeInlines(inner, escapePlainText: escapePlainText))</u>"
            case .strikethrough(let inner):
                return "~~\(serializeInlines(inner, escapePlainText: escapePlainText))~~"
            case .inlineCode(let code):
                return "`\(code)`"
            case .highlight(let color, let inner):
                if let color, !color.isEmpty {
                    return "==\(color):\(serializeInlines(inner, escapePlainText: escapePlainText))=="
                }
                return "==\(serializeInlines(inner, escapePlainText: escapePlainText))=="
            case .superscript(let inner):
                return "^\(serializeInlines(inner, escapePlainText: escapePlainText))^"
            case .subscriptText(let inner):
                return "~\(serializeInlines(inner, escapePlainText: escapePlainText))~"
            case .keyboard(let key):
                return "<kbd>\(key)</kbd>"
            case .badge(let color, let label):
                if let color, !color.isEmpty {
                    return "[badge:\(color):\(label)]"
                }
                return "[badge:\(label)]"
            case .wikilink(let ref):
                return ref.raw
            case .markdownLink(let label, let destination):
                return "[\(label)](\(destination))"
            case .footnoteRef(let id):
                return "[^\(id)]"
            case .inlineMath(let latex):
                return "$\(latex)$"
            case .tag(let tag):
                return "#\(tag)"
            case .styledHTML(let tag, let attributes, let children):
                let attrStr = HTMLDocumentParser.serializeAttributes(attributes)
                let noEscape = tag == "code" || tag == "tt" || tag == "samp" || tag == "var"
                let inner = serializeInlines(children, escapePlainText: noEscape ? false : escapePlainText)
                return "<\(tag)\(attrStr)>\(inner)</\(tag)>"
            case .inlineHTMLVoid(let tag, let attributes):
                if tag == "!--" {
                    return "<!--\(attributes["text"] ?? "")-->"
                }
                let attrStr = HTMLDocumentParser.serializeAttributes(attributes)
                return "<\(tag)\(attrStr)>"
            case .softBreak:
                return "\n"
            }
        }.joined()
    }

    /// Toggles a Markdown task checkbox on a 1-based line number in raw text.
    public static func togglingTask(atLine lineNumber: Int, in rawText: String) -> String {
        var lines = rawText.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
        let idx = lineNumber - 1
        guard lines.indices.contains(idx) else { return rawText }

        let line = lines[idx]
        if let range = line.range(of: "- [ ]") {
            lines[idx] = line.replacingCharacters(in: range, with: "- [x]")
        } else if let range = line.range(of: "- [x]") ?? line.range(of: "- [X]") {
            lines[idx] = line.replacingCharacters(in: range, with: "- [ ]")
        } else if let range = line.range(of: "* [ ]") {
            lines[idx] = line.replacingCharacters(in: range, with: "* [x]")
        } else if let range = line.range(of: "* [x]") ?? line.range(of: "* [X]") {
            lines[idx] = line.replacingCharacters(in: range, with: "* [ ]")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Block ID Escaping Guards

    private static func standaloneBlockIDToken(from inlines: [MarkdownInline]) -> String? {
        guard inlines.count == 1, case .text(let raw) = inlines[0] else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("^") else { return nil }
        let token = String(trimmed.dropFirst())
        guard !token.isEmpty,
              token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
            return nil
        }
        return token
    }

    private static func serializeInlinesPreservingBlockID(_ inlines: [MarkdownInline], escapePlainText: Bool) -> String {
        guard escapePlainText,
              case .text(let lastRaw)? = inlines.last else {
            return serializeInlines(inlines, escapePlainText: escapePlainText)
        }
        let stripped = BlockEmbedResolver.stripTrailingBlockID(from: lastRaw)
        guard stripped != lastRaw,
              let range = lastRaw.range(of: "^", options: .backwards) else {
            return serializeInlines(inlines, escapePlainText: escapePlainText)
        }
        let token = String(lastRaw[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        var headInlines = Array(inlines.dropLast())
        if !stripped.isEmpty {
            headInlines.append(.text(stripped))
        }
        let prefix = serializeInlines(headInlines, escapePlainText: true)
        return prefix.isEmpty ? "^\(token)" : "\(prefix) ^\(token)"
    }
}
