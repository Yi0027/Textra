//
//  LaTeXParser.swift
//  Textra
//
//  Pure-Swift recursive-descent parser for LaTeX math expressions ($...$ and $$...$$).
//

import Foundation

/// Matrix enclosure style for LaTeX matrix environments.
public nonisolated enum MathMatrixKind: String, Codable, Hashable, Sendable {
    case plain
    case paren
    case bracket
    case bars
    case braces
}

/// AST nodes representing parsed LaTeX mathematics.
public nonisolated enum MathNode: Hashable, Sendable {
    case text(String)
    case symbol(String)
    case operatorSymbol(String)
    case group([MathNode])
    case fraction(numerator: [MathNode], denominator: [MathNode])
    case sqrt(index: [MathNode]?, radicand: [MathNode])
    case script(base: [MathNode], sup: [MathNode]?, sub: [MathNode]?)
    case matrix(kind: MathMatrixKind, rows: [[[MathNode]]])
    case accent(kind: String, content: [MathNode])
    case styled(style: String, content: [MathNode])
    case space(Double)
}

/// Pure-Swift LaTeX math parser with rich Unicode symbol table.
public nonisolated enum LaTeXParser {

    public static let symbols: [String: String] = [
        // Lowercase Greek
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ϵ",
        "varepsilon": "ε", "zeta": "ζ", "eta": "η", "theta": "θ", "vartheta": "ϑ",
        "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν",
        "xi": "ξ", "pi": "π", "varpi": "ϖ", "rho": "ρ", "sigma": "σ",
        "varsigma": "ς", "tau": "τ", "upsilon": "υ", "phi": "ϕ", "varphi": "φ",
        "chi": "χ", "psi": "ψ", "omega": "ω",
        // Uppercase Greek
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ",
        "Pi": "Π", "Sigma": "Σ", "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        // Relations & logic
        "le": "≤", "leq": "≤", "ge": "≥", "geq": "≥", "ne": "≠", "neq": "≠",
        "approx": "≈", "equiv": "≡", "sim": "∼", "simeq": "≃", "cong": "≅",
        "propto": "∝", "in": "∈", "notin": "∉", "ni": "∋", "subset": "⊂",
        "subseteq": "⊆", "supset": "⊃", "supseteq": "⊇", "land": "∧", "lor": "∨",
        "lnot": "¬", "neg": "¬", "implies": "⟹", "iff": "⟺",
        // Operators & calculus
        "pm": "±", "mp": "∓", "times": "×", "cdot": "·", "div": "÷", "ast": "∗",
        "star": "⋆", "circ": "∘", "bullet": "•", "cup": "∪", "cap": "∩",
        "setminus": "∖", "oplus": "⊕", "otimes": "⊗", "infty": "∞", "partial": "∂",
        "nabla": "∇", "forall": "∀", "exists": "∃", "nexists": "∄", "emptyset": "∅",
        "varnothing": "∅", "therefore": "∴", "because": "∵", "angle": "∠", "perp": "⊥",
        "parallel": "∥", "hbar": "ℏ", "ell": "ℓ", "Re": "ℜ", "Im": "ℑ", "aleph": "ℵ",
        "ldots": "…", "cdots": "⋯", "vdots": "⋮", "ddots": "⋱",
        // Arrows
        "to": "→", "rightarrow": "→", "leftarrow": "←", "leftrightarrow": "↔",
        "Rightarrow": "⇒", "Leftarrow": "⇐", "Leftrightarrow": "⇔",
        "mapsto": "↦", "uparrow": "↑", "downarrow": "↓",
        // Delimiters & punctuation
        "langle": "⟨", "rangle": "⟩", "lceil": "⌈", "rceil": "⌉",
        "lfloor": "⌊", "rfloor": "⌋", "{": "{", "}": "}", "%": "%", "&": "&"
    ]

    public static let bigOperators: [String: String] = [
        "sum": "∑", "prod": "∏", "coprod": "∐",
        "int": "∫", "iint": "∬", "iiint": "∭", "oint": "∮",
        "bigcup": "⋃", "bigcap": "⋂", "bigoplus": "⨁", "bigotimes": "⨂",
        "lim": "lim", "limsup": "lim sup", "liminf": "lim inf",
        "sup": "sup", "inf": "inf", "max": "max", "min": "min",
        "sin": "sin", "cos": "cos", "tan": "tan", "cot": "cot",
        "sec": "sec", "csc": "csc", "arcsin": "arcsin", "arccos": "arccos", "arctan": "arctan",
        "sinh": "sinh", "cosh": "cosh", "tanh": "tanh",
        "log": "log", "ln": "ln", "exp": "exp", "det": "det", "dim": "dim", "gcd": "gcd"
    ]

    /// Parses a LaTeX math string into an array of `MathNode` elements.
    public static func parse(_ latex: String) -> [MathNode] {
        var scanner = ScannerState(source: latex)
        return parseSequence(&scanner, stopAt: nil)
    }

    /// Converts LaTeX into a compact Unicode preview string suitable for inline text runs.
    public static func plainUnicodePreview(_ latex: String) -> String {
        let nodes = parse(latex)
        return flattenPreview(nodes)
    }

    // MARK: - Recursive Descent Implementation

    private struct ScannerState {
        let source: String
        var index: String.Index

        init(source: String) {
            self.source = source
            self.index = source.startIndex
        }

        var isAtEnd: Bool { index >= source.endIndex }

        var peek: Character? {
            isAtEnd ? nil : source[index]
        }

        @discardableResult
        mutating func advance() -> Character? {
            guard !isAtEnd else { return nil }
            let ch = source[index]
            index = source.index(after: index)
            return ch
        }

        mutating func skipWhitespace() {
            while let ch = peek, ch.isWhitespace {
                advance()
            }
        }

        func remainingHasPrefix(_ prefix: String) -> Bool {
            source[index...].hasPrefix(prefix)
        }
    }

    private static func parseSequence(_ scanner: inout ScannerState, stopAt: Character?) -> [MathNode] {
        var nodes: [MathNode] = []

        while !scanner.isAtEnd {
            scanner.skipWhitespace()
            guard let ch = scanner.peek else { break }

            if let stopAt, ch == stopAt {
                break
            }
            if stopAt == nil && (ch == "}" || ch == "]") {
                scanner.advance()
                continue
            }

            if scanner.remainingHasPrefix("\\end{") {
                break
            }

            var atom = parseAtom(&scanner)

            // Attach optional subscript `_` and superscript `^` in either order.
            var supNodes: [MathNode]?
            var subNodes: [MathNode]?

            while true {
                scanner.skipWhitespace()
                if scanner.peek == "^" && supNodes == nil {
                    scanner.advance()
                    supNodes = parseScriptArgument(&scanner)
                } else if scanner.peek == "_" && subNodes == nil {
                    scanner.advance()
                    subNodes = parseScriptArgument(&scanner)
                } else {
                    break
                }
            }

            if supNodes != nil || subNodes != nil {
                atom = [.script(base: atom, sup: supNodes, sub: subNodes)]
            }

            nodes.append(contentsOf: atom)
        }

        return nodes
    }

    private static func parseScriptArgument(_ scanner: inout ScannerState) -> [MathNode] {
        scanner.skipWhitespace()
        if scanner.peek == "{" {
            scanner.advance()
            let inner = parseSequence(&scanner, stopAt: "}")
            if scanner.peek == "}" { scanner.advance() }
            return inner
        }
        return parseAtom(&scanner)
    }

    private static func parseGroupOrSingle(_ scanner: inout ScannerState) -> [MathNode] {
        scanner.skipWhitespace()
        if scanner.peek == "{" {
            scanner.advance()
            let inner = parseSequence(&scanner, stopAt: "}")
            if scanner.peek == "}" { scanner.advance() }
            return inner
        }
        return parseAtom(&scanner)
    }

    private static func parseAtom(_ scanner: inout ScannerState) -> [MathNode] {
        scanner.skipWhitespace()
        guard let ch = scanner.peek else { return [] }

        if ch == "{" {
            scanner.advance()
            let inner = parseSequence(&scanner, stopAt: "}")
            if scanner.peek == "}" { scanner.advance() }
            return [.group(inner)]
        }

        if ch == "\\" {
            return parseCommand(&scanner)
        }

        // Accumulate digits or single letters cleanly.
        if ch.isNumber {
            var num = ""
            while let next = scanner.peek, (next.isNumber || next == ".") {
                num.append(next)
                scanner.advance()
            }
            return [.text(num)]
        }

        scanner.advance()
        if ch == "-" {
            return [.symbol("−")]
        }
        return [.text(String(ch))]
    }

    private static func parseCommand(_ scanner: inout ScannerState) -> [MathNode] {
        scanner.advance() // consume '\'
        guard let first = scanner.peek else { return [] }

        // Spacing commands \, \; \: \! \quad \qquad
        if first == "," { scanner.advance(); return [.space(3)] }
        if first == ":" || first == ";" { scanner.advance(); return [.space(5)] }
        if first == "!" { scanner.advance(); return [.space(-2)] }
        if first == "\\" { scanner.advance(); return [.text("\n")] }

        if !first.isLetter {
            scanner.advance()
            let key = String(first)
            if let mapped = symbols[key] {
                return [.symbol(mapped)]
            }
            return [.text(key)]
        }

        var name = ""
        while let next = scanner.peek, next.isLetter {
            name.append(next)
            scanner.advance()
        }

        switch name {
        case "left", "right", "bigl", "bigr", "Bigl", "Bigr":
            scanner.skipWhitespace()
            if scanner.peek == "." {
                scanner.advance()
                return []
            }
            if scanner.peek == "\\" {
                return parseCommand(&scanner)
            }
            if let delim = scanner.advance() {
                return [.text(String(delim))]
            }
            return []

        case "quad":
            return [.space(12)]
        case "qquad":
            return [.space(22)]

        case "frac", "dfrac", "tfrac":
            let num = parseGroupOrSingle(&scanner)
            let den = parseGroupOrSingle(&scanner)
            return [.fraction(numerator: num, denominator: den)]

        case "sqrt":
            scanner.skipWhitespace()
            var indexNodes: [MathNode]?
            if scanner.peek == "[" {
                scanner.advance()
                indexNodes = parseSequence(&scanner, stopAt: "]")
                if scanner.peek == "]" { scanner.advance() }
            }
            let radicand = parseGroupOrSingle(&scanner)
            return [.sqrt(index: indexNodes, radicand: radicand)]

        case "hat", "bar", "vec", "tilde", "dot", "ddot", "overline", "underline":
            let inner = parseGroupOrSingle(&scanner)
            return [.accent(kind: name, content: inner)]

        case "text", "textrm", "mathrm", "mathbf", "textbf", "mathit", "textit", "mathbb", "mathcal", "mathsf", "mathtt":
            scanner.skipWhitespace()
            if (name == "text" || name == "textrm" || name == "textbf") && scanner.peek == "{" {
                scanner.advance()
                var literal = ""
                var depth = 1
                while let c = scanner.advance() {
                    if c == "{" { depth += 1 }
                    else if c == "}" {
                        depth -= 1
                        if depth == 0 { break }
                    }
                    literal.append(c)
                }
                return [.styled(style: name, content: [.text(literal)])]
            }
            let inner = parseGroupOrSingle(&scanner)
            return [.styled(style: name, content: inner)]

        case "begin":
            return [parseEnvironment(&scanner)]

        default:
            if let op = bigOperators[name] {
                return [.operatorSymbol(op)]
            }
            if let sym = symbols[name] {
                return [.symbol(sym)]
            }
            return [.text(name)]
        }
    }

    private static func parseEnvironment(_ scanner: inout ScannerState) -> MathNode {
        let envName = extractBraceLiteral(&scanner)
        let kind: MathMatrixKind
        switch envName {
        case "pmatrix": kind = .paren
        case "bmatrix": kind = .bracket
        case "vmatrix": kind = .bars
        case "Bmatrix": kind = .braces
        default: kind = .plain
        }

        // Extract raw environment body up to \end{envName}
        let endMarker = "\\end{\(envName)}"
        var body = ""
        while !scanner.isAtEnd {
            if scanner.remainingHasPrefix(endMarker) {
                for _ in 0..<endMarker.count { scanner.advance() }
                break
            }
            if let ch = scanner.advance() {
                body.append(ch)
            }
        }

        let rawRows = body
            .replacingOccurrences(of: "\\\\", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let parsedRows: [[[MathNode]]] = rawRows.map { rowText in
            rowText.components(separatedBy: "&").map { cellText in
                parse(cellText.trimmingCharacters(in: .whitespaces))
            }
        }

        return .matrix(kind: kind, rows: parsedRows)
    }

    private static func extractBraceLiteral(_ scanner: inout ScannerState) -> String {
        scanner.skipWhitespace()
        guard scanner.peek == "{" else { return "" }
        scanner.advance()
        var out = ""
        while let ch = scanner.advance(), ch != "}" {
            out.append(ch)
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    private static func flattenPreview(_ nodes: [MathNode]) -> String {
        nodes.map { node in
            switch node {
            case .text(let s), .symbol(let s), .operatorSymbol(let s):
                return s
            case .group(let inner), .styled(_, let inner):
                return flattenPreview(inner)
            case .fraction(let num, let den):
                return "(\(flattenPreview(num)))/(\(flattenPreview(den)))"
            case .sqrt(let index, let rad):
                if let index {
                    return "\(flattenPreview(index))√(\(flattenPreview(rad)))"
                }
                return "√(\(flattenPreview(rad)))"
            case .script(let base, let sup, let sub):
                var out = flattenPreview(base)
                if let sub { out += "_\(flattenPreview(sub))" }
                if let sup { out += "^\(flattenPreview(sup))" }
                return out
            case .matrix(_, let rows):
                return "[" + rows.map { $0.map { flattenPreview($0) }.joined(separator: ", ") }.joined(separator: "; ") + "]"
            case .accent(_, let content):
                return flattenPreview(content)
            case .space:
                return " "
            }
        }.joined()
    }
}
