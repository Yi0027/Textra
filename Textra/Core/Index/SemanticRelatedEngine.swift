//
//  SemanticRelatedEngine.swift
//  Textra
//
//  On-device semantic similarity (RAG) engine combining Apple NaturalLanguage contextual/sentence/word
//  embeddings, lemma-based TF-IDF profiles, Accelerate vDSP cosine similarity, and graph/tag signals.
//

import Foundation
import NaturalLanguage
import Accelerate

/// Reports offline built-in `NLEmbedding` capabilities per language on the current macOS device.
public nonisolated struct BuiltInOfflineLanguageInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let hasSentenceEmbedding: Bool
    public let hasWordEmbedding: Bool

    public init(
        id: String,
        displayName: String,
        hasSentenceEmbedding: Bool,
        hasWordEmbedding: Bool
    ) {
        self.id = id
        self.displayName = displayName
        self.hasSentenceEmbedding = hasSentenceEmbedding
        self.hasWordEmbedding = hasWordEmbedding
    }
}

/// Reports an Apple downloadable `NLContextualEmbedding` system asset and its covered languages.
public nonisolated struct SemanticLanguageAssetInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let scriptTitle: String
    public let languageCodes: [String]
    public let languageDisplayNames: [String]
    public let dimension: Int
    public let hasAvailableAssets: Bool

    public init(
        id: String,
        scriptTitle: String,
        languageCodes: [String],
        languageDisplayNames: [String],
        dimension: Int,
        hasAvailableAssets: Bool
    ) {
        self.id = id
        self.scriptTitle = scriptTitle
        self.languageCodes = languageCodes
        self.languageDisplayNames = languageDisplayNames
        self.dimension = dimension
        self.hasAvailableAssets = hasAvailableAssets
    }
}

/// Single ranked semantic similarity hit for the Right Sidebar "Related by Meaning" inspector.
public nonisolated struct SemanticNoteMatch: Identifiable, Equatable, Sendable {
    public let id: String
    public let relativePath: String
    public let title: String
    public let score: Double
    public let matchKind: String
    public let sharedKeywords: [String]
    public let isAlreadyLinked: Bool

    public init(
        relativePath: String,
        title: String,
        score: Double,
        matchKind: String,
        sharedKeywords: [String],
        isAlreadyLinked: Bool
    ) {
        self.id = relativePath
        self.relativePath = relativePath
        self.title = title
        self.score = score
        self.matchKind = matchKind
        self.sharedKeywords = sharedKeywords
        self.isAlreadyLinked = isAlreadyLinked
    }
}

/// On-device semantic embedding computation, language asset inspection, and similarity search.
public nonisolated enum SemanticRelatedEngine {
    // MARK: - Language & Apple Asset Discovery

    private static let inspectedLanguages: [NLLanguage] = [
        .english,
        .russian,
        .ukrainian,
        .german,
        .french,
        .spanish,
        .italian,
        .portuguese,
        .simplifiedChinese,
        .japanese,
        .korean,
        .polish,
        .dutch,
        .turkish,
        .arabic
    ]

    /// Lists languages supported offline out-of-the-box by `NLEmbedding` sentence/word vectors.
    public static func builtInOfflineLanguages() -> [BuiltInOfflineLanguageInfo] {
        let locale = Locale(identifier: "en")
        return inspectedLanguages.compactMap { lang in
            let hasSentence = NLEmbedding.sentenceEmbedding(for: lang) != nil
            let hasWord = NLEmbedding.wordEmbedding(for: lang) != nil
            guard hasSentence || hasWord else { return nil }
            let code = lang.rawValue
            let display = locale.localizedString(forLanguageCode: code)?.capitalized ?? code.uppercased()
            return BuiltInOfflineLanguageInfo(
                id: code,
                displayName: display,
                hasSentenceEmbedding: hasSentence,
                hasWordEmbedding: hasWord
            )
        }
    }

    /// Lists Apple's downloadable `NLContextualEmbedding` models and whether assets exist on device.
    public static func availableContextualAssets() -> [SemanticLanguageAssetInfo] {
        var discovered = NLContextualEmbedding.contextualEmbeddings(forValues: [:])
        let probeScripts: [NLScript] = [
            .latin,
            .cyrillic,
            .simplifiedChinese,
            .arabic,
            .devanagari,
            .thai
        ]
        for script in probeScripts {
            if let model = NLContextualEmbedding(script: script),
               !discovered.contains(where: { $0.modelIdentifier == model.modelIdentifier }) {
                discovered.append(model)
            }
        }
        guard !discovered.isEmpty else { return [] }

        // Keep newest revision per script signature.
        var latestByScriptKey: [String: NLContextualEmbedding] = [:]
        for model in discovered {
            let scriptKey = model.scripts.map(\.rawValue).sorted().joined(separator: "+")
            if let existing = latestByScriptKey[scriptKey] {
                if model.revision > existing.revision {
                    latestByScriptKey[scriptKey] = model
                }
            } else {
                latestByScriptKey[scriptKey] = model
            }
        }

        let locale = Locale(identifier: "en")
        let infos = latestByScriptKey.values.map { model in
            var seenScripts = Set<String>()
            let uniqueScriptNames = model.scripts.compactMap { script -> String? in
                let name = readableScriptName(script)
                return seenScripts.insert(name).inserted ? name : nil
            }
            let scriptNames = uniqueScriptNames.joined(separator: " / ")
            let codes = model.languages.map(\.rawValue).sorted()
            var seenLanguages = Set<String>()
            let displayNames = codes.compactMap { code -> String? in
                let raw = locale.localizedString(forLanguageCode: code)?.capitalized ?? code.uppercased()
                let normalized: String
                if let commaIdx = raw.firstIndex(of: ",") {
                    let base = raw[..<commaIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                    let variant = raw[raw.index(after: commaIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
                    normalized = variant.isEmpty ? base : "\(variant) \(base)"
                } else {
                    normalized = raw
                }
                return seenLanguages.insert(normalized.lowercased()).inserted ? normalized : nil
            }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            return SemanticLanguageAssetInfo(
                id: model.modelIdentifier,
                scriptTitle: scriptNames.isEmpty ? model.modelIdentifier : scriptNames,
                languageCodes: codes,
                languageDisplayNames: displayNames,
                dimension: model.dimension,
                hasAvailableAssets: model.hasAvailableAssets
            )
        }

        return infos.sorted { lhs, rhs in
            let lhsPriority = sortPriority(for: lhs)
            let rhsPriority = sortPriority(for: rhs)
            if lhsPriority != rhsPriority {
                return lhsPriority < rhsPriority
            }
            return lhs.scriptTitle < rhs.scriptTitle
        }
    }

    /// Triggers an on-demand Apple system asset download for the specified `NLContextualEmbedding` model.
    public static func downloadContextualAsset(modelIdentifier: String) async throws -> Bool {
        guard let model = NLContextualEmbedding(modelIdentifier: modelIdentifier) else {
            return false
        }
        if model.hasAvailableAssets {
            return true
        }
        let result = try await model.requestAssets()
        return result == .available
    }

    private static func sortPriority(for info: SemanticLanguageAssetInfo) -> Int {
        let title = info.scriptTitle.lowercased()
        if title.contains("latin") { return 0 }
        if title.contains("cyrillic") { return 1 }
        if title.contains("cjk") { return 2 }
        if title.contains("arabic") { return 3 }
        if title.contains("indic") { return 4 }
        if title.contains("thai") { return 5 }
        return 6
    }

    private static func readableScriptName(_ script: NLScript) -> String {
        switch script {
        case .cyrillic: return "Cyrillic"
        case .latin: return "Latin"
        case .arabic: return "Arabic"
        case .simplifiedChinese, .traditionalChinese, .japanese, .korean:
            return "CJK"
        case .devanagari: return "Indic"
        case .thai: return "Thai"
        default: return script.rawValue
        }
    }

    // MARK: - Embedding Computation

    /// Deterministic FNV-1a 64-bit hash to skip re-embedding unchanged notes.
    public static func contentHash(title: String, rawText: String, tags: [String]) -> String {
        let combined = "\(title)\n\(tags.sorted().joined(separator: ","))\n\(rawText)"
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in combined.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(format: "%016llx", hash)
    }

    /// Computes a dense on-device vector (plus lemmatized keyword profile) for a note.
    public static func computeEmbedding(
        relativePath: String,
        title: String,
        rawText: String,
        tags: [String],
        preferContextual: Bool = true
    ) -> StoredNoteEmbedding {
        let prose = extractCleanProse(title: title, rawText: rawText, tags: tags)
        let hash = contentHash(title: title, rawText: rawText, tags: tags)

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(prose.prefix(1500)))
        let detectedLang = recognizer.dominantLanguage ?? .english

        let keywords = extractLemmaWeights(from: prose, language: detectedLang)

        if prose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return StoredNoteEmbedding(
                relativePath: relativePath,
                contentHash: hash,
                languageCode: detectedLang.rawValue,
                modelID: "lexical",
                dimension: 0,
                vector: [],
                keywords: keywords
            )
        }

        // Tier 1: Downloaded Apple NLContextualEmbedding (supports Cyrillic/Russian, Latin, CJK, etc.)
        if preferContextual,
           let contextual = NLContextualEmbedding(language: detectedLang),
           contextual.hasAvailableAssets {
            if let vector = computeContextualVector(for: prose, language: detectedLang, model: contextual) {
                return StoredNoteEmbedding(
                    relativePath: relativePath,
                    contentHash: hash,
                    languageCode: detectedLang.rawValue,
                    modelID: "contextual:\(contextual.modelIdentifier)",
                    dimension: vector.count,
                    vector: vector,
                    keywords: keywords
                )
            }
        }

        // Tier 2: Built-in offline NLEmbedding sentence embedding (English, German, French, Spanish, etc.)
        if let sentenceEmbedding = NLEmbedding.sentenceEmbedding(for: detectedLang),
           let vector = computeSentenceVector(for: prose, embedding: sentenceEmbedding) {
            return StoredNoteEmbedding(
                relativePath: relativePath,
                contentHash: hash,
                languageCode: detectedLang.rawValue,
                modelID: "sentence:\(detectedLang.rawValue)",
                dimension: vector.count,
                vector: vector,
                keywords: keywords
            )
        }

        // Tier 3: Built-in offline word embedding weighted by lemma TF (supports Russian & many languages)
        if let wordEmbedding = NLEmbedding.wordEmbedding(for: detectedLang),
           let vector = computeWordWeightedVector(from: keywords, prose: prose, embedding: wordEmbedding) {
            return StoredNoteEmbedding(
                relativePath: relativePath,
                contentHash: hash,
                languageCode: detectedLang.rawValue,
                modelID: "word:\(detectedLang.rawValue)",
                dimension: vector.count,
                vector: vector,
                keywords: keywords
            )
        }

        // Tier 4: Pure lemmatized lexical vector
        return StoredNoteEmbedding(
            relativePath: relativePath,
            contentHash: hash,
            languageCode: detectedLang.rawValue,
            modelID: "lexical",
            dimension: 0,
            vector: [],
            keywords: keywords
        )
    }

    // MARK: - Similarity Ranking

    /// Ranks the most semantically related notes for `targetPath` across cached vault embeddings.
    public static func findRelatedNotes(
        for targetPath: String,
        embeddings: [StoredNoteEmbedding],
        entriesByPath: [String: IndexedNoteEntry],
        settings: SemanticSearchSettings
    ) -> [SemanticNoteMatch] {
        guard let targetEmbedding = embeddings.first(where: { $0.relativePath == targetPath }) else {
            return []
        }

        let targetEntry = entriesByPath[targetPath]
        let targetTags = Set((targetEntry?.tags ?? []).map { $0.lowercased() })
        let directOutgoingTargets = Set((targetEntry?.wikilinks ?? []).compactMap {
            resolveCandidatePath($0.target, entriesByPath: entriesByPath)
        })

        // Corpus IDF across lemmatized keyword maps.
        var docFreq: [String: Int] = [:]
        for emb in embeddings {
            for key in emb.keywords.keys {
                docFreq[key, default: 0] += 1
            }
        }
        let docCount = max(1, embeddings.count)

        var matches: [SemanticNoteMatch] = []
        for candidate in embeddings where candidate.relativePath != targetPath {
            guard let candidateEntry = entriesByPath[candidate.relativePath] else { continue }

            let candidateLinks = Set(candidateEntry.wikilinks.compactMap {
                resolveCandidatePath($0.target, entriesByPath: entriesByPath)
            })
            let isAlreadyLinked = directOutgoingTargets.contains(candidate.relativePath)
                || candidateLinks.contains(targetPath)
            if settings.hideAlreadyLinkedNotes && isAlreadyLinked {
                continue
            }

            let denseSim: Double?
            if targetEmbedding.modelID != "lexical",
               targetEmbedding.modelID == candidate.modelID,
               targetEmbedding.dimension > 0,
               targetEmbedding.dimension == candidate.dimension {
                denseSim = cosineSimilarity(targetEmbedding.vector, candidate.vector)
            } else {
                denseSim = nil
            }

            let (tfidfSim, sharedKeywords) = weightedKeywordSimilarity(
                lhs: targetEmbedding.keywords,
                rhs: candidate.keywords,
                docFreq: docFreq,
                docCount: docCount
            )

            let candidateTags = Set(candidateEntry.tags.map { $0.lowercased() })
            let tagJaccard = jaccardOverlap(targetTags, candidateTags)
            let neighborOverlap = jaccardOverlap(directOutgoingTargets, candidateLinks)
            let structureScore = min(1.0, 0.7 * tagJaccard + 0.3 * neighborOverlap)

            let finalScore: Double
            let matchKind: String
            if let denseSim {
                finalScore = min(1.0, max(0.0, 0.66 * denseSim + 0.24 * tfidfSim + 0.10 * structureScore))
                matchKind = targetEmbedding.modelID.hasPrefix("contextual:") ? "Contextual" : "Semantic"
            } else {
                finalScore = min(1.0, max(0.0, 0.80 * tfidfSim + 0.20 * structureScore))
                matchKind = "Hybrid"
            }

            guard finalScore >= settings.minSimilarityThreshold else { continue }

            matches.append(SemanticNoteMatch(
                relativePath: candidate.relativePath,
                title: candidateEntry.title,
                score: finalScore,
                matchKind: matchKind,
                sharedKeywords: sharedKeywords,
                isAlreadyLinked: isAlreadyLinked
            ))
        }

        return matches
            .sorted {
                if abs($0.score - $1.score) > 0.0001 {
                    return $0.score > $1.score
                }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            .prefix(max(1, settings.maxResults))
            .map { $0 }
    }

    // MARK: - Private Vector & NLP Helpers

    private static func computeContextualVector(
        for text: String,
        language: NLLanguage,
        model: NLContextualEmbedding
    ) -> [Float]? {
        guard (try? model.load()) != nil else { return nil }
        defer { model.unload() }

        let chunks = chunkText(text, maxChars: 480, maxChunks: 3)
        let dim = model.dimension
        guard dim > 0 else { return nil }

        var accum = [Double](repeating: 0, count: dim)
        var tokenTotal = 0

        for chunk in chunks {
            guard let result = try? model.embeddingResult(for: chunk, language: language) else {
                continue
            }
            result.enumerateTokenVectors(in: result.string.startIndex..<result.string.endIndex) { vector, _ in
                guard vector.count == dim else { return true }
                for i in 0..<dim {
                    accum[i] += vector[i]
                }
                tokenTotal += 1
                return true
            }
        }

        guard tokenTotal > 0 else { return nil }
        let floats = accum.map { Float($0 / Double(tokenTotal)) }
        return l2Normalized(floats)
    }

    private static func computeSentenceVector(for text: String, embedding: NLEmbedding) -> [Float]? {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let s = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if s.count >= 8 {
                sentences.append(s)
            }
            return sentences.count < 12
        }
        if sentences.isEmpty {
            sentences = [String(text.prefix(400))]
        }

        let dim = embedding.dimension
        guard dim > 0 else { return nil }
        var accum = [Double](repeating: 0, count: dim)
        var count = 0

        for sentence in sentences {
            guard let vec = embedding.vector(for: sentence), vec.count == dim else { continue }
            for i in 0..<dim {
                accum[i] += vec[i]
            }
            count += 1
        }
        guard count > 0 else { return nil }
        let floats = accum.map { Float($0 / Double(count)) }
        return l2Normalized(floats)
    }

    private static func computeWordWeightedVector(
        from keywords: [String: Double],
        prose: String,
        embedding: NLEmbedding
    ) -> [Float]? {
        let dim = embedding.dimension
        guard dim > 0 else { return nil }
        var accum = [Double](repeating: 0, count: dim)
        var weightSum = 0.0

        for (term, weight) in keywords {
            if let vec = embedding.vector(for: term), vec.count == dim {
                for i in 0..<dim {
                    accum[i] += vec[i] * weight
                }
                weightSum += weight
            }
        }

        if weightSum == 0 {
            let fallbackWords = prose.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            for word in fallbackWords where word.count >= 3 {
                if let vec = embedding.vector(for: word), vec.count == dim {
                    for i in 0..<dim {
                        accum[i] += vec[i]
                    }
                    weightSum += 1
                }
            }
        }

        guard weightSum > 0 else { return nil }
        let floats = accum.map { Float($0 / weightSum) }
        return l2Normalized(floats)
    }

    private static func l2Normalized(_ vector: [Float]) -> [Float]? {
        guard !vector.isEmpty else { return nil }
        var sumSq: Float = 0
        vector.withUnsafeBufferPointer { buf in
            vDSP_svesq(buf.baseAddress!, 1, &sumSq, vDSP_Length(buf.count))
        }
        let norm = sqrt(sumSq)
        guard norm > 1e-6 else { return nil }
        var invNorm = 1.0 / norm
        var normalized = [Float](repeating: 0, count: vector.count)
        vector.withUnsafeBufferPointer { src in
            vDSP_vsmul(src.baseAddress!, 1, &invNorm, &normalized, 1, vDSP_Length(vector.count))
        }
        return normalized
    }

    private static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0
        a.withUnsafeBufferPointer { aPtr in
            b.withUnsafeBufferPointer { bPtr in
                vDSP_dotpr(aPtr.baseAddress!, 1, bPtr.baseAddress!, 1, &dot, vDSP_Length(a.count))
            }
        }
        return max(0.0, min(1.0, Double(dot)))
    }

    private static func extractCleanProse(title: String, rawText: String, tags: [String]) -> String {
        var text = rawText
        if text.hasPrefix("---\n") || text.hasPrefix("---\r\n") {
            let lines = text.components(separatedBy: .newlines)
            if let closeIdx = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
                text = lines.dropFirst(closeIdx + 1).joined(separator: "\n")
            }
        }

        // Remove fenced code blocks, display math blocks, and raw/embedded HTML markup for cleaner prose semantics.
        text = text.replacingOccurrences(of: "```[\\s\\S]*?```", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\$\\$[\\s\\S]*?\\$\\$", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<style[\\s\\S]*?</style>", with: " ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<script[\\s\\S]*?</script>", with: " ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<svg[\\s\\S]*?</svg>", with: " ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: " ", options: .regularExpression)
        // Unwrap Markdown/Wikilinks to readable labels.
        text = text.replacingOccurrences(of: "\\[\\[([^\\]|]+)\\|([^\\]]+)\\]\\]", with: "$2", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\[\\[([^\\]]+)\\]\\]", with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^)]+\\)", with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        text = HTMLDocumentParser.decodeEntities(text)
        text = text.replacingOccurrences(of: "[#*_`~>|^=]+", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let tagsPhrase = tags.joined(separator: " ")
        return [title, tagsPhrase, text]
            .filter { !$0.isEmpty }
            .joined(separator: ". ")
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "that", "this", "from", "are", "was", "were",
        "have", "has", "had", "not", "but", "you", "your", "can", "will", "into",
        "что", "это", "как", "для", "или", "при", "так", "уже", "все", "его",
        "она", "они", "оно", "мы", "вы", "быть", "того", "чтобы", "если", "тоже",
        "над", "под", "без", "про", "еще", "ещё", "тут", "там", "где", "когда"
    ]

    private static func extractLemmaWeights(from prose: String, language: NLLanguage) -> [String: Double] {
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = prose
        if language != .undetermined {
            tagger.setLanguage(language, range: prose.startIndex..<prose.endIndex)
        }

        var counts: [String: Double] = [:]
        tagger.enumerateTags(
            in: prose.startIndex..<prose.endIndex,
            unit: .word,
            scheme: .lemma,
            options: [.omitWhitespace, .omitPunctuation, .omitOther]
        ) { tag, tokenRange in
            let rawToken = String(prose[tokenRange]).lowercased()
            let lemma = (tag?.rawValue.lowercased() ?? rawToken)
                .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            guard lemma.count >= 3, !stopWords.contains(lemma) else { return true }
            counts[lemma, default: 0] += 1.0
            return true
        }

        let topEntries = counts.sorted { $0.value > $1.value }.prefix(48)
        let total = max(1.0, topEntries.reduce(0.0) { $0 + $1.value })
        var normalized: [String: Double] = [:]
        for (term, count) in topEntries {
            normalized[term] = count / total
        }
        return normalized
    }

    private static func weightedKeywordSimilarity(
        lhs: [String: Double],
        rhs: [String: Double],
        docFreq: [String: Int],
        docCount: Int
    ) -> (similarity: Double, sharedKeywords: [String]) {
        guard !lhs.isEmpty, !rhs.isEmpty else { return (0, []) }

        func idf(_ term: String) -> Double {
            let df = Double(docFreq[term] ?? 1)
            return log(1.0 + (Double(docCount) / df))
        }

        var dot = 0.0
        var normL = 0.0
        var normR = 0.0
        var sharedScored: [(term: String, weight: Double)] = []

        for (term, lVal) in lhs {
            let lw = lVal * idf(term)
            normL += lw * lw
            if let rVal = rhs[term] {
                let rw = rVal * idf(term)
                let prod = lw * rw
                dot += prod
                sharedScored.append((term, prod))
            }
        }
        for (term, rVal) in rhs {
            let rw = rVal * idf(term)
            normR += rw * rw
        }

        let denom = sqrt(normL) * sqrt(normR)
        guard denom > 1e-9 else { return (0, []) }
        let topShared = sharedScored
            .sorted { $0.weight > $1.weight }
            .prefix(3)
            .map(\.term)
        return (min(1.0, dot / denom), topShared)
    }

    private static func jaccardOverlap(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty || !b.isEmpty else { return 0 }
        let unionCount = a.union(b).count
        guard unionCount > 0 else { return 0 }
        return Double(a.intersection(b).count) / Double(unionCount)
    }

    private static func resolveCandidatePath(_ rawTarget: String, entriesByPath: [String: IndexedNoteEntry]) -> String? {
        let cleaned = rawTarget
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".md", with: "", options: [.caseInsensitive, .anchored, .backwards])
        if entriesByPath[rawTarget] != nil { return rawTarget }
        if entriesByPath["\(cleaned).md"] != nil { return "\(cleaned).md" }
        return entriesByPath.values.first {
            $0.title.compare(cleaned, options: .caseInsensitive) == .orderedSame
                || $0.aliases.contains(where: { $0.compare(cleaned, options: .caseInsensitive) == .orderedSame })
        }?.relativePath
    }

    private static func chunkText(_ text: String, maxChars: Int, maxChunks: Int) -> [String] {
        var chunks: [String] = []
        var cursor = text.startIndex
        while cursor < text.endIndex && chunks.count < maxChunks {
            let end = text.index(cursor, offsetBy: maxChars, limitedBy: text.endIndex) ?? text.endIndex
            chunks.append(String(text[cursor..<end]))
            cursor = end
        }
        return chunks
    }
}
