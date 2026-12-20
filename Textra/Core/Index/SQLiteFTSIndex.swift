//
//  SQLiteFTSIndex.swift
//  Textra
//
//  Zero-dependency SQLite3 FTS5 full-text search index with BM25 ranking.
//

import Foundation
import SQLite3

/// Ranked hit returned by SQLite3 FTS5.
public nonisolated struct FTSHit: Sendable {
    public let relativePath: String
    public let score: Double
}

/// Persisted on-device vector + lemmatized keyword profile for semantic related notes.
public nonisolated struct StoredNoteEmbedding: Equatable, Sendable {
    public let relativePath: String
    public let contentHash: String
    public let languageCode: String
    public let modelID: String
    public let dimension: Int
    public let vector: [Float]
    public let keywords: [String: Double]

    public init(
        relativePath: String,
        contentHash: String,
        languageCode: String,
        modelID: String,
        dimension: Int,
        vector: [Float],
        keywords: [String: Double]
    ) {
        self.relativePath = relativePath
        self.contentHash = contentHash
        self.languageCode = languageCode
        self.modelID = modelID
        self.dimension = dimension
        self.vector = vector
        self.keywords = keywords
    }
}

/// Manages an embedded SQLite3 FTS5 virtual table for instant full-text note search.
public nonisolated final class SQLiteFTSIndex: @unchecked Sendable {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private let lock = NSLock()
    private var db: OpaquePointer?

    /// Opens an FTS5 database on disk or in-memory when `databaseURL` is nil.
    public init(databaseURL: URL? = nil) {
        openDatabase(at: databaseURL)
    }

    deinit {
        lock.lock()
        if let db {
            sqlite3_close(db)
        }
        lock.unlock()
    }

    /// Re-opens the backing SQLite file (e.g., when switching vaults).
    public func configure(databaseURL: URL?) {
        lock.lock()
        defer { lock.unlock() }
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
        openDatabaseLocked(at: databaseURL)
    }

    /// Rebuilds the entire FTS5 table inside a single transaction.
    public func rebuild(entries: [(entry: IndexedNoteEntry, rawText: String)]) {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return }

        execLocked(db: db, sql: "BEGIN IMMEDIATE TRANSACTION;")
        execLocked(db: db, sql: "DELETE FROM notes_fts;")

        let insertSQL = """
        INSERT INTO notes_fts (relative_path, title, aliases, headings, tags, body)
        VALUES (?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK, let stmt {
            for item in entries {
                bindAndStepInsert(stmt: stmt, entry: item.entry, rawText: item.rawText)
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
            }
            sqlite3_finalize(stmt)
        }

        execLocked(db: db, sql: "COMMIT TRANSACTION;")
    }

    /// Inserts or replaces a single note in the FTS5 index.
    public func upsert(entry: IndexedNoteEntry, rawText: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return }

        deleteLocked(db: db, relativePath: entry.relativePath)

        let insertSQL = """
        INSERT INTO notes_fts (relative_path, title, aliases, headings, tags, body)
        VALUES (?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK, let stmt {
            bindAndStepInsert(stmt: stmt, entry: entry, rawText: rawText)
            sqlite3_finalize(stmt)
        }
    }

    /// Fetches the raw note body from SQLite on demand instead of keeping all note bodies in memory.
    public func fetchBody(relativePath: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return nil }

        let sql = "SELECT body FROM notes_fts WHERE relative_path = ? LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, relativePath, -1, Self.sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let cBody = sqlite3_column_text(stmt, 0) else {
            return nil
        }
        return String(cString: cBody)
    }

    /// Removes a note from the FTS5 index.
    public func delete(relativePath: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return }
        deleteLocked(db: db, relativePath: relativePath)
    }

    /// Executes an FTS5 prefix search across title, aliases, headings, tags, and body,
    /// returning hits ordered by weighted BM25 relevance (higher `score` = better match).
    public func query(_ rawTerms: [String], limit: Int = 200) -> [FTSHit] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }

        let tokens = rawTerms
            .flatMap { $0.components(separatedBy: CharacterSet.alphanumerics.inverted) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !tokens.isEmpty else { return [] }

        // Prefix match each token safely quoted so punctuation never triggers FTS syntax errors.
        let ftsExpression = tokens.map { "\"\($0)\"*" }.joined(separator: " AND ")
        let querySQL = """
        SELECT relative_path, bm25(notes_fts, 10.0, 6.0, 5.0, 4.0, 1.0) AS rank
        FROM notes_fts
        WHERE notes_fts MATCH ?
        ORDER BY rank ASC
        LIMIT ?;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, querySQL, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, ftsExpression, -1, Self.sqliteTransient)
        sqlite3_bind_int(stmt, 2, Int32(limit))

        var hits: [FTSHit] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cPath = sqlite3_column_text(stmt, 0) {
                let path = String(cString: cPath)
                // SQLite bm25() returns negative values where more-negative is a better match.
                let rawRank = sqlite3_column_double(stmt, 1)
                let positiveScore = max(1.0, -rawRank * 10.0)
                hits.append(FTSHit(relativePath: path, score: positiveScore))
            }
        }
        return hits
    }

    // MARK: - Private SQLite Helpers

    private func openDatabase(at url: URL?) {
        lock.lock()
        defer { lock.unlock() }
        openDatabaseLocked(at: url)
    }

    private func openDatabaseLocked(at url: URL?) {
        let path: String
        if let url {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            path = url.path
        } else {
            path = ":memory:"
        }

        var handle: OpaquePointer?
        if sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
           let handle {
            db = handle
            let createTableSQL = """
            CREATE VIRTUAL TABLE IF NOT EXISTS notes_fts USING fts5(
                relative_path UNINDEXED,
                title,
                aliases,
                headings,
                tags,
                body,
                tokenize='unicode61 remove_diacritics 2'
            );
            """
            execLocked(db: handle, sql: createTableSQL)
            let createEmbeddingsSQL = """
            CREATE TABLE IF NOT EXISTS note_embeddings (
                relative_path TEXT PRIMARY KEY,
                content_hash TEXT NOT NULL,
                language_code TEXT NOT NULL,
                model_id TEXT NOT NULL,
                dimension INTEGER NOT NULL,
                vector_blob BLOB,
                keywords_json TEXT NOT NULL,
                updated_at REAL NOT NULL
            );
            """
            execLocked(db: handle, sql: createEmbeddingsSQL)
        } else if let handle {
            sqlite3_close(handle)
        }
    }

    private func deleteLocked(db: OpaquePointer, relativePath: String) {
        let sql = "DELETE FROM notes_fts WHERE relative_path = ?;"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
            sqlite3_bind_text(stmt, 1, relativePath, -1, Self.sqliteTransient)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        deleteEmbeddingLocked(db: db, relativePath: relativePath)
    }

    /// Inserts or replaces an on-device semantic embedding for a single note.
    public func upsertEmbedding(_ embedding: StoredNoteEmbedding) {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return }

        let sql = """
        INSERT OR REPLACE INTO note_embeddings
        (relative_path, content_hash, language_code, model_id, dimension, vector_blob, keywords_json, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return
        }
        defer { sqlite3_finalize(stmt) }

        let vectorData = encodeVector(embedding.vector)
        let keywordsString = encodeKeywords(embedding.keywords)

        sqlite3_bind_text(stmt, 1, embedding.relativePath, -1, Self.sqliteTransient)
        sqlite3_bind_text(stmt, 2, embedding.contentHash, -1, Self.sqliteTransient)
        sqlite3_bind_text(stmt, 3, embedding.languageCode, -1, Self.sqliteTransient)
        sqlite3_bind_text(stmt, 4, embedding.modelID, -1, Self.sqliteTransient)
        sqlite3_bind_int(stmt, 5, Int32(embedding.dimension))
        if vectorData.isEmpty {
            sqlite3_bind_zeroblob(stmt, 6, 0)
        } else {
            let _ = vectorData.withUnsafeBytes { rawBuffer in
                sqlite3_bind_blob(stmt, 6, rawBuffer.baseAddress, Int32(vectorData.count), Self.sqliteTransient)
            }
        }
        sqlite3_bind_text(stmt, 7, keywordsString, -1, Self.sqliteTransient)
        sqlite3_bind_double(stmt, 8, Date().timeIntervalSince1970)
        sqlite3_step(stmt)
    }

    /// Fetches a cached note embedding by vault-relative path.
    public func fetchEmbedding(relativePath: String) -> StoredNoteEmbedding? {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return nil }

        let sql = """
        SELECT relative_path, content_hash, language_code, model_id, dimension, vector_blob, keywords_json
        FROM note_embeddings WHERE relative_path = ? LIMIT 1;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, relativePath, -1, Self.sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return readEmbeddingRow(stmt: stmt)
    }

    /// Fetches all cached note embeddings for semantic similarity comparison.
    public func fetchAllEmbeddings() -> [StoredNoteEmbedding] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }

        let sql = """
        SELECT relative_path, content_hash, language_code, model_id, dimension, vector_blob, keywords_json
        FROM note_embeddings;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        var results: [StoredNoteEmbedding] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let item = readEmbeddingRow(stmt: stmt) {
                results.append(item)
            }
        }
        return results
    }

    /// Removes a note's cached semantic embedding.
    public func deleteEmbedding(relativePath: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return }
        deleteEmbeddingLocked(db: db, relativePath: relativePath)
    }

    /// Clears all cached semantic embeddings (e.g. after downloading a new language asset).
    public func clearAllEmbeddings() {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return }
        execLocked(db: db, sql: "DELETE FROM note_embeddings;")
    }

    private func deleteEmbeddingLocked(db: OpaquePointer, relativePath: String) {
        let sql = "DELETE FROM note_embeddings WHERE relative_path = ?;"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
            sqlite3_bind_text(stmt, 1, relativePath, -1, Self.sqliteTransient)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
    }

    private func readEmbeddingRow(stmt: OpaquePointer) -> StoredNoteEmbedding? {
        guard let cPath = sqlite3_column_text(stmt, 0),
              let cHash = sqlite3_column_text(stmt, 1),
              let cLang = sqlite3_column_text(stmt, 2),
              let cModel = sqlite3_column_text(stmt, 3) else {
            return nil
        }
        let dim = Int(sqlite3_column_int(stmt, 4))
        let blobPtr = sqlite3_column_blob(stmt, 5)
        let blobBytes = Int(sqlite3_column_bytes(stmt, 5))
        let vector: [Float]
        if let blobPtr, blobBytes > 0 {
            vector = decodeVector(Data(bytes: blobPtr, count: blobBytes))
        } else {
            vector = []
        }
        let keywordsString = sqlite3_column_text(stmt, 6).map { String(cString: $0) } ?? "{}"
        return StoredNoteEmbedding(
            relativePath: String(cString: cPath),
            contentHash: String(cString: cHash),
            languageCode: String(cString: cLang),
            modelID: String(cString: cModel),
            dimension: dim,
            vector: vector,
            keywords: decodeKeywords(keywordsString)
        )
    }

    private func encodeVector(_ vector: [Float]) -> Data {
        guard !vector.isEmpty else { return Data() }
        return vector.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    private func decodeVector(_ data: Data) -> [Float] {
        let count = data.count / MemoryLayout<Float>.stride
        guard count > 0 else { return [] }
        var result = [Float](repeating: 0, count: count)
        _ = result.withUnsafeMutableBytes { dest in
            data.copyBytes(to: dest, count: count * MemoryLayout<Float>.stride)
        }
        return result
    }

    private func encodeKeywords(_ keywords: [String: Double]) -> String {
        guard let data = try? JSONEncoder().encode(keywords),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    private func decodeKeywords(_ json: String) -> [String: Double] {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func bindAndStepInsert(stmt: OpaquePointer, entry: IndexedNoteEntry, rawText: String) {
        let aliasesText = entry.aliases.joined(separator: " ")
        let headingsText = entry.headings.map(\.title).joined(separator: " ")
        let tagsText = entry.tags.joined(separator: " ")

        sqlite3_bind_text(stmt, 1, entry.relativePath, -1, Self.sqliteTransient)
        sqlite3_bind_text(stmt, 2, entry.title, -1, Self.sqliteTransient)
        sqlite3_bind_text(stmt, 3, aliasesText, -1, Self.sqliteTransient)
        sqlite3_bind_text(stmt, 4, headingsText, -1, Self.sqliteTransient)
        sqlite3_bind_text(stmt, 5, tagsText, -1, Self.sqliteTransient)
        sqlite3_bind_text(stmt, 6, rawText, -1, Self.sqliteTransient)
        sqlite3_step(stmt)
    }

    private func execLocked(db: OpaquePointer, sql: String) {
        sqlite3_exec(db, sql, nil, nil, nil)
    }
}
