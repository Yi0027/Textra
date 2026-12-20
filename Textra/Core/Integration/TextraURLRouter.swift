//
//  TextraURLRouter.swift
//  Textra
//
//  Pure-Swift parser, validator, and builder for `textra://` system URLs
//  supporting safe navigation (`open`, `search`, `daily`) and additive creation (`new`, `append`).
//

import Foundation

public nonisolated enum TextraURLRouteError: Error, LocalizedError, Equatable, Sendable {
    case unsupportedScheme(String?)
    case unsupportedAction(String)
    case missingParameter(String)
    case unsafePath(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedScheme(let scheme):
            return "Unsupported URL scheme '\(scheme ?? "")'. Expected 'textra://'."
        case .unsupportedAction(let action):
            return "Unsupported Textra URL action '\(action)'."
        case .missingParameter(let name):
            return "Missing required URL parameter '\(name)'."
        case .unsafePath(let path):
            return "Unsafe or restricted vault path '\(path)'."
        }
    }
}

public nonisolated enum TextraURLAction: Equatable, Sendable {
    case open(vault: String?, file: String?, heading: String?, line: Int?)
    case search(vault: String?, query: String)
    case daily(vault: String?, appendText: String?, heading: String?)
    case newNote(vault: String?, title: String, folder: String?, content: String?, open: Bool)
    case append(vault: String?, file: String, content: String, heading: String?, ensureNewline: Bool)

    public var isWriteAction: Bool {
        switch self {
        case .open, .search:
            return false
        case .daily(_, let appendText, _):
            return !(appendText ?? "").isEmpty
        case .newNote, .append:
            return true
        }
    }

    public var actionTitle: String {
        switch self {
        case .open: return "Open Note"
        case .search: return "Search Vault"
        case .daily(_, let appendText, _):
            return (appendText?.isEmpty == false) ? "Append to Daily Note" : "Open Daily Note"
        case .newNote: return "Create New Note"
        case .append: return "Append to Note"
        }
    }
}

/// Parses and validates `textra://` URLs cleanly without allowing path traversal or destructive actions.
public nonisolated enum TextraURLRouter {
    private static let restrictedSegments: Set<String> = [
        ".git", ".textra", ".obsidian", ".trash", ".ds_store"
    ]

    public static func parse(_ url: URL) -> Result<TextraURLAction, TextraURLRouteError> {
        guard url.scheme?.lowercased() == "textra" else {
            return .failure(.unsupportedScheme(url.scheme))
        }

        let hostAction = url.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let pathComponents = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        let actionName: String
        if !hostAction.isEmpty {
            actionName = hostAction
        } else if let first = pathComponents.first {
            actionName = first.lowercased()
        } else {
            return .failure(.unsupportedAction(""))
        }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var params: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            if let value = item.value {
                params[item.name.lowercased()] = value
            }
        }

        let vaultParam = params["vault"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let vault = (vaultParam?.isEmpty == false) ? vaultParam : nil

        switch actionName {
        case "open":
            let rawFile = params["file"] ?? params["path"] ?? params["note"]
            let sanitizedFile: String?
            if let rawFile, !rawFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let clean = sanitizeRelativePath(rawFile) else {
                    return .failure(.unsafePath(rawFile))
                }
                sanitizedFile = clean
            } else {
                sanitizedFile = nil
            }
            let heading = params["heading"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let line = params["line"].flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
            return .success(.open(
                vault: vault,
                file: sanitizedFile,
                heading: heading?.isEmpty == false ? heading : nil,
                line: line
            ))

        case "search":
            let query = (params["query"] ?? params["q"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else {
                return .failure(.missingParameter("query"))
            }
            return .success(.search(vault: vault, query: query))

        case "daily":
            let appendText = params["append"] ?? params["content"] ?? params["text"]
            let heading = params["heading"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .success(.daily(
                vault: vault,
                appendText: appendText,
                heading: heading?.isEmpty == false ? heading : nil
            ))

        case "new", "create":
            let rawTitle = (params["title"] ?? params["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTitle.isEmpty,
                  !rawTitle.contains("/"),
                  !rawTitle.contains("\\"),
                  rawTitle != ".",
                  rawTitle != ".." else {
                return rawTitle.isEmpty
                    ? .failure(.missingParameter("title"))
                    : .failure(.unsafePath(rawTitle))
            }
            var sanitizedFolder: String?
            if let rawFolder = params["folder"], !rawFolder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let cleanFolder = sanitizeRelativePath(rawFolder) else {
                    return .failure(.unsafePath(rawFolder))
                }
                sanitizedFolder = cleanFolder
            }
            let content = params["content"] ?? params["text"]
            let openFlag = (params["open"] ?? "true").lowercased() != "false"
            return .success(.newNote(
                vault: vault,
                title: rawTitle,
                folder: sanitizedFolder,
                content: content,
                open: openFlag
            ))

        case "append":
            let rawFile = params["file"] ?? params["path"] ?? params["note"] ?? ""
            guard !rawFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(.missingParameter("file"))
            }
            guard let cleanFile = sanitizeRelativePath(rawFile) else {
                return .failure(.unsafePath(rawFile))
            }
            guard let content = params["content"] ?? params["text"], !content.isEmpty else {
                return .failure(.missingParameter("content"))
            }
            let heading = params["heading"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let ensureNewline = (params["newline"] ?? "true").lowercased() != "false"
            return .success(.append(
                vault: vault,
                file: cleanFile,
                content: content,
                heading: heading?.isEmpty == false ? heading : nil,
                ensureNewline: ensureNewline
            ))

        default:
            return .failure(.unsupportedAction(actionName))
        }
    }

    /// Rejects path traversal (`..`), absolute paths, control characters, and hidden system directories.
    public static func sanitizeRelativePath(_ raw: String) -> String? {
        var trimmed = raw
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("/") {
            return nil
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for part in parts {
            if part.isEmpty || part == "." || part == ".." {
                return nil
            }
            if part.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
                return nil
            }
            if restrictedSegments.contains(part.lowercased()) {
                return nil
            }
        }
        return parts.joined(separator: "/")
    }

    /// Builds a deep-link `textra://open?...` URL for a vault note.
    public static func makeOpenURL(
        vaultName: String?,
        relativePath: String,
        heading: String? = nil
    ) -> URL? {
        guard let cleanPath = sanitizeRelativePath(relativePath) else { return nil }
        var components = URLComponents()
        components.scheme = "textra"
        components.host = "open"
        var items: [URLQueryItem] = []
        if let vaultName, !vaultName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append(URLQueryItem(name: "vault", value: vaultName))
        }
        items.append(URLQueryItem(name: "file", value: cleanPath))
        if let heading, !heading.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append(URLQueryItem(name: "heading", value: heading))
        }
        components.queryItems = items
        return components.url
    }
}
