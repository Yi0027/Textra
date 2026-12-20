//
//  VaultOCRIndex.swift
//  Textra
//
//  Incremental on-device Vision OCR and PDFKit text extraction persisted inside
//  the vault's local SQLite cache for searching inside images and PDF documents.
//

import Foundation
import SQLite3
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(Vision)
import Vision
#endif
#if canImport(PDFKit)
import PDFKit
#endif

public nonisolated struct OCRPageText: Codable, Hashable, Sendable {
    public let page: Int
    public let text: String

    public init(page: Int, text: String) {
        self.page = page
        self.text = text
    }
}

public nonisolated struct MediaOCRHit: Hashable, Sendable {
    public let relativePath: String
    public let snippet: String
    public let pageNumber: Int?
    public let matchScore: Int

    public init(relativePath: String, snippet: String, pageNumber: Int?, matchScore: Int) {
        self.relativePath = relativePath
        self.snippet = snippet
        self.pageNumber = pageNumber
        self.matchScore = matchScore
    }
}

/// Persists and queries extracted text for vault images and PDFs using SQLite3, PDFKit, and Apple Vision.
public nonisolated final class VaultOCRIndex: @unchecked Sendable {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private struct StoredRow {
        let relativePath: String
        let mtime: Double
        let fileSize: Int64
        let fullText: String
        let pages: [OCRPageText]
    }

    private let lock = NSLock()
    private var db: OpaquePointer?

    public init(databaseURL: URL? = nil) {
        configure(databaseURL: databaseURL)
    }

    deinit {
        lock.lock()
        if let db {
            sqlite3_close(db)
        }
        lock.unlock()
    }

    public func configure(databaseURL: URL?) {
        lock.lock()
        defer { lock.unlock() }
        if let db {
            sqlite3_close(db)
            self.db = nil
        }

        let path: String
        if let databaseURL {
            try? FileManager.default.createDirectory(at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            path = databaseURL.path
        } else {
            path = ":memory:"
        }

        var handle: OpaquePointer?
        if sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
            db = handle
            let sql = """
            CREATE TABLE IF NOT EXISTS media_ocr (
                relative_path TEXT PRIMARY KEY,
                mtime REAL NOT NULL,
                file_size INTEGER NOT NULL,
                full_text TEXT NOT NULL,
                pages_json TEXT NOT NULL
            );
            """
            sqlite3_exec(handle, sql, nil, nil, nil)
        } else if let handle {
            sqlite3_close(handle)
        }
    }

    /// Incrementally recognizes text in new or modified images and PDFs, skipping unchanged files.
    public func indexVaultMedia(
        rootURL: URL,
        mediaPaths: [String],
        onProgress: (@MainActor @Sendable (Int, Int) -> Void)? = nil
    ) async {
        let sortedPaths = mediaPaths.sorted()
        pruneMissingPaths(validPaths: Set(sortedPaths))

        let existingMeta = fetchExistingMetadata()
        let fm = FileManager.default

        var pending: [(relativePath: String, fileURL: URL, mtime: Double, fileSize: Int64)] = []
        for relPath in sortedPaths {
            let fileURL = rootURL.appendingPathComponent(relPath)
            guard let attrs = try? fm.attributesOfItem(atPath: fileURL.path) else { continue }
            let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            if let prev = existingMeta[relPath], abs(prev.mtime - mtime) < 0.001, prev.fileSize == fileSize {
                continue
            }
            pending.append((relPath, fileURL, mtime, fileSize))
        }

        let total = pending.count
        if total == 0 {
            await onProgress?(0, 0)
            return
        }

        for (idx, item) in pending.enumerated() {
            if Task.isCancelled { break }
            await onProgress?(idx, total)

            let extracted: (fullText: String, pages: [OCRPageText]) = await Task.detached(priority: .utility) {
                if VaultAssetResolver.isPDFPath(item.relativePath) {
                    return Self.extractTextFromPDFURL(item.fileURL)
                } else {
                    let text = Self.extractTextFromImageURL(item.fileURL)
                    return (text, [])
                }
            }.value

            if Task.isCancelled { break }
            upsertRow(
                relativePath: item.relativePath,
                mtime: item.mtime,
                fileSize: item.fileSize,
                fullText: extracted.fullText,
                pages: extracted.pages
            )
            await onProgress?(idx + 1, total)
        }
    }

    public func upsertPreextractedText(
        relativePath: String,
        fullText: String,
        pages: [OCRPageText] = [],
        mtime: Double = 0,
        fileSize: Int64 = 0
    ) {
        upsertRow(relativePath: relativePath, mtime: mtime, fileSize: fileSize, fullText: fullText, pages: pages)
    }

    /// Searches indexed OCR and PDF page text for literal terms or a regular expression.
    public func search(
        query: String,
        isRegex: Bool = false,
        caseSensitive: Bool = false
    ) -> [MediaOCRHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let rows = fetchAllRows()
        guard !rows.isEmpty else { return [] }

        var hits: [MediaOCRHit] = []

        if isRegex {
            var opts: NSRegularExpression.Options = []
            if !caseSensitive { opts.insert(.caseInsensitive) }
            guard let regex = try? NSRegularExpression(pattern: trimmed, options: opts) else { return [] }

            for row in rows where !row.fullText.isEmpty {
                let nsRange = NSRange(row.fullText.startIndex..<row.fullText.endIndex, in: row.fullText)
                let matches = regex.matches(in: row.fullText, range: nsRange)
                guard let first = matches.first,
                      let swiftRange = Range(first.range, in: row.fullText) else { continue }

                let page = matchingPage(in: row.pages) { pageText in
                    let pRange = NSRange(pageText.startIndex..<pageText.endIndex, in: pageText)
                    return regex.firstMatch(in: pageText, range: pRange) != nil
                }
                let snippet = extractSnippet(around: swiftRange, in: row.fullText)
                hits.append(MediaOCRHit(
                    relativePath: row.relativePath,
                    snippet: snippet,
                    pageNumber: page,
                    matchScore: 70 + min(matches.count * 5, 40)
                ))
            }
            return hits.sorted { $0.matchScore > $1.matchScore }
        }

        let terms = trimmed
            .components(separatedBy: .whitespacesAndNewlines)
            .filter {
                let lower = $0.lowercased()
                return !$0.isEmpty
                    && !lower.hasPrefix("tag:")
                    && !lower.hasPrefix("path:")
                    && !lower.hasPrefix("prop:")
                    && !lower.hasPrefix("regex:")
            }
        guard !terms.isEmpty else { return [] }

        let compareOptions: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive, .diacriticInsensitive]

        for row in rows where !row.fullText.isEmpty {
            let matchesAll = terms.allSatisfy { term in
                row.fullText.range(of: term, options: compareOptions) != nil
            }
            guard matchesAll else { continue }

            let firstTerm = terms[0]
            let firstRange = row.fullText.range(of: firstTerm, options: compareOptions)
                ?? row.fullText.startIndex..<row.fullText.startIndex
            let snippet = extractSnippet(around: firstRange, in: row.fullText)

            let matchedPage = matchingPage(in: row.pages) { pageText in
                terms.allSatisfy { pageText.range(of: $0, options: compareOptions) != nil }
            }

            let titleBonus = terms.contains {
                (row.relativePath as NSString).lastPathComponent.range(of: $0, options: compareOptions) != nil
            } ? 25 : 0

            hits.append(MediaOCRHit(
                relativePath: row.relativePath,
                snippet: snippet,
                pageNumber: matchedPage,
                matchScore: 65 + titleBonus
            ))
        }

        return hits.sorted { $0.matchScore > $1.matchScore }
    }

    // MARK: - Vision & PDFKit Extraction

    public static func extractTextFromImageURL(_ url: URL) -> String {
        #if canImport(ImageIO) && canImport(Vision)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return "" }
        let options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: 2800,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return ""
        }
        return recognizeText(in: cgImage)
        #else
        return ""
        #endif
    }

    public static func extractTextFromPDFURL(_ url: URL) -> (fullText: String, pages: [OCRPageText]) {
        #if canImport(PDFKit)
        guard let doc = PDFDocument(url: url) else { return ("", []) }
        var pageEntries: [OCRPageText] = []
        var combinedParts: [String] = []

        for pageIndex in 0..<doc.pageCount {
            guard let page = doc.page(at: pageIndex) else { continue }
            var text = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            if text.isEmpty {
                let bounds = page.bounds(for: .mediaBox)
                let scale: CGFloat = bounds.width > 0 ? min(2.0, 1800.0 / max(bounds.width, bounds.height)) : 1.5
                let targetSize = CGSize(
                    width: max(320, bounds.width * scale),
                    height: max(320, bounds.height * scale)
                )
                let rendered = page.thumbnail(of: targetSize, for: .mediaBox)
                #if canImport(Vision)
                #if os(macOS)
                var proposedRect = CGRect(origin: .zero, size: rendered.size)
                if let cgImage = rendered.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) {
                    text = recognizeText(in: cgImage).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                #elseif os(iOS)
                if let cgImage = rendered.cgImage {
                    text = recognizeText(in: cgImage).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                #endif
                #endif
            }

            if !text.isEmpty {
                pageEntries.append(OCRPageText(page: pageIndex + 1, text: text))
                combinedParts.append(text)
            }
        }

        return (combinedParts.joined(separator: "\n\n"), pageEntries)
        #else
        return ("", [])
        #endif
    }

    #if canImport(Vision)
    private static func recognizeText(in cgImage: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return ""
        }

        let observations = request.results ?? []
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }
    #endif

    // MARK: - SQLite Helpers

    private func fetchExistingMetadata() -> [String: (mtime: Double, fileSize: Int64)] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [:] }

        var map: [String: (mtime: Double, fileSize: Int64)] = [:]
        var stmt: OpaquePointer?
        let sql = "SELECT relative_path, mtime, file_size FROM media_ocr;"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let cPath = sqlite3_column_text(stmt, 0) {
                    let path = String(cString: cPath)
                    let mtime = sqlite3_column_double(stmt, 1)
                    let size = sqlite3_column_int64(stmt, 2)
                    map[path] = (mtime, size)
                }
            }
            sqlite3_finalize(stmt)
        }
        return map
    }

    private func pruneMissingPaths(validPaths: Set<String>) {
        let existingKeys = Array(fetchExistingMetadata().keys)
        let stale = existingKeys.filter { !validPaths.contains($0) }
        guard !stale.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }
        guard let db else { return }

        let sql = "DELETE FROM media_ocr WHERE relative_path = ?;"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
            for path in stale {
                sqlite3_bind_text(stmt, 1, path, -1, Self.sqliteTransient)
                sqlite3_step(stmt)
                sqlite3_reset(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    private func upsertRow(
        relativePath: String,
        mtime: Double,
        fileSize: Int64,
        fullText: String,
        pages: [OCRPageText]
    ) {
        let pagesJSON: String
        if !pages.isEmpty,
           let data = try? JSONEncoder().encode(pages),
           let str = String(data: data, encoding: .utf8) {
            pagesJSON = str
        } else {
            pagesJSON = "[]"
        }

        lock.lock()
        defer { lock.unlock() }
        guard let db else { return }

        let sql = """
        INSERT OR REPLACE INTO media_ocr (relative_path, mtime, file_size, full_text, pages_json)
        VALUES (?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
            sqlite3_bind_text(stmt, 1, relativePath, -1, Self.sqliteTransient)
            sqlite3_bind_double(stmt, 2, mtime)
            sqlite3_bind_int64(stmt, 3, fileSize)
            sqlite3_bind_text(stmt, 4, fullText, -1, Self.sqliteTransient)
            sqlite3_bind_text(stmt, 5, pagesJSON, -1, Self.sqliteTransient)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
    }

    private func fetchAllRows() -> [StoredRow] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }

        var rows: [StoredRow] = []
        let sql = "SELECT relative_path, mtime, file_size, full_text, pages_json FROM media_ocr;"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
            let decoder = JSONDecoder()
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let cPath = sqlite3_column_text(stmt, 0),
                      let cText = sqlite3_column_text(stmt, 3) else { continue }
                let path = String(cString: cPath)
                let mtime = sqlite3_column_double(stmt, 1)
                let fileSize = sqlite3_column_int64(stmt, 2)
                let fullText = String(cString: cText)
                var pages: [OCRPageText] = []
                if let cPages = sqlite3_column_text(stmt, 4),
                   let data = String(cString: cPages).data(using: .utf8),
                   let decoded = try? decoder.decode([OCRPageText].self, from: data) {
                    pages = decoded
                }
                rows.append(StoredRow(
                    relativePath: path,
                    mtime: mtime,
                    fileSize: fileSize,
                    fullText: fullText,
                    pages: pages
                ))
            }
            sqlite3_finalize(stmt)
        }
        return rows
    }

    private func matchingPage(in pages: [OCRPageText], predicate: (String) -> Bool) -> Int? {
        for page in pages where predicate(page.text) {
            return page.page
        }
        return pages.first?.page
    }

    private func extractSnippet(around range: Range<String.Index>, in text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        if !range.isEmpty {
            let prefix = text[..<range.lowerBound]
            let lineIdx = prefix.filter { $0 == "\n" }.count
            if lines.indices.contains(lineIdx) {
                let line = lines[lineIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                if !line.isEmpty {
                    return String(line.prefix(140))
                }
            }
        }
        let firstNonEmpty = lines.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        return String(firstNonEmpty.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140))
    }
}
