//
//  WatchMarkdownRendererView.swift
//  TextraWatch Watch App
//
//  Lightweight watchOS Markdown AST renderer built on Textra's pure-Swift MarkdownParser,
//  supporting rich inline styles, interactive task checkboxes, and cached image/placeholder cards.
//

import SwiftUI
import WatchKit
import UIKit

struct WatchMarkdownRendererView: View {
    let note: WatchNoteSnapshot
    let markdown: String
    @Bindable var store: WatchStore
    @Bindable var sessionManager: WatchSessionManager

    @State private var zoomedImageURL: URL?

    var body: some View {
        let document = MarkdownParser.parse(markdown, syntax: .allEnabled)
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(document.blocks) { block in
                WatchBlockNodeView(
                    block: block,
                    note: note,
                    store: store,
                    onToggleTask: { lineNumber, plainText, currentlyChecked in
                        WKInterfaceDevice.current().play(.click)
                        let taskSnapshot = WatchTaskSnapshot(
                            id: "\(note.relativePath):\(lineNumber)",
                            noteRelativePath: note.relativePath,
                            noteTitle: note.title,
                            lineNumber: lineNumber,
                            text: plainText,
                            isCompleted: currentlyChecked
                        )
                        sessionManager.sendTaskToggle(taskSnapshot, newCompleted: !currentlyChecked)
                    },
                    onOpenImage: { url in
                        zoomedImageURL = url
                    }
                )
            }
        }
        .sheet(item: Binding(
            get: { zoomedImageURL.map { IdentifiableURL(url: $0) } },
            set: { zoomedImageURL = $0?.url }
        )) { item in
            WatchZoomedImageView(url: item.url)
        }
    }
}

private struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.path }
}

private struct WatchBlockNodeView: View {
    let block: MarkdownBlock
    let note: WatchNoteSnapshot
    let store: WatchStore
    let onToggleTask: (Int, String, Bool) -> Void
    let onOpenImage: (URL) -> Void

    var body: some View {
        switch block {
        case .heading(_, let level, let inlines, _):
            let baseFont: Font = switch level {
            case 1: .title3.weight(.bold)
            case 2: .headline.weight(.bold)
            default: .subheadline.weight(.semibold)
            }
            Text(buildAttributedString(from: inlines, baseColor: .primary))
                .font(baseFont)
                .padding(.top, level == 1 ? 4 : 2)

        case .paragraph(_, let inlines, _):
            let extractedImages = extractParagraphImages(from: inlines)
            VStack(alignment: .leading, spacing: 6) {
                if !inlinesOnlyTextIsEmpty(inlines) {
                    Text(buildAttributedString(from: inlines, baseColor: .primary))
                        .font(.body)
                }
                ForEach(extractedImages, id: \.self) { imgTarget in
                    WatchImageBlockView(
                        target: imgTarget,
                        note: note,
                        store: store,
                        onOpenImage: onOpenImage
                    )
                }
            }

        case .bulletList(_, let items, _):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                                .font(.body.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                            Text(buildAttributedString(from: item.inlines, baseColor: .primary))
                                .font(.body)
                        }
                        ForEach(item.children) { child in
                            WatchBlockNodeView(
                                block: child,
                                note: note,
                                store: store,
                                onToggleTask: onToggleTask,
                                onOpenImage: onOpenImage
                            )
                            .padding(.leading, 10)
                        }
                    }
                }
            }

        case .orderedList(_, let start, let items, _):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .top, spacing: 5) {
                            Text("\(start + idx).")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Text(buildAttributedString(from: item.inlines, baseColor: .primary))
                                .font(.body)
                        }
                        ForEach(item.children) { child in
                            WatchBlockNodeView(
                                block: child,
                                note: note,
                                store: store,
                                onToggleTask: onToggleTask,
                                onOpenImage: onOpenImage
                            )
                            .padding(.leading, 10)
                        }
                    }
                }
            }

        case .taskList(_, let items, _, _):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(items) { item in
                    let plain = MarkdownInline.plainText(from: item.inlines)
                    Button {
                        onToggleTask(item.lineNumber, plain, item.isChecked)
                    } label: {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                                .font(.body)
                                .foregroundStyle(item.isChecked ? Color.green : Color.accentColor)
                                .padding(.top, 1)
                            Text(buildAttributedString(
                                from: item.inlines,
                                baseColor: item.isChecked ? .secondary : .primary,
                                forceStrike: item.isChecked
                            ))
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

        case .blockquote(_, let blocks, _):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(blocks) { nested in
                    WatchBlockNodeView(
                        block: nested,
                        note: note,
                        store: store,
                        onToggleTask: onToggleTask,
                        onOpenImage: onOpenImage
                    )
                }
            }
            .padding(.leading, 8)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.6))
                    .frame(width: 2)
            }

        case .callout(_, let type, let title, _, _, let blocks, _):
            VStack(alignment: .leading, spacing: 4) {
                Text(title.isEmpty ? type.capitalized : title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                ForEach(blocks) { nested in
                    WatchBlockNodeView(
                        block: nested,
                        note: note,
                        store: store,
                        onToggleTask: onToggleTask,
                        onOpenImage: onOpenImage
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

        case .codeBlock(_, let language, let code, _):
            VStack(alignment: .leading, spacing: 3) {
                if let language, !language.isEmpty {
                    Text(language.uppercased())
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(code)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.primary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

        case .table(_, let headers, _, let rows, _):
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        ForEach(headers.indices, id: \.self) { idx in
                            Text(MarkdownInline.plainText(from: headers[idx]))
                                .font(.caption2.weight(.bold))
                                .frame(minWidth: 54, alignment: .leading)
                        }
                    }
                    Divider()
                    ForEach(rows.indices, id: \.self) { rIdx in
                        HStack(spacing: 10) {
                            ForEach(rows[rIdx].indices, id: \.self) { cIdx in
                                Text(MarkdownInline.plainText(from: rows[rIdx][cIdx]))
                                    .font(.caption2)
                                    .frame(minWidth: 54, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .padding(6)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))

        case .horizontalRule:
            Divider()

        case .details(_, let summary, let defaultOpen, let blocks, _):
            WatchDetailsBlockView(
                summary: summary,
                initiallyOpen: defaultOpen,
                note: note,
                store: store,
                onToggleTask: onToggleTask,
                onOpenImage: onOpenImage,
                blocks: blocks
            )

        case .columns(_, let cols, _):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(cols.indices, id: \.self) { cIdx in
                    ForEach(cols[cIdx]) { nested in
                        WatchBlockNodeView(
                            block: nested,
                            note: note,
                            store: store,
                            onToggleTask: onToggleTask,
                            onOpenImage: onOpenImage
                        )
                    }
                }
            }

        case .tabs(_, let sections, _):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(sections) { sec in
                    Text(sec.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    ForEach(sec.blocks) { nested in
                        WatchBlockNodeView(
                            block: nested,
                            note: note,
                            store: store,
                            onToggleTask: onToggleTask,
                            onOpenImage: onOpenImage
                        )
                    }
                }
            }

        case .progressBar(_, let label, let percentage, _):
            VStack(alignment: .leading, spacing: 3) {
                if let label, !label.isEmpty {
                    Text(label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: min(max(percentage / 100.0, 0), 1))
            }

        case .mathBlock(_, let latex, _):
            Text(LaTeXParser.plainUnicodePreview(latex))
                .font(.caption.monospaced())
                .padding(6)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))

        case .embed(_, let ref, _):
            if isImagePath(ref.target) {
                WatchImageBlockView(
                    target: ref.target,
                    note: note,
                    store: store,
                    onOpenImage: onOpenImage
                )
            } else {
                Label(ref.target, systemImage: "link")
                    .font(.caption2)
                    .foregroundStyle(Color.accentColor)
                    .padding(6)
                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
            }

        case .htmlBlock(_, let rawHTML, _):
            let plain = rawHTML
                .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !plain.isEmpty {
                Text(plain)
                    .font(.callout)
            }
        }
    }

    private func isImagePath(_ path: String) -> Bool {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "bmp"].contains(ext)
    }

    private func extractParagraphImages(from inlines: [MarkdownInline]) -> [String] {
        var targets: [String] = []
        for inline in inlines {
            switch inline {
            case .markdownLink(_, let dest) where isImagePath(dest):
                targets.append(dest)
            case .wikilink(let ref) where isImagePath(ref.target):
                targets.append(ref.target)
            case .styledHTML(let tag, let attrs, _) where tag.lowercased() == "img":
                if let src = attrs["src"], !src.isEmpty {
                    targets.append(src)
                }
            default:
                break
            }
        }
        return targets
    }

    private func inlinesOnlyTextIsEmpty(_ inlines: [MarkdownInline]) -> Bool {
        let txt = MarkdownInline.plainText(from: inlines).trimmingCharacters(in: .whitespacesAndNewlines)
        return txt.isEmpty
    }

    private func buildAttributedString(
        from inlines: [MarkdownInline],
        baseColor: Color,
        forceStrike: Bool = false
    ) -> AttributedString {
        var result = AttributedString()
        for inline in inlines {
            result.append(convertInline(inline, baseColor: baseColor, forceStrike: forceStrike))
        }
        return result
    }

    private func convertInline(
        _ inline: MarkdownInline,
        baseColor: Color,
        forceStrike: Bool
    ) -> AttributedString {
        switch inline {
        case .text(let string):
            var attr = AttributedString(string)
            attr.foregroundColor = baseColor
            if forceStrike {
                attr.strikethroughStyle = .single
            }
            return attr

        case .bold(let inner):
            var sub = buildAttributedString(from: inner, baseColor: baseColor, forceStrike: forceStrike)
            for run in sub.runs {
                sub[run.range].inlinePresentationIntent = (run.inlinePresentationIntent ?? []).union(.stronglyEmphasized)
            }
            return sub

        case .italic(let inner):
            var sub = buildAttributedString(from: inner, baseColor: baseColor, forceStrike: forceStrike)
            for run in sub.runs {
                sub[run.range].inlinePresentationIntent = (run.inlinePresentationIntent ?? []).union(.emphasized)
            }
            return sub

        case .underline(let inner):
            var sub = buildAttributedString(from: inner, baseColor: baseColor, forceStrike: forceStrike)
            sub.underlineStyle = .single
            return sub

        case .strikethrough(let inner):
            var sub = buildAttributedString(from: inner, baseColor: baseColor, forceStrike: true)
            sub.strikethroughStyle = .single
            return sub

        case .inlineCode(let code):
            var attr = AttributedString(code)
            attr.font = .system(.footnote, design: .monospaced)
            attr.backgroundColor = Color.white.opacity(0.14)
            return attr

        case .highlight(let colorName, let inner):
            var sub = buildAttributedString(from: inner, baseColor: .black, forceStrike: forceStrike)
            sub.backgroundColor = highlightColor(named: colorName)
            return sub

        case .superscript(let inner), .subscriptText(let inner):
            return buildAttributedString(from: inner, baseColor: baseColor, forceStrike: forceStrike)

        case .keyboard(let key):
            var attr = AttributedString("[\(key)]")
            attr.font = .system(.caption2, design: .monospaced)
            return attr

        case .badge(let colorName, let label):
            var attr = AttributedString(" \(label) ")
            attr.backgroundColor = highlightColor(named: colorName).opacity(0.35)
            return attr

        case .wikilink(let ref):
            var attr = AttributedString(ref.alias ?? ref.target)
            attr.foregroundColor = Color.accentColor
            return attr

        case .markdownLink(let label, let dest):
            if isImagePath(dest) {
                return AttributedString()
            }
            var attr = AttributedString(label.isEmpty ? dest : label)
            attr.foregroundColor = Color.accentColor
            attr.underlineStyle = .single
            return attr

        case .footnoteRef(let id):
            var attr = AttributedString("[\(id)]")
            attr.foregroundColor = Color.accentColor
            return attr

        case .inlineMath(let latex):
            var attr = AttributedString(LaTeXParser.plainUnicodePreview(latex))
            attr.font = .system(.footnote, design: .monospaced)
            return attr

        case .tag(let name):
            var attr = AttributedString("#\(name)")
            attr.foregroundColor = Color.accentColor
            return attr

        case .styledHTML(let tag, _, let children):
            if tag.lowercased() == "img" {
                return AttributedString()
            }
            var sub = buildAttributedString(from: children, baseColor: baseColor, forceStrike: forceStrike)
            let low = tag.lowercased()
            if low == "b" || low == "strong" {
                for run in sub.runs {
                    sub[run.range].inlinePresentationIntent = (run.inlinePresentationIntent ?? []).union(.stronglyEmphasized)
                }
            } else if low == "i" || low == "em" {
                for run in sub.runs {
                    sub[run.range].inlinePresentationIntent = (run.inlinePresentationIntent ?? []).union(.emphasized)
                }
            } else if low == "s" || low == "del" || low == "strike" {
                sub.strikethroughStyle = .single
            } else if low == "u" || low == "ins" {
                sub.underlineStyle = .single
            }
            return sub

        case .inlineHTMLVoid(let tag, _):
            return tag.lowercased() == "br" ? AttributedString("\n") : AttributedString()

        case .softBreak:
            return AttributedString(" ")
        }
    }

    private func highlightColor(named name: String?) -> Color {
        switch name?.lowercased() {
        case "purple": return .purple.opacity(0.7)
        case "blue": return .blue.opacity(0.7)
        case "green": return .green.opacity(0.7)
        case "pink", "red": return .pink.opacity(0.7)
        case "orange": return .orange.opacity(0.7)
        default: return .yellow.opacity(0.85)
        }
    }
}

private struct WatchDetailsBlockView: View {
    let summary: String
    let initiallyOpen: Bool
    let note: WatchNoteSnapshot
    let store: WatchStore
    let onToggleTask: (Int, String, Bool) -> Void
    let onOpenImage: (URL) -> Void
    let blocks: [MarkdownBlock]

    @State private var isExpanded: Bool = false

    init(
        summary: String,
        initiallyOpen: Bool,
        note: WatchNoteSnapshot,
        store: WatchStore,
        onToggleTask: @escaping (Int, String, Bool) -> Void,
        onOpenImage: @escaping (URL) -> Void,
        blocks: [MarkdownBlock]
    ) {
        self.summary = summary
        self.initiallyOpen = initiallyOpen
        self.note = note
        self.store = store
        self.onToggleTask = onToggleTask
        self.onOpenImage = onOpenImage
        self.blocks = blocks
        _isExpanded = State(initialValue: initiallyOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(summary)
                        .font(.callout.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(blocks) { nested in
                        WatchBlockNodeView(
                            block: nested,
                            note: note,
                            store: store,
                            onToggleTask: onToggleTask,
                            onOpenImage: onOpenImage
                        )
                    }
                }
                .padding(.leading, 10)
            }
        }
        .padding(7)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct WatchImageBlockView: View {
    let target: String
    let note: WatchNoteSnapshot
    let store: WatchStore
    let onOpenImage: (URL) -> Void

    private var resolvedAssetPath: String {
        if let exact = note.imageAssetPaths.first(where: { $0 == target }) {
            return exact
        }
        let targetName = URL(fileURLWithPath: target).lastPathComponent.lowercased()
        if let byName = note.imageAssetPaths.first(where: {
            URL(fileURLWithPath: $0).lastPathComponent.lowercased() == targetName
        }) {
            return byName
        }
        return target
    }

    private var displayFilename: String {
        URL(fileURLWithPath: resolvedAssetPath).lastPathComponent
    }

    var body: some View {
        if store.imageCacheMode == .cachedThumbnails,
           let cachedURL = store.cachedImageURL(for: resolvedAssetPath),
           let uiImage = UIImage(contentsOfFile: cachedURL.path) {
            Button {
                onOpenImage(cachedURL)
            } label: {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 130)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 6) {
                Image(systemName: "photo")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(displayFilename)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

private struct WatchZoomedImageView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack {
            if let uiImage = UIImage(contentsOfFile: url.path) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
            } else {
                Label("Image unavailable", systemImage: "photo")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }
            }
        }
    }
}
