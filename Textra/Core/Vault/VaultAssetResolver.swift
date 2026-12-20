//
//  VaultAssetResolver.swift
//  Textra
//
//  Resolves vault-relative, note-relative (./, ../), and filename-only asset references
//  for images, PDFs, and sketches embedded in Markdown notes.
//

import Foundation

public nonisolated enum VaultAssetResolver {
    public static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "tif", "bmp", "svg"
    ]

    public static let audioExtensions: Set<String> = [
        "m4a", "mp3", "wav", "aac", "caf", "flac", "ogg"
    ]

    public static func isImagePath(_ path: String) -> Bool {
        let clean = parseTargetFragment(path).cleanPath
        let ext = (clean as NSString).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    public static func isAudioPath(_ path: String) -> Bool {
        let clean = parseTargetFragment(path).cleanPath
        let ext = (clean as NSString).pathExtension.lowercased()
        return audioExtensions.contains(ext)
    }

    public static func isPDFPath(_ path: String) -> Bool {
        let clean = parseTargetFragment(path).cleanPath
        return (clean as NSString).pathExtension.lowercased() == "pdf"
    }

    public static func isMediaAssetPath(_ path: String) -> Bool {
        isImagePath(path) || isPDFPath(path) || isAudioPath(path)
    }

    /// Splits optional `#fragment` / `#page=N` suffix and decodes percent escapes like `%20`.
    public static func parseTargetFragment(
        _ rawTarget: String
    ) -> (cleanPath: String, fragment: String?, pageNumber: Int?) {
        let trimmed = rawTarget
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "<>"))

        let pathPart: String
        let fragmentPart: String?
        if let hashIdx = trimmed.firstIndex(of: "#") {
            pathPart = String(trimmed[..<hashIdx])
            let rawFrag = String(trimmed[trimmed.index(after: hashIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            fragmentPart = rawFrag.isEmpty ? nil : rawFrag
        } else {
            pathPart = trimmed
            fragmentPart = nil
        }

        let cleanPath = (pathPart.removingPercentEncoding ?? pathPart)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var pageNumber: Int?
        if let fragmentPart {
            let lower = fragmentPart.lowercased()
            if lower.hasPrefix("page="), let p = Int(lower.dropFirst(5)), p > 0 {
                pageNumber = p
            } else if let p = Int(lower), p > 0 {
                pageNumber = p
            }
        }

        return (cleanPath, fragmentPart, pageNumber)
    }

    /// Parses Obsidian embed sizing aliases such as `|400` or `|400x260`.
    public static func parseImageDimensions(from alias: String?) -> (width: Double?, height: Double?) {
        guard let alias else { return (nil, nil) }
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return (nil, nil) }

        if let xIdx = trimmed.firstIndex(of: "x") {
            let wStr = String(trimmed[..<xIdx])
            let hStr = String(trimmed[trimmed.index(after: xIdx)...])
            if let w = Double(wStr), let h = Double(hStr), w > 0, h > 0 {
                return (w, h)
            }
        }
        if let w = Double(trimmed), w > 0 {
            return (w, nil)
        }
        return (nil, nil)
    }

    /// Resolves an embedded or linked asset target against the current note's folder, the vault root,
    /// and known vault files. Returns `nil` for remote URLs (`http:`, `https:`, `data:`).
    public static func resolveAssetRelativePath(
        _ rawTarget: String,
        fromNotePath: String? = nil,
        allVaultFiles: [String] = [],
        vaultRootURL: URL? = nil
    ) -> String? {
        let parsed = parseTargetFragment(rawTarget)
        var target = parsed.cleanPath
        guard !target.isEmpty else { return nil }

        let lower = target.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("data:") || lower.hasPrefix("mailto:") {
            return nil
        }

        target = target.replacingOccurrences(of: "\\", with: "/")
        if target.hasPrefix("/") {
            target = String(target.dropFirst())
        }

        var candidatePaths: [String] = []
        if let fromNotePath, !fromNotePath.isEmpty {
            let baseFolder = (fromNotePath as NSString).deletingLastPathComponent
            if let noteRelative = normalizeRelativePath(baseFolder: baseFolder, target: target) {
                candidatePaths.append(noteRelative)
            }
        }
        if let rootRelative = normalizeRelativePath(baseFolder: "", target: target),
           !candidatePaths.contains(rootRelative) {
            candidatePaths.append(rootRelative)
        }

        if !allVaultFiles.isEmpty {
            for candidate in candidatePaths {
                if let exact = allVaultFiles.first(where: { $0 == candidate }) {
                    return exact
                }
                if let ci = allVaultFiles.first(where: { $0.caseInsensitiveCompare(candidate) == .orderedSame }) {
                    return ci
                }
            }

            let targetFilename = (target as NSString).lastPathComponent
            if !targetFilename.isEmpty {
                let matches = allVaultFiles.filter {
                    (($0 as NSString).lastPathComponent).caseInsensitiveCompare(targetFilename) == .orderedSame
                }
                if let preferred = matches.sorted(by: { $0.count < $1.count }).first {
                    return preferred
                }
            }
        }

        if let vaultRootURL {
            let fm = FileManager.default
            for candidate in candidatePaths {
                let candidateURL = vaultRootURL.appendingPathComponent(candidate)
                if fm.fileExists(atPath: candidateURL.path) {
                    return candidate
                }
            }
        }

        return nil
    }

    public static func collectAllFilePaths(from nodes: [VaultNode]) -> [String] {
        var result: [String] = []
        for node in nodes {
            if node.kind == .folder, let children = node.children {
                result.append(contentsOf: collectAllFilePaths(from: children))
            } else {
                result.append(node.relativePath)
            }
        }
        return result
    }

    public static func collectMediaAssetPaths(from nodes: [VaultNode]) -> [String] {
        var result: [String] = []
        for node in nodes {
            if node.kind == .folder, let children = node.children {
                result.append(contentsOf: collectMediaAssetPaths(from: children))
            } else if node.kind == .image || node.kind == .pdf {
                result.append(node.relativePath)
            }
        }
        return result
    }

    private static func normalizeRelativePath(baseFolder: String, target: String) -> String? {
        var stack: [String] = baseFolder
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "." }

        let parts = target.split(separator: "/").map(String.init)
        for part in parts {
            if part.isEmpty || part == "." {
                continue
            } else if part == ".." {
                if stack.isEmpty {
                    return nil
                }
                stack.removeLast()
            } else {
                stack.append(part)
            }
        }
        guard !stack.isEmpty else { return nil }
        return stack.joined(separator: "/")
    }
}
