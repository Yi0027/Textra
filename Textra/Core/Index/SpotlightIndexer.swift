//
//  SpotlightIndexer.swift
//  Textra
//
//  CoreSpotlight integration indexing visible unencrypted vault notes while strictly
//  excluding password-encrypted notes (including titles) and hidden Vault Visibility paths.
//

import Foundation
#if canImport(CoreSpotlight)
import CoreSpotlight
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// Searchable metadata projection for a single visible, unencrypted Markdown note.
public nonisolated struct SpotlightNoteDescriptor: Equatable, Sendable {
    public let uniqueIdentifier: String
    public let domainIdentifier: String
    public let vaultID: UUID
    public let relativePath: String
    public let title: String
    public let plainTextBody: String
    public let tags: [String]
    public let modifiedAt: Date?

    public init(
        uniqueIdentifier: String,
        domainIdentifier: String,
        vaultID: UUID,
        relativePath: String,
        title: String,
        plainTextBody: String,
        tags: [String],
        modifiedAt: Date?
    ) {
        self.uniqueIdentifier = uniqueIdentifier
        self.domainIdentifier = domainIdentifier
        self.vaultID = vaultID
        self.relativePath = relativePath
        self.title = title
        self.plainTextBody = plainTextBody
        self.tags = tags
        self.modifiedAt = modifiedAt
    }
}

/// Reversible, URL-safe identifier encoder mapping `(vaultID, relativePath)` to Spotlight item identifiers.
public nonisolated enum SpotlightIdentifierCodec {
    public static func domainIdentifier(for vaultID: UUID) -> String {
        "textra:vault:\(vaultID.uuidString)"
    }

    public static func encode(vaultID: UUID, relativePath: String) -> String {
        let data = Data(relativePath.utf8)
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "textra:vault:\(vaultID.uuidString):note:\(b64)"
    }

    public static func decode(_ identifier: String) -> (vaultID: UUID, relativePath: String)? {
        let prefix = "textra:vault:"
        guard identifier.hasPrefix(prefix) else { return nil }
        let remainder = String(identifier.dropFirst(prefix.count))
        guard let range = remainder.range(of: ":note:") else { return nil }
        let uuidStr = String(remainder[..<range.lowerBound])
        let encodedPath = String(remainder[range.upperBound...])
        guard let vaultID = UUID(uuidString: uuidStr) else { return nil }

        var base64 = encodedPath
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let mod = base64.count % 4
        if mod != 0 {
            base64 += String(repeating: "=", count: 4 - mod)
        }
        guard let data = Data(base64Encoded: base64),
              let relPath = String(data: data, encoding: .utf8),
              !relPath.isEmpty else {
            return nil
        }
        return (vaultID, relPath)
    }
}

/// Pure-Swift builder applying Textra's encrypted-note and Vault Visibility privacy boundaries.
public nonisolated enum SpotlightDescriptorBuilder {
    public static let maxIndexedBodyCharacters = 16_000

    public static func build(
        vaultID: UUID,
        relativePath: String,
        title: String,
        rawText: String,
        tags: [String] = [],
        isEncrypted: Bool,
        modifiedAt: Date? = nil,
        visibilityConfig: VaultVisibilityConfig
    ) -> SpotlightNoteDescriptor? {
        // Zero-leak guarantee: never index password-encrypted notes (not even titles).
        if isEncrypted || NoteEncryptionEngine.isEncryptedMarkdown(rawText) {
            return nil
        }

        guard VaultVisibilityMatcher.isRelativePathVisible(
            relativePath,
            vaultID: vaultID.uuidString,
            config: visibilityConfig
        ) else {
            return nil
        }

        let cleanedBody = plainTextForSpotlight(from: rawText)
        let capped = String(cleanedBody.prefix(maxIndexedBodyCharacters))
        return SpotlightNoteDescriptor(
            uniqueIdentifier: SpotlightIdentifierCodec.encode(vaultID: vaultID, relativePath: relativePath),
            domainIdentifier: SpotlightIdentifierCodec.domainIdentifier(for: vaultID),
            vaultID: vaultID,
            relativePath: relativePath,
            title: title,
            plainTextBody: capped,
            tags: tags,
            modifiedAt: modifiedAt
        )
    }

    /// Strips YAML frontmatter and Markdown punctuation for crisp Spotlight snippets.
    public static func plainTextForSpotlight(from markdown: String) -> String {
        var body = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        if body.hasPrefix("---\n") || body.hasPrefix("---\r\n") {
            let lines = body.components(separatedBy: "\n")
            if let endIdx = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
                body = lines[(endIdx + 1)...].joined(separator: "\n")
            }
        }

        var output = body
        let patterns: [(String, String)] = [
            ("<style[\\s\\S]*?</style>", " "),
            ("<script[\\s\\S]*?</script>", " "),
            ("<svg[\\s\\S]*?</svg>", " "),
            ("<!--[\\s\\S]*?-->", " "),
            ("```[a-zA-Z0-9_-]*", " "),
            ("`([^`]+)`", "$1"),
            ("!\\[\\[([^\\]]+)\\]\\]", ""),
            ("\\[\\[([^\\]|]+)\\|([^\\]]+)\\]\\]", "$2"),
            ("\\[\\[([^\\]]+)\\]\\]", "$1"),
            ("\\[([^\\]]+)\\]\\([^)]+\\)", "$1"),
            ("<[^>]+>", " "),
            ("(?m)^#{1,6}\\s+", ""),
            ("(?m)^>\\s*(\\[![a-zA-Z]+\\])?\\s*", ""),
            ("(?m)^\\s*[-*+]\\s*(\\[[ xX]\\]\\s*)?", ""),
            ("(\\*\\*|__|~~|==|\\^)", "")
        ]
        for (pattern, replacement) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let nsRange = NSRange(output.startIndex..<output.endIndex, in: output)
                output = regex.stringByReplacingMatches(in: output, range: nsRange, withTemplate: replacement)
            }
        }
        output = HTMLDocumentParser.decodeEntities(output)
        return output
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

#if canImport(CoreSpotlight)
/// Asynchronous CoreSpotlight coordinator managing per-vault domain batches and immediate note removals.
public nonisolated final class SpotlightIndexer: @unchecked Sendable {
    public init() {}

    public func indexVault(vaultID: UUID, descriptors: [SpotlightNoteDescriptor]) {
        let domainID = SpotlightIdentifierCodec.domainIdentifier(for: vaultID)
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domainID]) { _ in
            guard !descriptors.isEmpty else { return }
            let searchableItems = descriptors.map(Self.makeSearchableItem(from:))
            let chunkSize = 100
            var idx = 0
            while idx < searchableItems.count {
                let end = min(idx + chunkSize, searchableItems.count)
                let slice = Array(searchableItems[idx..<end])
                CSSearchableIndex.default().indexSearchableItems(slice, completionHandler: nil)
                idx = end
            }
        }
    }

    public func upsert(_ descriptor: SpotlightNoteDescriptor) {
        let item = Self.makeSearchableItem(from: descriptor)
        CSSearchableIndex.default().indexSearchableItems([item], completionHandler: nil)
    }

    public func removeNote(vaultID: UUID, relativePath: String) {
        let id = SpotlightIdentifierCodec.encode(vaultID: vaultID, relativePath: relativePath)
        CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [id], completionHandler: nil)
    }

    public func removeVault(vaultID: UUID) {
        let domainID = SpotlightIdentifierCodec.domainIdentifier(for: vaultID)
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domainID], completionHandler: nil)
    }

    public func clearAll() {
        CSSearchableIndex.default().deleteAllSearchableItems(completionHandler: nil)
    }

    private static func makeSearchableItem(from descriptor: SpotlightNoteDescriptor) -> CSSearchableItem {
        #if canImport(UniformTypeIdentifiers)
        let attributeSet = CSSearchableItemAttributeSet(contentType: .text)
        #else
        let attributeSet = CSSearchableItemAttributeSet(itemContentType: "public.text")
        #endif
        attributeSet.title = descriptor.title
        attributeSet.displayName = descriptor.title
        attributeSet.contentDescription = descriptor.plainTextBody
        attributeSet.textContent = descriptor.plainTextBody
        attributeSet.keywords = descriptor.tags
        attributeSet.contentModificationDate = descriptor.modifiedAt
        attributeSet.path = descriptor.relativePath

        let item = CSSearchableItem(
            uniqueIdentifier: descriptor.uniqueIdentifier,
            domainIdentifier: descriptor.domainIdentifier,
            attributeSet: attributeSet
        )
        item.expirationDate = Date.distantFuture
        return item
    }
}
#endif
