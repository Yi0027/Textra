//
//  RichInlineTextEditor.swift
//  Textra
//
//  True syntax-free rich inline editor powered by NSTextView (macOS) / UITextView (iOS)
//  for Simplified Mode. Renders bold, italic, strikethrough, inline code, colored highlights,
//  superscript/subscript, keycaps, badges, wikilinks, external links, inline math, footnotes,
//  and tags visually without exposing raw Markdown syntax.
//

import SwiftUI
import Observation
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

// MARK: - Custom Semantic AttributedString Keys

public extension NSAttributedString.Key {
    static let textraBold = NSAttributedString.Key("TextraBold")
    static let textraItalic = NSAttributedString.Key("TextraItalic")
    static let textraUnderline = NSAttributedString.Key("TextraUnderline")
    static let textraStrikethrough = NSAttributedString.Key("TextraStrikethrough")
    static let textraInlineCode = NSAttributedString.Key("TextraInlineCode")
    static let textraHighlightColor = NSAttributedString.Key("TextraHighlightColor")
    static let textraSuperscript = NSAttributedString.Key("TextraSuperscript")
    static let textraSubscript = NSAttributedString.Key("TextraSubscript")
    static let textraKeyboard = NSAttributedString.Key("TextraKeyboard")
    static let textraBadgeColor = NSAttributedString.Key("TextraBadgeColor")
    static let textraWikilinkRaw = NSAttributedString.Key("TextraWikilinkRaw")
    static let textraExternalLinkURL = NSAttributedString.Key("TextraExternalLinkURL")
    static let textraInlineMath = NSAttributedString.Key("TextraInlineMath")
    static let textraFootnoteID = NSAttributedString.Key("TextraFootnoteID")
    static let textraTag = NSAttributedString.Key("TextraTag")
    static let textraStyledHTMLRaw = NSAttributedString.Key("TextraStyledHTMLRaw")
    static let textraVoidHTMLRaw = NSAttributedString.Key("TextraVoidHTMLRaw")
}

// MARK: - Editable Inline Token Descriptor

/// Represents an interactive inline token clicked or double-tapped for in-place editing.
public struct EditableInlineToken: Equatable {
    public enum Kind: Equatable {
        case wikilink(raw: String, display: String)
        case externalLink(label: String, url: String)
        case badge(color: String, label: String)
        case inlineMath(latex: String)
        case tag(name: String)
    }

    public let blockID: UUID
    public let range: NSRange
    public let kind: Kind

    public init(blockID: UUID, range: NSRange, kind: Kind) {
        self.blockID = blockID
        self.range = range
        self.kind = kind
    }
}

// MARK: - Active Format Snapshot & Controller

/// Current formatting flags at the cursor or active selection in Simplified Mode.
public struct RichInlineFormatState: Equatable {
    public var isBold: Bool = false
    public var isItalic: Bool = false
    public var isUnderline: Bool = false
    public var isStrikethrough: Bool = false
    public var isInlineCode: Bool = false
    public var highlightColor: String? = nil
    public var isSuperscript: Bool = false
    public var isSubscript: Bool = false
    public var isKeyboard: Bool = false
}

#if os(macOS)
public typealias RichInlinePlatformTextView = RichInlineNSTextView
#elseif os(iOS)
public typealias RichInlinePlatformTextView = RichInlineUITextView
#endif

/// Coordinates toolbar actions, active cursor state, programmatic focus, and inline insertions across all rich fields.
@MainActor
@Observable
public final class RichInlineEditorController {
    private final class WeakTextViewBox {
        weak var view: RichInlinePlatformTextView?
        init(_ view: RichInlinePlatformTextView) { self.view = view }
    }

    @ObservationIgnored public weak var activeTextView: RichInlinePlatformTextView?
    @ObservationIgnored public var allowsUnderlineTags: Bool = true
    @ObservationIgnored public var activeBlockID: UUID?
    @ObservationIgnored public var onCreateFlashcardFromSelection: ((String) -> Void)?
    public var currentFormat = RichInlineFormatState()

    @ObservationIgnored private var registry: [UUID: WeakTextViewBox] = [:]
    @ObservationIgnored private var pendingFocusBlockID: UUID?
    @ObservationIgnored private var pendingFocusAtEnd: Bool = false

    public init() {}

    fileprivate func register(textView: RichInlinePlatformTextView, for blockID: UUID) {
        if registry[blockID]?.view !== textView {
            registry[blockID] = WeakTextViewBox(textView)
        }
        if pendingFocusBlockID == blockID {
            let atEnd = pendingFocusAtEnd
            pendingFocusBlockID = nil
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let textView else { return }
                self?.activateFocus(on: textView, blockID: blockID, atEnd: atEnd)
            }
        }
    }

    fileprivate func unregister(blockID: UUID, textView: RichInlinePlatformTextView) {
        if registry[blockID]?.view === textView {
            registry.removeValue(forKey: blockID)
        }
    }

    /// Moves keyboard focus to a specific block or list-item field (immediately or as soon as it mounts).
    public func focus(blockID: UUID, atEnd: Bool = false) {
        if let textView = registry[blockID]?.view, textView.window != nil {
            pendingFocusBlockID = nil
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let textView else { return }
                self?.activateFocus(on: textView, blockID: blockID, atEnd: atEnd)
            }
        } else {
            pendingFocusBlockID = blockID
            pendingFocusAtEnd = atEnd
        }
    }

    private func activateFocus(on textView: RichInlinePlatformTextView, blockID: UUID, atEnd: Bool) {
        #if os(macOS)
        textView.window?.makeFirstResponder(textView)
        let len = (textView.string as NSString).length
        let targetPos = atEnd ? len : 0
        textView.setSelectedRange(NSRange(location: targetPos, length: 0))
        #elseif os(iOS)
        textView.becomeFirstResponder()
        let len = ((textView.text ?? "") as NSString).length
        let targetPos = atEnd ? len : 0
        textView.selectedRange = NSRange(location: targetPos, length: 0)
        #endif
        activeTextView = textView
        activeBlockID = blockID
        refreshFormatState(from: textView)
    }

    public func toggleBold() { toggleBooleanKey(.textraBold) }
    public func toggleItalic() { toggleBooleanKey(.textraItalic) }
    public func toggleUnderline() {
        guard allowsUnderlineTags else { return }
        toggleBooleanKey(.textraUnderline)
    }
    public func toggleStrikethrough() { toggleBooleanKey(.textraStrikethrough) }
    public func toggleInlineCode() { toggleBooleanKey(.textraInlineCode) }
    public func toggleKeyboard() { toggleBooleanKey(.textraKeyboard) }

    public func toggleSuperscript() {
        guard let textView = activeTextView else { return }
        let turningOn = !currentFormat.isSuperscript
        applyAttributeChange(in: textView) { attrs in
            attrs[.textraSuperscript] = turningOn ? true : nil
            if turningOn { attrs[.textraSubscript] = nil }
        }
    }

    public func toggleSubscript() {
        guard let textView = activeTextView else { return }
        let turningOn = !currentFormat.isSubscript
        applyAttributeChange(in: textView) { attrs in
            attrs[.textraSubscript] = turningOn ? true : nil
            if turningOn { attrs[.textraSuperscript] = nil }
        }
    }

    public func setHighlight(color: String?) {
        guard let textView = activeTextView else { return }
        let targetValue: String? = (color == nil || currentFormat.highlightColor == color) ? nil : color
        applyAttributeChange(in: textView) { attrs in
            attrs[.textraHighlightColor] = targetValue
        }
    }

    public func insertWikilink(title: String) {
        guard let textView = activeTextView else { return }
        let raw = "[[\(title)]]"
        insertToken(displayText: title, semanticAttributes: [.textraWikilinkRaw: raw], in: textView)
    }

    public func insertExternalLink(label: String, url: String) {
        guard let textView = activeTextView else { return }
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else { return }
        insertToken(
            displayText: cleanLabel.isEmpty ? cleanURL : cleanLabel,
            semanticAttributes: [.textraExternalLinkURL: cleanURL],
            in: textView
        )
    }

    public func insertBadge(color: String, label: String) {
        guard let textView = activeTextView else { return }
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        insertToken(
            displayText: clean,
            semanticAttributes: [.textraBadgeColor: color],
            in: textView
        )
    }

    public func insertInlineMath(latex: String) {
        guard let textView = activeTextView else { return }
        let clean = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let preview = LaTeXParser.plainUnicodePreview(clean)
        insertToken(
            displayText: preview.isEmpty ? clean : preview,
            semanticAttributes: [.textraInlineMath: clean],
            in: textView
        )
    }

    public func insertFootnoteRef(id: String) {
        guard let textView = activeTextView else { return }
        let clean = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        insertToken(
            displayText: "[\(clean)]",
            semanticAttributes: [.textraFootnoteID: clean],
            in: textView
        )
    }

    public func insertTag(name: String) {
        guard let textView = activeTextView else { return }
        let clean = name.trimmingCharacters(in: CharacterSet(charactersIn: "# \t\n"))
        guard !clean.isEmpty else { return }
        insertToken(
            displayText: "#\(clean)",
            semanticAttributes: [.textraTag: clean],
            in: textView
        )
    }

    /// Replaces an existing inline token span cleanly without deleting and re-typing surrounding text.
    public func replaceToken(
        in blockID: UUID,
        range: NSRange,
        displayText: String,
        semanticAttributes: [NSAttributedString.Key: Any]
    ) {
        guard let textView = registry[blockID]?.view ?? activeTextView,
              let coord = textView.coordinator,
              range.location != NSNotFound else { return }
        let storage = textView.textStorage
        #if os(macOS)
        guard let storage else { return }
        #endif
        guard NSMaxRange(range) <= storage.length else { return }

        let palette = coord.parent.palette
        let baseFont = coord.parent.baseNSFont
        let lineSpacing = coord.parent.lineSpacing
        let tokenAttrs = RichInlineConverter.styledAttributes(
            from: semanticAttributes,
            baseFont: baseFont,
            palette: palette,
            lineSpacing: lineSpacing
        )
        let attrToken = NSAttributedString(string: displayText, attributes: tokenAttrs)
        let plainAttrs = RichInlineConverter.styledAttributes(
            from: [:],
            baseFont: baseFont,
            palette: palette,
            lineSpacing: lineSpacing
        )

        #if os(macOS)
        if textView.shouldChangeText(in: range, replacementString: displayText) {
            storage.replaceCharacters(in: range, with: attrToken)
            textView.didChangeText()
            let newCursor = range.location + attrToken.length
            textView.setSelectedRange(NSRange(location: newCursor, length: 0))
            textView.typingAttributes = plainAttrs
            refreshFormatState(from: textView)
        }
        #elseif os(iOS)
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: attrToken)
        storage.endEditing()
        let newCursor = range.location + attrToken.length
        textView.selectedRange = NSRange(location: newCursor, length: 0)
        textView.typingAttributes = plainAttrs
        coord.textViewDidChange(textView)
        refreshFormatState(from: textView)
        #endif
    }

    public func refreshFormatState(from textView: RichInlinePlatformTextView) {
        #if os(macOS)
        let range = textView.selectedRange()
        let storage: NSTextStorage? = textView.textStorage
        #elseif os(iOS)
        let range = textView.selectedRange
        let storage: NSTextStorage? = textView.textStorage
        #endif

        let attrs: [NSAttributedString.Key: Any]
        if range.length > 0, let storage, range.location < storage.length {
            attrs = storage.attributes(at: range.location, effectiveRange: nil)
        } else {
            attrs = textView.typingAttributes
        }

        let newFormat = RichInlineFormatState(
            isBold: (attrs[.textraBold] as? Bool) == true,
            isItalic: (attrs[.textraItalic] as? Bool) == true,
            isUnderline: (attrs[.textraUnderline] as? Bool) == true,
            isStrikethrough: (attrs[.textraStrikethrough] as? Bool) == true,
            isInlineCode: (attrs[.textraInlineCode] as? Bool) == true,
            highlightColor: attrs[.textraHighlightColor] as? String,
            isSuperscript: (attrs[.textraSuperscript] as? Bool) == true,
            isSubscript: (attrs[.textraSubscript] as? Bool) == true,
            isKeyboard: (attrs[.textraKeyboard] as? Bool) == true
        )
        if currentFormat != newFormat {
            currentFormat = newFormat
        }
        #if os(iOS)
        textView.coordinator?.toolbar?.updateHighlightState(IOSToolbarHighlightState(
            isBold: newFormat.isBold,
            isItalic: newFormat.isItalic,
            isUnderline: newFormat.isUnderline,
            isStrikethrough: newFormat.isStrikethrough,
            isCode: newFormat.isInlineCode,
            isHighlight: newFormat.highlightColor != nil
        ))
        #endif
    }

    // MARK: - Helpers

    private func toggleBooleanKey(_ key: NSAttributedString.Key) {
        guard let textView = activeTextView else { return }
        #if os(macOS)
        let range = textView.selectedRange()
        let storage: NSTextStorage? = textView.textStorage
        #elseif os(iOS)
        let range = textView.selectedRange
        let storage: NSTextStorage? = textView.textStorage
        #endif
        let turningOn: Bool
        if range.length > 0, let storage {
            turningOn = !selectionHasKey(key, in: range, storage: storage)
        } else {
            turningOn = (textView.typingAttributes[key] as? Bool) != true
        }
        applyAttributeChange(in: textView) { attrs in
            attrs[key] = turningOn ? true : nil
        }
    }

    private func selectionHasKey(_ key: NSAttributedString.Key, in range: NSRange, storage: NSTextStorage) -> Bool {
        var allSet = true
        storage.enumerateAttributes(in: range, options: []) { attrs, _, stop in
            if (attrs[key] as? Bool) != true {
                allSet = false
                stop.pointee = true
            }
        }
        return allSet
    }

    private func applyAttributeChange(
        in textView: RichInlinePlatformTextView,
        mutate: (inout [NSAttributedString.Key: Any]) -> Void
    ) {
        guard let coord = textView.coordinator else { return }
        let palette = coord.parent.palette
        let baseFont = coord.parent.baseNSFont
        let lineSpacing = coord.parent.lineSpacing

        #if os(macOS)
        let range = textView.selectedRange()
        if range.length > 0, let storage = textView.textStorage {
            storage.beginEditing()
            storage.enumerateAttributes(in: range, options: []) { existing, subRange, _ in
                var updated = existing
                mutate(&updated)
                let styled = RichInlineConverter.styledAttributes(
                    from: updated,
                    baseFont: baseFont,
                    palette: palette,
                    lineSpacing: lineSpacing
                )
                storage.setAttributes(styled, range: subRange)
            }
            storage.endEditing()
            textView.didChangeText()
            textView.setSelectedRange(range)
        }
        #elseif os(iOS)
        let range = textView.selectedRange
        if range.length > 0 {
            let storage = textView.textStorage
            storage.beginEditing()
            storage.enumerateAttributes(in: range, options: []) { existing, subRange, _ in
                var updated = existing
                mutate(&updated)
                let styled = RichInlineConverter.styledAttributes(
                    from: updated,
                    baseFont: baseFont,
                    palette: palette,
                    lineSpacing: lineSpacing
                )
                storage.setAttributes(styled, range: subRange)
            }
            storage.endEditing()
            textView.selectedRange = range
            coord.textViewDidChange(textView)
        }
        #endif

        var typing = textView.typingAttributes
        mutate(&typing)
        textView.typingAttributes = RichInlineConverter.styledAttributes(
            from: typing,
            baseFont: baseFont,
            palette: palette,
            lineSpacing: lineSpacing
        )
        refreshFormatState(from: textView)
    }

    private func insertToken(
        displayText: String,
        semanticAttributes: [NSAttributedString.Key: Any],
        in textView: RichInlinePlatformTextView
    ) {
        guard let coord = textView.coordinator else { return }
        let storage = textView.textStorage
        #if os(macOS)
        guard let storage else { return }
        let range = textView.selectedRange()
        #elseif os(iOS)
        let range = textView.selectedRange
        #endif

        let palette = coord.parent.palette
        let baseFont = coord.parent.baseNSFont
        let lineSpacing = coord.parent.lineSpacing

        let tokenAttrs = RichInlineConverter.styledAttributes(
            from: semanticAttributes,
            baseFont: baseFont,
            palette: palette,
            lineSpacing: lineSpacing
        )
        let attrToken = NSAttributedString(string: displayText, attributes: tokenAttrs)

        let plainAttrs = RichInlineConverter.styledAttributes(
            from: [:],
            baseFont: baseFont,
            palette: palette,
            lineSpacing: lineSpacing
        )
        let combined = NSMutableAttributedString(attributedString: attrToken)
        combined.append(NSAttributedString(string: " ", attributes: plainAttrs))

        #if os(macOS)
        if textView.shouldChangeText(in: range, replacementString: combined.string) {
            storage.replaceCharacters(in: range, with: combined)
            textView.didChangeText()
            let newCursor = range.location + combined.length
            textView.setSelectedRange(NSRange(location: newCursor, length: 0))
            textView.typingAttributes = plainAttrs
            refreshFormatState(from: textView)
        }
        #elseif os(iOS)
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: combined)
        storage.endEditing()
        let newCursor = range.location + combined.length
        textView.selectedRange = NSRange(location: newCursor, length: 0)
        textView.typingAttributes = plainAttrs
        coord.textViewDidChange(textView)
        refreshFormatState(from: textView)
        #endif
    }
}

// MARK: - AST <-> NSAttributedString Converter

public enum RichInlineConverter {

    /// Converts parsed Markdown inline AST nodes into clean rich text with no Markdown delimiters visible.
    public static func toAttributedString(
        _ inlines: [MarkdownInline],
        baseFont: TextraPlatformFont,
        palette: TextraThemePalette,
        lineSpacing: CGFloat = 4.0
    ) -> NSAttributedString {
        let output = NSMutableAttributedString()
        append(inlines, activeSemantic: [:], into: output, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
        return output
    }

    /// Reconstructs `[MarkdownInline]` AST nodes from an edited rich `NSAttributedString`.
    public static func toMarkdownInlines(_ attributed: NSAttributedString) -> [MarkdownInline] {
        guard attributed.length > 0 else { return [.text("")] }

        let nsString = attributed.string as NSString
        var runs: [(text: String, attrs: [NSAttributedString.Key: Any])] = []

        attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length), options: []) { attrs, range, _ in
            let chunk = nsString.substring(with: range)
            if chunk.isEmpty { return }
            runs.append((chunk, attrs))
        }

        // Split newlines into `.softBreak` entries cleanly while preserving run attributes.
        var expanded: [(text: String, isBreak: Bool, attrs: [NSAttributedString.Key: Any])] = []
        for run in runs {
            let parts = run.text.components(separatedBy: "\n")
            for (idx, part) in parts.enumerated() {
                if !part.isEmpty {
                    expanded.append((part, false, run.attrs))
                }
                if idx < parts.count - 1 {
                    expanded.append(("\n", true, [:]))
                }
            }
        }

        var result: [MarkdownInline] = []
        var pendingText = ""
        var pendingStyle: StyleKey?

        func flushPending() {
            guard !pendingText.isEmpty, let style = pendingStyle else {
                pendingText = ""
                pendingStyle = nil
                return
            }
            var node: MarkdownInline = .text(pendingText)
            if style.isSuperscript {
                node = .superscript([node])
            } else if style.isSubscript {
                node = .subscriptText([node])
            }
            if let hl = style.highlightColor {
                node = .highlight(color: hl == "default" ? nil : hl, [node])
            }
            if style.isStrikethrough {
                node = .strikethrough([node])
            }
            if style.isUnderline {
                node = .underline([node])
            }
            if style.isItalic {
                node = .italic([node])
            }
            if style.isBold {
                node = .bold([node])
            }
            result.append(node)
            pendingText = ""
            pendingStyle = nil
        }

        for entry in expanded {
            if entry.isBreak {
                flushPending()
                result.append(.softBreak)
                continue
            }

            let attrs = entry.attrs
            if (attrs[.textraInlineCode] as? Bool) == true {
                flushPending()
                result.append(.inlineCode(entry.text))
                continue
            }
            if (attrs[.textraKeyboard] as? Bool) == true {
                flushPending()
                result.append(.keyboard(entry.text))
                continue
            }
            if let badgeColor = attrs[.textraBadgeColor] as? String {
                flushPending()
                result.append(.badge(color: badgeColor == "default" ? nil : badgeColor, label: entry.text))
                continue
            }
            if let rawWikilink = attrs[.textraWikilinkRaw] as? String {
                flushPending()
                let trimmedRaw = rawWikilink
                    .replacingOccurrences(of: "![[", with: "")
                    .replacingOccurrences(of: "[[", with: "")
                    .replacingOccurrences(of: "]]", with: "")
                var ref = MarkdownParser.parseWikilinkInner(trimmedRaw, raw: rawWikilink, isEmbed: rawWikilink.hasPrefix("!"), lineNumber: 1)
                if entry.text != ref.displayText {
                    let prefix = ref.isEmbed ? "![[" : "[["
                    let targetPart = ref.target + (ref.heading.map { "#\($0)" } ?? "")
                    let rebuiltRaw = "\(prefix)\(targetPart)|\(entry.text)]]"
                    ref = WikilinkReference(raw: rebuiltRaw, target: ref.target, heading: ref.heading, blockID: ref.blockID, alias: entry.text, isEmbed: ref.isEmbed, lineNumber: 1)
                }
                result.append(.wikilink(ref))
                continue
            }
            if let extURL = attrs[.textraExternalLinkURL] as? String {
                flushPending()
                result.append(.markdownLink(label: entry.text, destination: extURL))
                continue
            }
            if let mathLatex = attrs[.textraInlineMath] as? String {
                flushPending()
                let preview = LaTeXParser.plainUnicodePreview(mathLatex)
                let finalLatex = (entry.text == preview || entry.text == mathLatex) ? mathLatex : entry.text
                result.append(.inlineMath(finalLatex))
                continue
            }
            if let footnoteID = attrs[.textraFootnoteID] as? String {
                flushPending()
                let cleaned = entry.text.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                result.append(.footnoteRef(cleaned.isEmpty ? footnoteID : cleaned))
                continue
            }
            if let voidRaw = attrs[.textraVoidHTMLRaw] as? String {
                flushPending()
                if let parsed = MarkdownParser.parseInlines(voidRaw, syntax: .allEnabled).first {
                    result.append(parsed)
                }
                continue
            }
            if let styledHTMLMeta = attrs[.textraStyledHTMLRaw] as? String {
                flushPending()
                if let pipeIdx = styledHTMLMeta.firstIndex(of: "\u{001F}") {
                    let tagName = String(styledHTMLMeta[..<pipeIdx])
                    let attrJSON = String(styledHTMLMeta[styledHTMLMeta.index(after: pipeIdx)...])
                    let parsedAttrs = (try? JSONDecoder().decode([String: String].self, from: Data(attrJSON.utf8))) ?? [:]
                    let childInlines = MarkdownParser.parseInlines(entry.text, syntax: .allEnabled)
                    result.append(.styledHTML(tag: tagName, attributes: parsedAttrs, children: childInlines))
                } else {
                    result.append(.text(entry.text))
                }
                continue
            }
            if let tagVal = attrs[.textraTag] as? String {
                flushPending()
                let cleaned = entry.text.trimmingCharacters(in: CharacterSet(charactersIn: "# \t"))
                result.append(.tag(cleaned.isEmpty ? tagVal : cleaned))
                continue
            }

            let style = StyleKey(attrs: attrs)
            if pendingStyle == style {
                pendingText += entry.text
            } else {
                flushPending()
                pendingStyle = style
                pendingText = entry.text
            }
        }

        flushPending()
        return result.isEmpty ? [.text("")] : result
    }

    /// Computes both visual attributes and preserved semantic keys from `semantic`.
    public static func styledAttributes(
        from semantic: [NSAttributedString.Key: Any],
        baseFont: TextraPlatformFont,
        palette: TextraThemePalette,
        lineSpacing: CGFloat = 4.0
    ) -> [NSAttributedString.Key: Any] {
        var out: [NSAttributedString.Key: Any] = [:]

        let semanticKeys: [NSAttributedString.Key] = [
            .textraBold, .textraItalic, .textraUnderline, .textraStrikethrough, .textraInlineCode,
            .textraHighlightColor, .textraSuperscript, .textraSubscript, .textraKeyboard,
            .textraBadgeColor, .textraWikilinkRaw, .textraExternalLinkURL,
            .textraInlineMath, .textraFootnoteID, .textraTag,
            .textraStyledHTMLRaw, .textraVoidHTMLRaw
        ]
        for key in semanticKeys {
            if let val = semantic[key] {
                out[key] = val
            }
        }

        let isBold = (out[.textraBold] as? Bool) == true
        let isItalic = (out[.textraItalic] as? Bool) == true
        let isUnderline = (out[.textraUnderline] as? Bool) == true
        let isStrike = (out[.textraStrikethrough] as? Bool) == true
        let isCode = (out[.textraInlineCode] as? Bool) == true
        let isSup = (out[.textraSuperscript] as? Bool) == true
        let isSub = (out[.textraSubscript] as? Bool) == true
        let isKbd = (out[.textraKeyboard] as? Bool) == true
        let highlight = out[.textraHighlightColor] as? String
        let badge = out[.textraBadgeColor] as? String
        let wikilink = out[.textraWikilinkRaw] as? String
        let extLink = out[.textraExternalLinkURL] as? String
        let math = out[.textraInlineMath] as? String
        let footnote = out[.textraFootnoteID] as? String
        let tag = out[.textraTag] as? String

        var font = baseFont
        var fg = TextraPlatformColor(palette.primaryText)

        if isSup || isSub || footnote != nil {
            font = TextraPlatformFont.systemFont(ofSize: max(10, baseFont.pointSize - 3), weight: footnote != nil ? .semibold : .regular)
            out[.baselineOffset] = isSub ? -4.0 : 5.0
        }
        if isBold || isItalic {
            font = TextraFontFactory.withTraits(bold: isBold, italic: isItalic, base: font)
        }
        if isStrike {
            out[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if isUnderline {
            out[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }

        if let highlight {
            let colorName = highlight == "default" ? nil : highlight
            out[.backgroundColor] = TextraPlatformColor(TextraThemePalette.semanticColor(named: colorName).opacity(0.32))
        }

        if isCode {
            font = TextraPlatformFont.monospacedSystemFont(ofSize: max(12, baseFont.pointSize - 1), weight: .regular)
            fg = TextraPlatformColor(palette.accent)
            out[.backgroundColor] = TextraPlatformColor(palette.cardBackground)
        } else if isKbd {
            font = TextraPlatformFont.monospacedSystemFont(ofSize: max(11, baseFont.pointSize - 2), weight: .semibold)
            out[.backgroundColor] = TextraPlatformColor(palette.border)
        } else if let badge {
            let colorName = badge == "default" ? nil : badge
            let badgeColor = TextraPlatformColor(TextraThemePalette.semanticColor(named: colorName))
            font = TextraPlatformFont.systemFont(ofSize: max(11, baseFont.pointSize - 1.5), weight: .semibold)
            fg = badgeColor
            out[.backgroundColor] = badgeColor.withAlphaComponent(0.22)
        } else if wikilink != nil {
            fg = TextraPlatformColor(palette.wikilink)
            out[.underlineStyle] = NSUnderlineStyle.single.rawValue
            #if os(macOS)
            out[.toolTip] = "Cmd+Click to open note · Double-click to edit"
            #endif
        } else if let extLink {
            fg = TextraPlatformColor(palette.wikilink)
            out[.underlineStyle] = (NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue)
            #if os(macOS)
            out[.toolTip] = "Cmd+Click: \(extLink) · Double-click to edit"
            #else
            _ = extLink
            #endif
        } else if math != nil {
            let serif = TextraPlatformFont(name: "Times New Roman", size: baseFont.pointSize) ?? baseFont
            font = TextraFontFactory.withTraits(bold: false, italic: true, base: serif)
            out[.backgroundColor] = TextraPlatformColor(palette.cardBackground)
            #if os(macOS)
            out[.toolTip] = "Double-click to edit LaTeX"
            #endif
        } else if footnote != nil {
            fg = TextraPlatformColor(palette.accent)
            #if os(macOS)
            out[.toolTip] = "Cmd+Click to jump to footnote"
            #endif
        } else if tag != nil {
            font = TextraPlatformFont.systemFont(ofSize: max(11, baseFont.pointSize - 1), weight: .medium)
            fg = TextraPlatformColor(palette.accent)
            out[.backgroundColor] = TextraPlatformColor(palette.accent.opacity(0.14))
            #if os(macOS)
            out[.toolTip] = "Double-click to edit tag"
            #endif
        }

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = max(0, lineSpacing)
        out[.paragraphStyle] = paragraphStyle
        out[.font] = font
        out[.foregroundColor] = fg
        return out
    }

    private struct StyleKey: Equatable {
        let isBold: Bool
        let isItalic: Bool
        let isUnderline: Bool
        let isStrikethrough: Bool
        let isSuperscript: Bool
        let isSubscript: Bool
        let highlightColor: String?

        init(attrs: [NSAttributedString.Key: Any]) {
            self.isBold = (attrs[.textraBold] as? Bool) == true
            self.isItalic = (attrs[.textraItalic] as? Bool) == true
            self.isUnderline = (attrs[.textraUnderline] as? Bool) == true
            self.isStrikethrough = (attrs[.textraStrikethrough] as? Bool) == true
            self.isSuperscript = (attrs[.textraSuperscript] as? Bool) == true
            self.isSubscript = (attrs[.textraSubscript] as? Bool) == true
            self.highlightColor = attrs[.textraHighlightColor] as? String
        }
    }

    private static func append(
        _ inlines: [MarkdownInline],
        activeSemantic: [NSAttributedString.Key: Any],
        into output: NSMutableAttributedString,
        baseFont: TextraPlatformFont,
        palette: TextraThemePalette,
        lineSpacing: CGFloat
    ) {
        for inline in inlines {
            switch inline {
            case .text(let s):
                let attrs = styledAttributes(from: activeSemantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                output.append(NSAttributedString(string: s, attributes: attrs))

            case .bold(let inner):
                var next = activeSemantic
                next[.textraBold] = true
                append(inner, activeSemantic: next, into: output, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)

            case .italic(let inner):
                var next = activeSemantic
                next[.textraItalic] = true
                append(inner, activeSemantic: next, into: output, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)

            case .underline(let inner):
                var next = activeSemantic
                next[.textraUnderline] = true
                append(inner, activeSemantic: next, into: output, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)

            case .strikethrough(let inner):
                var next = activeSemantic
                next[.textraStrikethrough] = true
                append(inner, activeSemantic: next, into: output, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)

            case .highlight(let color, let inner):
                var next = activeSemantic
                next[.textraHighlightColor] = color ?? "default"
                append(inner, activeSemantic: next, into: output, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)

            case .superscript(let inner):
                var next = activeSemantic
                next[.textraSuperscript] = true
                next[.textraSubscript] = nil
                append(inner, activeSemantic: next, into: output, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)

            case .subscriptText(let inner):
                var next = activeSemantic
                next[.textraSubscript] = true
                next[.textraSuperscript] = nil
                append(inner, activeSemantic: next, into: output, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)

            case .inlineCode(let code):
                var semantic = activeSemantic
                semantic[.textraInlineCode] = true
                let attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                output.append(NSAttributedString(string: code, attributes: attrs))

            case .keyboard(let key):
                var semantic = activeSemantic
                semantic[.textraKeyboard] = true
                let attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                output.append(NSAttributedString(string: key, attributes: attrs))

            case .badge(let color, let label):
                var semantic = activeSemantic
                semantic[.textraBadgeColor] = color ?? "default"
                let attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                output.append(NSAttributedString(string: label, attributes: attrs))

            case .wikilink(let ref):
                var semantic = activeSemantic
                semantic[.textraWikilinkRaw] = ref.raw
                let attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                output.append(NSAttributedString(string: ref.displayText, attributes: attrs))

            case .markdownLink(let label, let destination):
                var semantic = activeSemantic
                semantic[.textraExternalLinkURL] = destination
                let attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                output.append(NSAttributedString(string: label, attributes: attrs))

            case .inlineMath(let latex):
                var semantic = activeSemantic
                semantic[.textraInlineMath] = latex
                let attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                let preview = LaTeXParser.plainUnicodePreview(latex)
                output.append(NSAttributedString(string: preview.isEmpty ? latex : preview, attributes: attrs))

            case .footnoteRef(let id):
                var semantic = activeSemantic
                semantic[.textraFootnoteID] = id
                let attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                output.append(NSAttributedString(string: "[\(id)]", attributes: attrs))

            case .tag(let tag):
                var semantic = activeSemantic
                semantic[.textraTag] = tag
                let attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                output.append(NSAttributedString(string: "#\(tag)", attributes: attrs))

            case .styledHTML(let tag, let htmlAttrs, let children):
                let encodedAttrs = (try? JSONEncoder().encode(htmlAttrs)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                var semantic = activeSemantic
                semantic[.textraStyledHTMLRaw] = "\(tag)\u{001F}\(encodedAttrs)"
                if tag == "b" || tag == "strong" { semantic[.textraBold] = true }
                if tag == "i" || tag == "em" || tag == "cite" || tag == "dfn" || tag == "var" { semantic[.textraItalic] = true }
                if tag == "u" || tag == "ins" { semantic[.textraUnderline] = true }
                if tag == "s" || tag == "del" || tag == "strike" { semantic[.textraStrikethrough] = true }
                var attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                let css = HTMLInlineStyle.parse(styleAttribute: htmlAttrs["style"], tag: tag, attributes: htmlAttrs)
                if let fg = HTMLColorResolver.color(from: css.textColor) {
                    attrs[.foregroundColor] = TextraPlatformColor(fg)
                }
                if let bg = HTMLColorResolver.color(from: css.backgroundColor) {
                    attrs[.backgroundColor] = TextraPlatformColor(bg)
                }
                let innerPlain = MarkdownInline.plainText(from: children)
                output.append(NSAttributedString(string: innerPlain, attributes: attrs))

            case .inlineHTMLVoid(let tag, let htmlAttrs):
                var semantic = activeSemantic
                let attrStr = HTMLDocumentParser.serializeAttributes(htmlAttrs)
                let rawToken = tag == "!--" ? "<!--\(htmlAttrs["text"] ?? "")-->" : "<\(tag)\(attrStr)>"
                semantic[.textraVoidHTMLRaw] = rawToken
                let attrs = styledAttributes(from: semantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                let displayLabel = tag == "img" ? "[\(htmlAttrs["alt"] ?? "img")]" : (tag == "wbr" ? "\u{200B}" : "<\(tag)>")
                output.append(NSAttributedString(string: displayLabel, attributes: attrs))

            case .softBreak:
                let attrs = styledAttributes(from: activeSemantic, baseFont: baseFont, palette: palette, lineSpacing: lineSpacing)
                output.append(NSAttributedString(string: "\n", attributes: attrs))
            }
        }
    }
}

// MARK: - Auto-Sizing Rich Inline Field

/// Inline rich-text editor that hides raw Markdown syntax and exposes toggleable styling across macOS and iOS.
public struct RichInlineTextEditor: View {
    public let blockID: UUID
    @Binding public var inlines: [MarkdownInline]
    public let placeholder: String
    public let baseNSFont: TextraPlatformFont
    public let palette: TextraThemePalette
    public let controller: RichInlineEditorController
    public var lineSpacing: CGFloat = 4.0
    public var allowNewlines: Bool = true
    public var onSubmitLine: (() -> Void)? = nil
    public var onSplitBlock: ((_ before: [MarkdownInline], _ after: [MarkdownInline]) -> Void)? = nil
    public var onDeleteAtStart: (() -> Void)? = nil
    public var onMoveUpOut: (() -> Void)? = nil
    public var onMoveDownOut: (() -> Void)? = nil
    public var onIndent: (() -> Void)? = nil
    public var onOutdent: (() -> Void)? = nil
    public var onFocus: (() -> Void)? = nil
    public var onSlashTrigger: (() -> Void)? = nil
    public var onOpenWikilink: ((WikilinkReference) -> Void)? = nil
    public var onJumpToFootnote: ((String) -> Void)? = nil
    public var onEditInlineToken: ((EditableInlineToken) -> Void)? = nil

    @State private var measuredHeight: CGFloat = 24

    public var body: some View {
        ZStack(alignment: .topLeading) {
            if MarkdownInline.plainText(from: inlines).isEmpty && !placeholder.isEmpty {
                Text(placeholder)
                    .font(Font(baseNSFont))
                    .foregroundStyle(palette.secondaryText.opacity(0.6))
                    .padding(.vertical, 1)
                    .allowsHitTesting(false)
            }

            #if os(macOS)
            RichInlineTextViewRepresentable(
                blockID: blockID,
                inlines: $inlines,
                baseNSFont: baseNSFont,
                palette: palette,
                controller: controller,
                lineSpacing: lineSpacing,
                allowNewlines: allowNewlines,
                measuredHeight: $measuredHeight,
                onSubmitLine: onSubmitLine,
                onSplitBlock: onSplitBlock,
                onDeleteAtStart: onDeleteAtStart,
                onMoveUpOut: onMoveUpOut,
                onMoveDownOut: onMoveDownOut,
                onIndent: onIndent,
                onOutdent: onOutdent,
                onFocus: onFocus,
                onSlashTrigger: onSlashTrigger,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onEditInlineToken: onEditInlineToken
            )
            .frame(height: max(22, measuredHeight))
            #elseif os(iOS)
            RichInlineUITextViewRepresentable(
                blockID: blockID,
                inlines: $inlines,
                baseNSFont: baseNSFont,
                palette: palette,
                controller: controller,
                lineSpacing: lineSpacing,
                allowNewlines: allowNewlines,
                onSubmitLine: onSubmitLine,
                onSplitBlock: onSplitBlock,
                onDeleteAtStart: onDeleteAtStart,
                onMoveUpOut: onMoveUpOut,
                onMoveDownOut: onMoveDownOut,
                onIndent: onIndent,
                onOutdent: onOutdent,
                onFocus: onFocus,
                onSlashTrigger: onSlashTrigger,
                onOpenWikilink: onOpenWikilink,
                onJumpToFootnote: onJumpToFootnote,
                onEditInlineToken: onEditInlineToken
            )
            #endif
        }
    }
}

#if os(macOS)

private struct RichInlineTextViewRepresentable: NSViewRepresentable {
    let blockID: UUID
    @Binding var inlines: [MarkdownInline]
    let baseNSFont: NSFont
    let palette: TextraThemePalette
    let controller: RichInlineEditorController
    let lineSpacing: CGFloat
    let allowNewlines: Bool
    @Binding var measuredHeight: CGFloat
    let onSubmitLine: (() -> Void)?
    let onSplitBlock: ((_ before: [MarkdownInline], _ after: [MarkdownInline]) -> Void)?
    let onDeleteAtStart: (() -> Void)?
    let onMoveUpOut: (() -> Void)?
    let onMoveDownOut: (() -> Void)?
    let onIndent: (() -> Void)?
    let onOutdent: (() -> Void)?
    let onFocus: (() -> Void)?
    let onSlashTrigger: (() -> Void)?
    let onOpenWikilink: ((WikilinkReference) -> Void)?
    let onJumpToFootnote: ((String) -> Void)?
    let onEditInlineToken: ((EditableInlineToken) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> RichInlineNSTextView {
        let textView = RichInlineNSTextView()
        textView.coordinator = context.coordinator
        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.allowsUndo = true
        textView.importsGraphics = false
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.textContainerInset = NSSize(width: 0, height: 1)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.insertionPointColor = NSColor(palette.accent)
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        context.coordinator.textView = textView
        controller.register(textView: textView, for: blockID)
        context.coordinator.loadInlinesIntoTextView(inlines, force: true)
        return textView
    }

    func updateNSView(_ textView: RichInlineNSTextView, context: Context) {
        let oldParent = context.coordinator.parent
        let oldBlockID = oldParent.blockID
        let fontChanged = oldParent.baseNSFont != baseNSFont
            || oldParent.lineSpacing != lineSpacing
            || oldParent.palette.primaryText != palette.primaryText
            || oldParent.palette.accent != palette.accent
            || oldParent.palette.wikilink != palette.wikilink
        context.coordinator.parent = self
        if oldBlockID != blockID {
            controller.unregister(blockID: oldBlockID, textView: textView)
        }
        controller.register(textView: textView, for: blockID)
        textView.insertionPointColor = NSColor(palette.accent)
        if !context.coordinator.isUpdatingFromTextView {
            let didReload = context.coordinator.loadInlinesIntoTextView(inlines, force: fontChanged)
            if didReload || fontChanged || abs(textView.bounds.width - context.coordinator.lastMeasuredWidth) > 0.5 {
                context.coordinator.recalculateHeight()
            }
        }
    }

    static func dismantleNSView(_ textView: RichInlineNSTextView, coordinator: Coordinator) {
        coordinator.parent.controller.unregister(blockID: coordinator.parent.blockID, textView: textView)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichInlineTextViewRepresentable
        weak var textView: RichInlineNSTextView?
        var isUpdatingFromTextView = false
        private var lastSignature: String = ""
        private var isRecalculatingHeight = false
        var lastMeasuredWidth: CGFloat = 0
        private var lastReportedHeight: CGFloat = 0

        init(parent: RichInlineTextViewRepresentable) {
            self.parent = parent
        }

        @discardableResult
        func loadInlinesIntoTextView(_ inlines: [MarkdownInline], force: Bool) -> Bool {
            guard let textView, let storage = textView.textStorage else { return false }
            let signature = MarkdownSerializer.serializeInlines(inlines, escapePlainText: true)
            if !force && signature == lastSignature {
                return false
            }
            lastSignature = signature

            let selected = textView.selectedRange()
            let rendered = RichInlineConverter.toAttributedString(
                inlines,
                baseFont: parent.baseNSFont,
                palette: parent.palette,
                lineSpacing: parent.lineSpacing
            )
            storage.setAttributedString(rendered)
            let clamped = min(selected.location, storage.length)
            textView.setSelectedRange(NSRange(location: clamped, length: 0))
            textView.typingAttributes = RichInlineConverter.styledAttributes(
                from: [:],
                baseFont: parent.baseNSFont,
                palette: parent.palette,
                lineSpacing: parent.lineSpacing
            )
            recalculateHeight()
            return true
        }

        func textDidBeginEditing(_ notification: Notification) {
            guard let textView else { return }
            let controller = parent.controller
            let blockID = parent.blockID
            let onFocus = parent.onFocus
            DispatchQueue.main.async { [weak textView] in
                guard let textView else { return }
                controller.activeTextView = textView
                controller.activeBlockID = blockID
                controller.refreshFormatState(from: textView)
                onFocus?()
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView else { return }
            if textView.window?.firstResponder === textView {
                parent.controller.activeTextView = textView
                parent.controller.activeBlockID = parent.blockID
                parent.controller.refreshFormatState(from: textView)
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView, let storage = textView.textStorage else { return }
            if textView.string == "/", let onSlashTrigger = parent.onSlashTrigger {
                storage.setAttributedString(NSAttributedString(string: ""))
                lastSignature = ""
                parent.inlines = [.text("")]
                recalculateHeight()
                onSlashTrigger()
                return
            }

            isUpdatingFromTextView = true
            let parsedInlines = RichInlineConverter.toMarkdownInlines(storage)
            lastSignature = MarkdownSerializer.serializeInlines(parsedInlines, escapePlainText: true)
            parent.inlines = parsedInlines
            isUpdatingFromTextView = false
            parent.controller.refreshFormatState(from: textView)
            recalculateHeight()
        }

        func recalculateHeight() {
            guard !isRecalculatingHeight,
                  let textView,
                  let layoutManager = textView.layoutManager,
                  let container = textView.textContainer
            else { return }

            let width = textView.bounds.width
            guard width > 1 else { return }

            isRecalculatingHeight = true
            defer { isRecalculatingHeight = false }

            lastMeasuredWidth = width
            if abs(container.containerSize.width - width) > 0.5 {
                container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
            }
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container)
            let minLineHeight = ceil(parent.baseNSFont.ascender - parent.baseNSFont.descender + parent.baseNSFont.leading) + 4
            let targetHeight = max(minLineHeight, ceil(used.height) + 4)

            if abs(lastReportedHeight - targetHeight) > 0.5 || abs(parent.measuredHeight - targetHeight) > 0.5 {
                lastReportedHeight = targetHeight
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.parent.measuredHeight = targetHeight
                }
            }
        }
    }
}

/// Custom `NSTextView` supporting hardware-keycode shortcuts (`Cmd+B/I/E/Shift+X`), `Cmd+Click` links,
/// double-click inline token editing, and cross-block keyboard navigation.
public final class RichInlineNSTextView: NSTextView {
    fileprivate weak var coordinator: RichInlineTextViewRepresentable.Coordinator?

    public override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted, let coordinator {
            let controller = coordinator.parent.controller
            let blockID = coordinator.parent.blockID
            let onFocus = coordinator.parent.onFocus
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                controller.activeTextView = self
                controller.activeBlockID = blockID
                controller.refreshFormatState(from: self)
                onFocus?()
            }
        }
        return accepted
    }

    public override func layout() {
        super.layout()
        guard let coordinator else { return }
        if bounds.width > 1, abs(bounds.width - coordinator.lastMeasuredWidth) > 0.5 {
            DispatchQueue.main.async { [weak coordinator] in
                coordinator?.recalculateHeight()
            }
        }
    }

    public override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), handleCommandClick(at: event) {
            return
        }
        if event.clickCount == 2, handleDoubleClickToken(at: event) {
            return
        }
        super.mouseDown(with: event)
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        let baseMenu = super.menu(for: event) ?? NSMenu()
        let sel = selectedRange()
        if sel.length > 0, coordinator?.parent.controller.onCreateFlashcardFromSelection != nil {
            let item = NSMenuItem(
                title: "Create Flashcard from Selection…",
                action: #selector(createFlashcardFromSelectionMenu(_:)),
                keyEquivalent: ""
            )
            item.target = self
            baseMenu.insertItem(NSMenuItem.separator(), at: 0)
            baseMenu.insertItem(item, at: 0)
        }
        return baseMenu
    }

    @objc private func createFlashcardFromSelectionMenu(_ sender: Any?) {
        let sel = selectedRange()
        guard sel.length > 0 else { return }
        let selectedText = (string as NSString).substring(with: sel).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selectedText.isEmpty else { return }
        coordinator?.parent.controller.onCreateFlashcardFromSelection?(selectedText)
    }

    public override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if let coordinator {
            if flags == .command {
                switch event.keyCode {
                case 11:
                    coordinator.parent.controller.toggleBold()
                    return
                case 34:
                    coordinator.parent.controller.toggleItalic()
                    return
                case 32:
                    coordinator.parent.controller.toggleUnderline()
                    return
                case 14:
                    coordinator.parent.controller.toggleInlineCode()
                    return
                default:
                    break
                }
            } else if flags == [.command, .shift], event.keyCode == 7 {
                coordinator.parent.controller.toggleStrikethrough()
                return
            }

            if event.keyCode == 48 {
                if flags.isEmpty, let onIndent = coordinator.parent.onIndent {
                    onIndent()
                    return
                }
                if flags == .shift, let onOutdent = coordinator.parent.onOutdent {
                    onOutdent()
                    return
                }
            }

            if event.keyCode == 36 || event.keyCode == 76 {
                if flags == .shift, coordinator.parent.allowNewlines {
                    insertNewlineIgnoringFieldEditor(nil)
                    return
                }
                if flags.isEmpty {
                    if let onSplitBlock = coordinator.parent.onSplitBlock {
                        performBlockSplit(using: coordinator, onSplitBlock: onSplitBlock)
                        return
                    }
                    if !coordinator.parent.allowNewlines {
                        coordinator.parent.onSubmitLine?()
                        return
                    }
                }
            }

            if event.keyCode == 51, flags.isEmpty,
               selectedRange().location == 0, selectedRange().length == 0,
               let onDeleteAtStart = coordinator.parent.onDeleteAtStart {
                onDeleteAtStart()
                return
            }

            if event.keyCode == 126, flags.isEmpty, isCursorOnFirstVisualLine(),
               let onMoveUpOut = coordinator.parent.onMoveUpOut {
                onMoveUpOut()
                return
            }
            if event.keyCode == 125, flags.isEmpty, isCursorOnLastVisualLine(),
               let onMoveDownOut = coordinator.parent.onMoveDownOut {
                onMoveDownOut()
                return
            }
        }

        super.keyDown(with: event)
    }

    private func handleCommandClick(at event: NSEvent) -> Bool {
        guard let coordinator, let storage = textStorage, storage.length > 0 else { return false }
        let point = convert(event.locationInWindow, from: nil)
        let charIdx = characterIndexForInsertion(at: point)
        let probeIdx = min(charIdx, storage.length - 1)
        let attrs = storage.attributes(at: probeIdx, effectiveRange: nil)

        if let rawWikilink = attrs[.textraWikilinkRaw] as? String,
           let onOpenWikilink = coordinator.parent.onOpenWikilink {
            let trimmed = rawWikilink
                .replacingOccurrences(of: "![[", with: "")
                .replacingOccurrences(of: "[[", with: "")
                .replacingOccurrences(of: "]]", with: "")
            let ref = MarkdownParser.parseWikilinkInner(trimmed, raw: rawWikilink, isEmbed: rawWikilink.hasPrefix("!"), lineNumber: 1)
            onOpenWikilink(ref)
            return true
        }
        if let urlStr = attrs[.textraExternalLinkURL] as? String {
            let trimmed = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("#"), let onOpenWikilink = coordinator.parent.onOpenWikilink {
                let ref = WikilinkReference(
                    raw: "[[\(trimmed)]]",
                    target: "",
                    heading: String(trimmed.dropFirst()),
                    alias: nil,
                    isEmbed: false,
                    lineNumber: 1
                )
                onOpenWikilink(ref)
                return true
            }
            if let url = URL(string: trimmed) {
                NSWorkspace.shared.open(url)
                return true
            }
        }
        if let fnID = attrs[.textraFootnoteID] as? String,
           let onJumpToFootnote = coordinator.parent.onJumpToFootnote {
            onJumpToFootnote(fnID)
            return true
        }
        return false
    }

    private func handleDoubleClickToken(at event: NSEvent) -> Bool {
        guard let coordinator,
              let onEditInlineToken = coordinator.parent.onEditInlineToken,
              let storage = textStorage,
              storage.length > 0 else { return false }

        let point = convert(event.locationInWindow, from: nil)
        let charIdx = characterIndexForInsertion(at: point)
        let probeIdx = min(charIdx, storage.length - 1)
        let fullRange = NSRange(location: 0, length: storage.length)
        let nsText = storage.string as NSString

        var tokenRange = NSRange(location: NSNotFound, length: 0)
        if let url = storage.attribute(.textraExternalLinkURL, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            let label = nsText.substring(with: tokenRange)
            onEditInlineToken(EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .externalLink(label: label, url: url)))
            return true
        }
        if let raw = storage.attribute(.textraWikilinkRaw, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            let display = nsText.substring(with: tokenRange)
            onEditInlineToken(EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .wikilink(raw: raw, display: display)))
            return true
        }
        if let color = storage.attribute(.textraBadgeColor, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            let label = nsText.substring(with: tokenRange)
            onEditInlineToken(EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .badge(color: color == "default" ? "green" : color, label: label)))
            return true
        }
        if let latex = storage.attribute(.textraInlineMath, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            onEditInlineToken(EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .inlineMath(latex: latex)))
            return true
        }
        if let tag = storage.attribute(.textraTag, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            onEditInlineToken(EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .tag(name: tag)))
            return true
        }
        return false
    }

    private func performBlockSplit(
        using coordinator: RichInlineTextViewRepresentable.Coordinator,
        onSplitBlock: ([MarkdownInline], [MarkdownInline]) -> Void
    ) {
        guard let storage = textStorage else {
            onSplitBlock([.text("")], [.text("")])
            return
        }
        let sel = selectedRange()
        let splitLoc = min(max(0, sel.location), storage.length)
        let endOfSel = min(splitLoc + sel.length, storage.length)
        let beforeAttr = storage.attributedSubstring(from: NSRange(location: 0, length: splitLoc))
        let afterAttr = storage.attributedSubstring(from: NSRange(location: endOfSel, length: max(0, storage.length - endOfSel)))

        let beforeInlines = RichInlineConverter.toMarkdownInlines(beforeAttr)
        let afterInlines = RichInlineConverter.toMarkdownInlines(afterAttr)
        onSplitBlock(beforeInlines, afterInlines)
    }

    private func isCursorOnFirstVisualLine() -> Bool {
        guard let storage = textStorage, storage.length > 0,
              let layoutManager, let container = textContainer else { return true }
        layoutManager.ensureLayout(for: container)
        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else { return true }

        let charLoc = min(selectedRange().location, storage.length)
        if charLoc == 0 { return true }
        let glyphIdx = min(layoutManager.glyphIndexForCharacter(at: min(charLoc, storage.length - 1)), glyphCount - 1)
        let firstLineRect = layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let curLineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIdx, effectiveRange: nil)
        return abs(curLineRect.minY - firstLineRect.minY) < 1.0 && charLoc < storage.length
            ? true
            : (charLoc == storage.length && abs(curLineRect.minY - firstLineRect.minY) < 1.0 && !string.hasSuffix("\n"))
    }

    private func isCursorOnLastVisualLine() -> Bool {
        guard let storage = textStorage, storage.length > 0,
              let layoutManager, let container = textContainer else { return true }
        layoutManager.ensureLayout(for: container)
        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else { return true }

        let charLoc = min(selectedRange().location, storage.length)
        if charLoc >= storage.length { return true }
        let glyphIdx = min(layoutManager.glyphIndexForCharacter(at: charLoc), glyphCount - 1)
        let lastLineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphCount - 1, effectiveRange: nil)
        let curLineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIdx, effectiveRange: nil)
        return abs(curLineRect.minY - lastLineRect.minY) < 1.0 && !string.hasSuffix("\n")
    }
}

#elseif os(iOS)

// MARK: - iOS & iPadOS UIKit Rich Inline Editor

private struct RichInlineUITextViewRepresentable: UIViewRepresentable {
    let blockID: UUID
    @Binding var inlines: [MarkdownInline]
    let baseNSFont: UIFont
    let palette: TextraThemePalette
    let controller: RichInlineEditorController
    let lineSpacing: CGFloat
    let allowNewlines: Bool
    let onSubmitLine: (() -> Void)?
    let onSplitBlock: ((_ before: [MarkdownInline], _ after: [MarkdownInline]) -> Void)?
    let onDeleteAtStart: (() -> Void)?
    let onMoveUpOut: (() -> Void)?
    let onMoveDownOut: (() -> Void)?
    let onIndent: (() -> Void)?
    let onOutdent: (() -> Void)?
    let onFocus: (() -> Void)?
    let onSlashTrigger: (() -> Void)?
    let onOpenWikilink: ((WikilinkReference) -> Void)?
    let onJumpToFootnote: ((String) -> Void)?
    let onEditInlineToken: ((EditableInlineToken) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> RichInlineUITextView {
        let textView = RichInlineUITextView()
        textView.coordinator = context.coordinator
        textView.delegate = context.coordinator
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.textContainerInset = UIEdgeInsets(top: 1, left: 0, bottom: 1, right: 0)
        textView.textContainer.lineFragmentPadding = 0
        textView.tintColor = UIColor(palette.accent)
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let toolbar = context.coordinator.makeToolbar(accentColor: UIColor(palette.accent))
        toolbar.setUnderlineVisible(controller.allowsUnderlineTags)
        textView.inputAccessoryView = toolbar

        let doubleTap = UITapGestureRecognizer(target: textView, action: #selector(RichInlineUITextView.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delaysTouchesBegan = false
        textView.addGestureRecognizer(doubleTap)

        context.coordinator.textView = textView
        controller.register(textView: textView, for: blockID)
        context.coordinator.lastEmittedSignature = MarkdownSerializer.serializeInlines(inlines, escapePlainText: true)
        context.coordinator.loadInlinesIntoTextView(inlines, force: true)
        return textView
    }

    func updateUIView(_ textView: RichInlineUITextView, context: Context) {
        let oldParent = context.coordinator.parent
        let oldBlockID = oldParent.blockID
        let fontChanged = oldParent.baseNSFont != baseNSFont
            || oldParent.lineSpacing != lineSpacing
            || oldParent.palette.primaryText != palette.primaryText
            || oldParent.palette.accent != palette.accent
            || oldParent.palette.wikilink != palette.wikilink
        context.coordinator.parent = self
        if oldBlockID != blockID {
            controller.unregister(blockID: oldBlockID, textView: textView)
        }
        controller.register(textView: textView, for: blockID)
        textView.tintColor = UIColor(palette.accent)
        context.coordinator.toolbar?.updateAccentColor(UIColor(palette.accent))
        context.coordinator.toolbar?.setUnderlineVisible(controller.allowsUnderlineTags)
        if textView.markedTextRange == nil && !context.coordinator.isUpdatingFromTextView {
            let incomingSig = MarkdownSerializer.serializeInlines(inlines, escapePlainText: true)
            if fontChanged || incomingSig != context.coordinator.lastEmittedSignature {
                context.coordinator.lastEmittedSignature = incomingSig
                context.coordinator.loadInlinesIntoTextView(inlines, force: fontChanged)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: RichInlineUITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.bounds.width
        let effectiveWidth = width > 1 ? width : 320
        let fitting = uiView.sizeThatFits(CGSize(width: effectiveWidth, height: .greatestFiniteMagnitude))
        let minHeight = ceil(baseNSFont.lineHeight) + 4
        return CGSize(width: width > 1 ? width : fitting.width, height: max(minHeight, ceil(fitting.height)))
    }

    static func dismantleUIView(_ textView: RichInlineUITextView, coordinator: Coordinator) {
        coordinator.flushPendingSync()
        coordinator.parent.controller.unregister(blockID: coordinator.parent.blockID, textView: textView)
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: RichInlineUITextViewRepresentable
        weak var textView: RichInlineUITextView?
        var toolbar: IOSMarkdownKeyboardToolbar?
        var isUpdatingFromTextView = false
        private var lastSignature: String = ""
        fileprivate var lastEmittedSignature: String = ""
        private var lastMeasuredHeight: CGFloat = 0
        private var pendingSyncWorkItem: DispatchWorkItem?

        init(parent: RichInlineUITextViewRepresentable) {
            self.parent = parent
        }

        func makeToolbar(accentColor: UIColor) -> IOSMarkdownKeyboardToolbar {
            let actions = IOSMarkdownToolbarActions()
            actions.onBold = { [weak self] in self?.parent.controller.toggleBold() }
            actions.onItalic = { [weak self] in self?.parent.controller.toggleItalic() }
            actions.onUnderline = { [weak self] in self?.parent.controller.toggleUnderline() }
            actions.onStrikethrough = { [weak self] in self?.parent.controller.toggleStrikethrough() }
            actions.onCode = { [weak self] in self?.parent.controller.toggleInlineCode() }
            actions.onHighlight = { [weak self] in
                guard let self else { return }
                let isHighlighted = self.parent.controller.currentFormat.highlightColor != nil
                self.parent.controller.setHighlight(color: isHighlighted ? nil : "yellow")
            }
            actions.onSelectHighlightColor = { [weak self] color in
                self?.parent.controller.setHighlight(color: color)
            }
            if let onIndent = parent.onIndent {
                actions.onIndent = onIndent
            }
            if let onOutdent = parent.onOutdent {
                actions.onOutdent = onOutdent
            }
            actions.onUndo = { [weak self] in self?.textView?.undoManager?.undo() }
            actions.onRedo = { [weak self] in self?.textView?.undoManager?.redo() }
            actions.onDismissKeyboard = { [weak self] in self?.textView?.resignFirstResponder() }

            let bar = IOSMarkdownKeyboardToolbar(
                actions: actions,
                showsLineStructureActions: false,
                accentColor: accentColor
            )
            self.toolbar = bar
            return bar
        }

        func loadInlinesIntoTextView(_ inlines: [MarkdownInline], force: Bool) {
            guard let textView else { return }
            let signature = MarkdownSerializer.serializeInlines(inlines, escapePlainText: true)
            if !force && signature == lastSignature {
                return
            }
            lastSignature = signature

            let selected = textView.selectedRange
            let rendered = RichInlineConverter.toAttributedString(
                inlines,
                baseFont: parent.baseNSFont,
                palette: parent.palette,
                lineSpacing: parent.lineSpacing
            )
            let storage = textView.textStorage
            storage.setAttributedString(rendered)
            let clamped = min(selected.location, storage.length)
            textView.selectedRange = NSRange(location: clamped, length: 0)
            textView.typingAttributes = RichInlineConverter.styledAttributes(
                from: [:],
                baseFont: parent.baseNSFont,
                palette: parent.palette,
                lineSpacing: parent.lineSpacing
            )
            textView.invalidateIntrinsicContentSize()
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            guard let richView = textView as? RichInlineUITextView else { return }
            parent.controller.activeTextView = richView
            parent.controller.activeBlockID = parent.blockID
            parent.controller.refreshFormatState(from: richView)
            parent.onFocus?()
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            flushPendingSync()
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard let richView = textView as? RichInlineUITextView, richView.isFirstResponder else { return }
            parent.controller.activeTextView = richView
            parent.controller.activeBlockID = parent.blockID
            parent.controller.refreshFormatState(from: richView)
        }

        func textViewDidChange(_ textView: UITextView) {
            guard let richView = textView as? RichInlineUITextView else { return }
            let storage = richView.textStorage
            if richView.markedTextRange != nil {
                invalidateHeightIfNeeded(for: richView)
                return
            }
            if richView.text == "/", let onSlashTrigger = parent.onSlashTrigger {
                pendingSyncWorkItem?.cancel()
                pendingSyncWorkItem = nil
                storage.setAttributedString(NSAttributedString(string: ""))
                lastSignature = ""
                lastEmittedSignature = ""
                parent.inlines = [.text("")]
                invalidateHeightIfNeeded(for: richView)
                onSlashTrigger()
                return
            }

            parent.controller.refreshFormatState(from: richView)
            invalidateHeightIfNeeded(for: richView)

            pendingSyncWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.flushPendingSync()
            }
            pendingSyncWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: item)
        }

        func flushPendingSync() {
            pendingSyncWorkItem?.cancel()
            pendingSyncWorkItem = nil
            guard let richView = textView else { return }
            let parsedInlines = RichInlineConverter.toMarkdownInlines(richView.textStorage)
            let sig = MarkdownSerializer.serializeInlines(parsedInlines, escapePlainText: true)
            guard sig != lastEmittedSignature else { return }
            isUpdatingFromTextView = true
            lastSignature = sig
            lastEmittedSignature = sig
            parent.inlines = parsedInlines
            isUpdatingFromTextView = false
        }

        private func invalidateHeightIfNeeded(for richView: RichInlineUITextView) {
            let width = richView.bounds.width > 1 ? richView.bounds.width : 320
            let measured = ceil(richView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
            if abs(measured - lastMeasuredHeight) > 0.5 {
                lastMeasuredHeight = measured
                richView.invalidateIntrinsicContentSize()
            }
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            if text == "\n" {
                flushPendingSync()
                if let onSplitBlock = parent.onSplitBlock {
                    (textView as? RichInlineUITextView)?.performBlockSplit(onSplitBlock: onSplitBlock)
                    return false
                }
                if !parent.allowNewlines {
                    parent.onSubmitLine?()
                    return false
                }
            }
            return true
        }

        func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard let richView = textView as? RichInlineUITextView else { return UIMenu(children: suggestedActions) }
            var extras: [UIMenuElement] = []

            if let linkAction = richView.makeOpenLinkMenuAction(at: range.location) {
                extras.append(linkAction)
            }
            if let editAction = richView.makeEditTokenMenuAction(at: range.location) {
                extras.append(editAction)
            }
            if range.length > 0, parent.controller.onCreateFlashcardFromSelection != nil {
                let nsText = (richView.text ?? "") as NSString
                if NSMaxRange(range) <= nsText.length {
                    let selected = nsText.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !selected.isEmpty {
                        extras.append(UIAction(title: "Create Flashcard…", image: UIImage(systemName: "plus.rectangle.on.rectangle")) { [weak self] _ in
                            self?.parent.controller.onCreateFlashcardFromSelection?(selected)
                        })
                    }
                }
            }

            guard !extras.isEmpty else { return UIMenu(children: suggestedActions) }
            return UIMenu(children: extras + suggestedActions)
        }
    }
}

/// Custom `UITextView` supporting iOS/iPadOS rich inline editing, token inspection, and hardware shortcuts.
public final class RichInlineUITextView: UITextView {
    fileprivate weak var coordinator: RichInlineUITextViewRepresentable.Coordinator?

    public override var keyCommands: [UIKeyCommand]? {
        let base = super.keyCommands ?? []
        return base + [
            UIKeyCommand(input: "b", modifierFlags: .command, action: #selector(handleCmdB)),
            UIKeyCommand(input: "i", modifierFlags: .command, action: #selector(handleCmdI)),
            UIKeyCommand(input: "u", modifierFlags: .command, action: #selector(handleCmdU)),
            UIKeyCommand(input: "e", modifierFlags: .command, action: #selector(handleCmdE)),
            UIKeyCommand(input: "x", modifierFlags: [.command, .shift], action: #selector(handleCmdShiftX)),
        ]
    }

    @objc private func handleCmdB() { coordinator?.parent.controller.toggleBold() }
    @objc private func handleCmdI() { coordinator?.parent.controller.toggleItalic() }
    @objc private func handleCmdU() { coordinator?.parent.controller.toggleUnderline() }
    @objc private func handleCmdE() { coordinator?.parent.controller.toggleInlineCode() }
    @objc private func handleCmdShiftX() { coordinator?.parent.controller.toggleStrikethrough() }

    public override func deleteBackward() {
        if selectedRange.location == 0, selectedRange.length == 0,
           let onDeleteAtStart = coordinator?.parent.onDeleteAtStart {
            coordinator?.flushPendingSync()
            onDeleteAtStart()
            return
        }
        super.deleteBackward()
    }

    @objc fileprivate func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        guard let coordinator,
              let onEditInlineToken = coordinator.parent.onEditInlineToken,
              textStorage.length > 0 else { return }
        let point = recognizer.location(in: self)
        guard let pos = closestPosition(to: point) else { return }
        let charIdx = offset(from: beginningOfDocument, to: pos)
        if let token = editableToken(at: charIdx) {
            onEditInlineToken(token)
        }
    }

    fileprivate func makeOpenLinkMenuAction(at location: Int) -> UIAction? {
        guard let coordinator, textStorage.length > 0 else { return nil }
        let probeIdx = min(max(0, location), textStorage.length - 1)
        let attrs = textStorage.attributes(at: probeIdx, effectiveRange: nil)

        if let rawWikilink = attrs[.textraWikilinkRaw] as? String,
           let onOpenWikilink = coordinator.parent.onOpenWikilink {
            let trimmed = rawWikilink
                .replacingOccurrences(of: "![[", with: "")
                .replacingOccurrences(of: "[[", with: "")
                .replacingOccurrences(of: "]]", with: "")
            let ref = MarkdownParser.parseWikilinkInner(trimmed, raw: rawWikilink, isEmbed: rawWikilink.hasPrefix("!"), lineNumber: 1)
            return UIAction(title: "Open [[\(ref.target)]]", image: UIImage(systemName: "arrow.up.right.square")) { _ in
                onOpenWikilink(ref)
            }
        }
        if let urlStr = attrs[.textraExternalLinkURL] as? String {
            let trimmed = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("#"), let onOpenWikilink = coordinator.parent.onOpenWikilink {
                let ref = WikilinkReference(
                    raw: "[[\(trimmed)]]",
                    target: "",
                    heading: String(trimmed.dropFirst()),
                    alias: nil,
                    isEmbed: false,
                    lineNumber: 1
                )
                return UIAction(title: "Jump to Heading", image: UIImage(systemName: "arrow.down.to.line")) { _ in
                    onOpenWikilink(ref)
                }
            }
            if let url = URL(string: trimmed) {
                return UIAction(title: "Open Link", image: UIImage(systemName: "safari")) { _ in
                    TextraPlatformActions.openExternalURL(url)
                }
            }
        }
        if let fnID = attrs[.textraFootnoteID] as? String,
           let onJumpToFootnote = coordinator.parent.onJumpToFootnote {
            return UIAction(title: "Jump to Footnote [\(fnID)]", image: UIImage(systemName: "arrow.down.to.line")) { _ in
                onJumpToFootnote(fnID)
            }
        }
        return nil
    }

    fileprivate func makeEditTokenMenuAction(at location: Int) -> UIAction? {
        guard let onEditInlineToken = coordinator?.parent.onEditInlineToken,
              let token = editableToken(at: location) else { return nil }
        return UIAction(title: "Edit Token…", image: UIImage(systemName: "pencil")) { _ in
            onEditInlineToken(token)
        }
    }

    private func editableToken(at charIdx: Int) -> EditableInlineToken? {
        guard let coordinator, textStorage.length > 0 else { return nil }
        let probeIdx = min(max(0, charIdx), textStorage.length - 1)
        let fullRange = NSRange(location: 0, length: textStorage.length)
        let nsText = textStorage.string as NSString
        var tokenRange = NSRange(location: NSNotFound, length: 0)

        if let url = textStorage.attribute(.textraExternalLinkURL, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            let label = nsText.substring(with: tokenRange)
            return EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .externalLink(label: label, url: url))
        }
        if let raw = textStorage.attribute(.textraWikilinkRaw, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            let display = nsText.substring(with: tokenRange)
            return EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .wikilink(raw: raw, display: display))
        }
        if let color = textStorage.attribute(.textraBadgeColor, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            let label = nsText.substring(with: tokenRange)
            return EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .badge(color: color == "default" ? "green" : color, label: label))
        }
        if let latex = textStorage.attribute(.textraInlineMath, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            return EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .inlineMath(latex: latex))
        }
        if let tag = textStorage.attribute(.textraTag, at: probeIdx, longestEffectiveRange: &tokenRange, in: fullRange) as? String {
            return EditableInlineToken(blockID: coordinator.parent.blockID, range: tokenRange, kind: .tag(name: tag))
        }
        return nil
    }

    fileprivate func performBlockSplit(onSplitBlock: ([MarkdownInline], [MarkdownInline]) -> Void) {
        let storage = textStorage
        let sel = selectedRange
        let splitLoc = min(max(0, sel.location), storage.length)
        let endOfSel = min(splitLoc + sel.length, storage.length)
        let beforeAttr = storage.attributedSubstring(from: NSRange(location: 0, length: splitLoc))
        let afterAttr = storage.attributedSubstring(from: NSRange(location: endOfSel, length: max(0, storage.length - endOfSel)))

        let beforeInlines = RichInlineConverter.toMarkdownInlines(beforeAttr)
        let afterInlines = RichInlineConverter.toMarkdownInlines(afterAttr)
        onSplitBlock(beforeInlines, afterInlines)
    }
}
#endif
