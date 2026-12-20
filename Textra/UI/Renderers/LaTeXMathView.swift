//
//  LaTeXMathView.swift
//  Textra
//
//  Pure-Swift native SwiftUI math renderer for parsed LaTeX MathNode ASTs.
//

import SwiftUI

/// Renders LaTeX math expressions natively using SwiftUI layout primitives (zero WebView/JS).
public struct LaTeXMathView: View {
    public let latex: String
    public let isDisplay: Bool
    public let palette: TextraThemePalette
    public let fontSize: Double

    public init(
        latex: String,
        isDisplay: Bool = true,
        palette: TextraThemePalette,
        fontSize: Double
    ) {
        self.latex = latex
        self.isDisplay = isDisplay
        self.palette = palette
        self.fontSize = fontSize
    }

    public var body: some View {
        let nodes = LaTeXParser.parse(latex)
        let mathView = MathSequenceView(
            nodes: nodes,
            fontSize: isDisplay ? fontSize + 2 : fontSize,
            palette: palette
        )

        if isDisplay {
            ScrollView(.horizontal, showsIndicators: false) {
                mathView
                    .padding(.vertical, 10)
                    .padding(.horizontal, 16)
                    .frame(minWidth: 120)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(palette.border, lineWidth: 1)
            )
        } else {
            mathView
        }
    }
}

private struct MathSequenceView: View {
    let nodes: [MathNode]
    let fontSize: Double
    let palette: TextraThemePalette

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(nodes.enumerated()), id: \.offset) { _, node in
                MathNodeView(node: node, fontSize: fontSize, palette: palette)
            }
        }
    }
}

private struct MathNodeView: View {
    let node: MathNode
    let fontSize: Double
    let palette: TextraThemePalette

    var body: some View {
        switch node {
        case .text(let str):
            let base = Font.system(size: fontSize, design: .serif)
            Text(str)
                .font(str.allSatisfy(\.isLetter) ? base.italic() : base)
                .foregroundStyle(palette.primaryText)

        case .symbol(let sym):
            Text(sym)
                .font(.system(size: fontSize, design: .serif))
                .foregroundStyle(palette.primaryText)

        case .operatorSymbol(let op):
            Text(op)
                .font(.system(size: op.count == 1 ? fontSize * 1.35 : fontSize, design: .serif))
                .foregroundStyle(palette.primaryText)
                .padding(.horizontal, 2)

        case .group(let inner):
            MathSequenceView(nodes: inner, fontSize: fontSize, palette: palette)

        case .fraction(let num, let den):
            VStack(spacing: 3) {
                MathSequenceView(nodes: num, fontSize: max(10, fontSize * 0.84), palette: palette)
                    .padding(.horizontal, 4)
                Rectangle()
                    .fill(palette.primaryText.opacity(0.8))
                    .frame(height: 1)
                MathSequenceView(nodes: den, fontSize: max(10, fontSize * 0.84), palette: palette)
                    .padding(.horizontal, 4)
            }
            .fixedSize(horizontal: true, vertical: false)

        case .sqrt(let index, let radicand):
            HStack(alignment: .center, spacing: 0) {
                if let index {
                    MathSequenceView(nodes: index, fontSize: max(9, fontSize * 0.62), palette: palette)
                        .offset(x: 3, y: -fontSize * 0.35)
                }
                RadicalShape()
                    .stroke(palette.primaryText, lineWidth: 1.2)
                    .frame(width: 11, height: fontSize * 1.45)
                VStack(spacing: 1) {
                    Rectangle()
                        .fill(palette.primaryText)
                        .frame(height: 1)
                    MathSequenceView(nodes: radicand, fontSize: fontSize * 0.94, palette: palette)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

        case .script(let base, let sup, let sub):
            if isBigOperator(base) {
                VStack(spacing: 1) {
                    if let sup {
                        MathSequenceView(nodes: sup, fontSize: max(9, fontSize * 0.66), palette: palette)
                    }
                    MathSequenceView(nodes: base, fontSize: fontSize, palette: palette)
                    if let sub {
                        MathSequenceView(nodes: sub, fontSize: max(9, fontSize * 0.66), palette: palette)
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 1) {
                    MathSequenceView(nodes: base, fontSize: fontSize, palette: palette)
                    VStack(alignment: .leading, spacing: 0) {
                        if let sup {
                            MathSequenceView(nodes: sup, fontSize: max(9, fontSize * 0.68), palette: palette)
                                .offset(y: -fontSize * 0.24)
                        }
                        if let sub {
                            MathSequenceView(nodes: sub, fontSize: max(9, fontSize * 0.68), palette: palette)
                                .offset(y: fontSize * 0.22)
                        }
                    }
                }
            }

        case .matrix(let kind, let rows):
            HStack(spacing: 4) {
                if let leftDelim = matrixLeftDelimiter(kind) {
                    Text(leftDelim)
                        .font(.system(size: fontSize * CGFloat(max(1, rows.count)) * 0.95, weight: .ultraLight))
                        .foregroundStyle(palette.primaryText)
                }
                Grid(horizontalSpacing: 12, verticalSpacing: 6) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                MathSequenceView(nodes: cell, fontSize: fontSize * 0.9, palette: palette)
                            }
                        }
                    }
                }
                if let rightDelim = matrixRightDelimiter(kind) {
                    Text(rightDelim)
                        .font(.system(size: fontSize * CGFloat(max(1, rows.count)) * 0.95, weight: .ultraLight))
                        .foregroundStyle(palette.primaryText)
                }
            }

        case .accent(let kind, let content):
            VStack(spacing: 0) {
                Text(accentGlyph(for: kind))
                    .font(.system(size: max(10, fontSize * 0.72)))
                    .foregroundStyle(palette.primaryText)
                    .offset(y: 3)
                MathSequenceView(nodes: content, fontSize: fontSize, palette: palette)
            }

        case .styled(let style, let content):
            MathSequenceView(nodes: content, fontSize: fontSize, palette: palette)
                .fontWeight(style == "mathbf" || style == "textbf" ? .bold : .regular)

        case .space(let width):
            Spacer()
                .frame(width: max(0, width))
        }
    }

    private func isBigOperator(_ nodes: [MathNode]) -> Bool {
        guard nodes.count == 1, case .operatorSymbol = nodes[0] else { return false }
        return true
    }

    private func matrixLeftDelimiter(_ kind: MathMatrixKind) -> String? {
        switch kind {
        case .plain: return nil
        case .paren: return "("
        case .bracket: return "["
        case .bars: return "|"
        case .braces: return "{"
        }
    }

    private func matrixRightDelimiter(_ kind: MathMatrixKind) -> String? {
        switch kind {
        case .plain: return nil
        case .paren: return ")"
        case .bracket: return "]"
        case .bars: return "|"
        case .braces: return "}"
        }
    }

    private func accentGlyph(for kind: String) -> String {
        switch kind {
        case "hat": return "ˆ"
        case "bar", "overline": return "¯"
        case "vec": return "→"
        case "tilde": return "˜"
        case "dot": return "˙"
        case "ddot": return "¨"
        default: return "¯"
        }
    }
}

nonisolated private struct RadicalShape: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.35, y: rect.maxY - 2))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + 1))
        return path
    }
}
